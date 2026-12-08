// The shop's server: one place for the customer app, the driver app and the
// store dashboard. Runs on Cloudflare Workers, data lives in a D1 database.
//
// Who may call what:
//   /v1/catalog, /v1/orders ...   customers (an order is opened with its tracking token)
//   /v1/staff/...                 riders and packers, after login
//   /v1/owner/...                 the store owner (dashboard), after login
//
// One server serves one shop; its settings come from shops/<id>/shop.json
// (see shop.js). Payments run through Stripe (see payments.js), push messages
// through Firebase (push.js), invoices in invoices.js, product pictures in the
// picture store IMAGES (Cloudflare R2). See backend/README.md.

import {
  HttpError, checkLogin, coordinate, createSession, hashPassword, integer, json, now,
  randomToken, readBody, readablePassword, sessionFrom, sha256, text,
} from './lib.js';
import {
  PAYMENT, WORKABLE, applyIntent, capturePayment, cleanUpPayments, paymentsOn, refundPayment, releasePayment,
  startPayment, syncPayment, verifyWebhook,
} from './payments.js';
import { dayStart, distanceKm, localModifier, money, publicShop, shopOf } from './shop.js';
import { appleRefreshToken, appleRevoke, verifyIdToken } from './identity.js';
import { lookupHash, seal, unseal } from './vault.js';
import { totpCheck, totpSecret, totpUri } from './totp.js';
import { billedLines, issueCreditNote, issueInvoice, orderInvoices, shapeInvoice } from './invoices.js';
import { registerDevice, sendPush } from './push.js';

const ACTIVE = ['packing', 'ready', 'onway', 'arrived'];
const WORKABLE_SQL = WORKABLE.map((status) => `'${status}'`).join(', ');
const routes = [];

/** Registers a route. `role` is null (open), 'customer', 'staff' or 'owner'. */
function route(method, path, role, handler) {
  const names = [];
  const pattern = path.replace(/:(\w+)/g, (_, name) => {
    names.push(name);
    return '([^/]+)';
  });
  routes.push({ method, regex: new RegExp(`^${pattern}$`), names, role, handler });
}

const bool = (value) => (value ? 1 : 0);
const all = async (statement) => (await statement.all()).results;

// ------------------------------------------------------------ shared pieces

async function getStore(db) {
  return db.prepare('SELECT name, is_open, free_delivery_from, delivery_fee FROM store WHERE id = 1').first();
}

async function getOrder(db, id) {
  const order = await db.prepare('SELECT * FROM orders WHERE id = ?').bind(Number(id)).first();
  if (!order) throw new HttpError(404, 'not_found', 'This order does not exist.');
  return order;
}

/** Records an action of the owner (or the system) in the audit log. */
const audit = (db, session, action, target = '', detail = '') =>
  db.prepare('INSERT INTO audit_log (at, actor, action, target, detail) VALUES (?, ?, ?, ?, ?)')
    .bind(now(), session ? `${session.role}:${session.id}` : 'system', action, String(target).slice(0, 80), String(detail).slice(0, 300))
    .run();

/** At most `max` calls per minute and caller for one kind of request. */
async function limit(db, request, bucket, max) {
  const ip = request.headers.get('cf-connecting-ip') || request.headers.get('x-forwarded-for') || 'local';
  const key = `${bucket}:${ip}|${new Date().toISOString().slice(0, 16)}`;
  const row = await db
    .prepare('INSERT INTO geo_calls (key, n) VALUES (?, 1) ON CONFLICT (key) DO UPDATE SET n = n + 1 RETURNING n')
    .bind(key)
    .first();
  if (row.n > max) throw new HttpError(429, 'too_many', 'Too many requests. Please wait a minute.');
}

/**
 * Deletes the personal data of the given orders: name, phone, address,
 * position, notes and the chat with the customer. Amounts and items stay
 * (without any link to a person) for the shop's bookkeeping.
 */
async function forgetOrders(db, ids) {
  for (let i = 0; i < ids.length; i += 50) {
    const chunk = ids.slice(i, i + 50);
    const marks = chunk.map(() => '?').join(', ');
    await db.batch([
      db.prepare(`DELETE FROM messages WHERE thread IN (${marks})`).bind(...chunk.map((id) => `order:${id}`)),
      db.prepare(
        `UPDATE orders SET pii = NULL, customer_name = '', customer_phone = '', area = '', address = '', note = '',
           lat = NULL, lng = NULL, feedback = NULL, customer_id = NULL, pii_removed_at = ? WHERE id IN (${marks})`,
      ).bind(now(), ...chunk),
    ]);
  }
}

/** Personal data of finished orders older than the shop's time limit (privacy.retentionWeeks, default 8). */
async function removeOldPersonalData(env, db, sooner) {
  const limitWeeks = Number(shopOf(env).privacy?.retentionWeeks ?? 8);
  // The owner may delete earlier than the time limit, never later.
  const weeks = sooner == null ? limitWeeks : Math.max(0, Math.min(limitWeeks, sooner));
  const cutoff = new Date(Date.now() - weeks * 7 * 86_400_000).toISOString();
  const rows = await all(
    db.prepare(
      `SELECT id FROM orders WHERE pii_removed_at IS NULL AND status IN ('delivered', 'returned', 'cancelled')
         AND COALESCE(finished_at, created_at) < ? LIMIT 500`,
    ).bind(cutoff),
  );
  if (rows.length) {
    await forgetOrders(db, rows.map((r) => r.id));
    await audit(db, null, 'privacy_cleanup', '', `Personal data of ${rows.length} orders older than ${weeks} weeks deleted`);
  }
  await db.prepare('DELETE FROM sessions WHERE expires_at < ?').bind(now()).run();
  return rows.length;
}

const getItems = (db, orderId) =>
  all(db.prepare('SELECT * FROM order_items WHERE order_id = ? ORDER BY rowid').bind(orderId));

/**
 * Personal data of an order: decrypted from `pii`. Orders from before the
 * encryption still have it in the plain columns. Empty once it was deleted.
 */
async function personal(env, order) {
  if (order.pii_removed_at) return { name: '', phone: '', area: '', address: '', note: '', lat: null, lng: null };
  const sealed = order.pii ? await unseal(env, order.pii) : null;
  if (sealed) return sealed;
  return { name: order.customer_name, phone: order.customer_phone, area: order.area, address: order.address, note: order.note, lat: order.lat, lng: order.lng };
}

/** The order in the form the apps receive. Never contains the tracking token. */
async function shapeOrder(env, order, items, { forCustomer = false } = {}) {
  const pii = await personal(env, order);
  const shaped = {
    id: order.id,
    code: order.code,
    status: order.status,
    customer: { name: pii.name, ...(forCustomer ? {} : { phone: pii.phone }) },
    area: pii.area,
    address: pii.address,
    note: pii.note,
    location: pii.lat == null ? null : { lat: pii.lat, lng: pii.lng },
    // Personal data is deleted after the shop's time limit or when the customer deletes the account.
    privacyRemoved: Boolean(order.pii_removed_at),
    deliverNow: Boolean(order.deliver_now),
    slot: order.slot_start ? { start: order.slot_start, end: order.slot_end } : null,
    subtotal: order.subtotal,
    deliveryFee: order.delivery_fee,
    total: order.total,
    paymentStatus: order.payment_status,
    payment: {
      status: order.payment_status,
      method: order.payment_method,
      authorized: order.amount_authorized,
      charged: order.amount_captured,
      refunded: order.amount_refunded,
    },
    problem: order.problem,
    handover: order.handover,
    times: {
      created: order.created_at, confirmed: order.confirmed_at, packed: order.packed_at,
      started: order.started_at, arrived: order.arrived_at, finished: order.finished_at,
    },
  };
  if (!forCustomer) {
    shaped.staffId = order.staff_id;
    shaped.feedback = order.feedback;
  }
  if (items) {
    shaped.items = items.map((item) => ({
      productId: item.product_id,
      name: item.name,
      unit: item.unit,
      price: item.price,
      quantity: item.quantity,
      // What was really packed when less was there (1.3 of 2 kg); null: as ordered.
      packedQuantity: item.packed_quantity,
      state: item.state,
      replacement: item.replacement_id
        ? { productId: item.replacement_id, name: item.replacement_name, unit: item.replacement_unit, price: item.replacement_price }
        : null,
    }));
  }
  return shaped;
}

/** Adds up what is really in the bag and stores the new sums. */
async function recalculate(db, orderId) {
  const store = await getStore(db);
  const items = await getItems(db, orderId);
  // Removed items cost nothing, a replacement never more than what was
  // ordered, a short amount (1.3 of 2 kg) only what was packed.
  const subtotal = billedLines(items).reduce((sum, line) => sum + line.amount, 0);
  const fee = subtotal >= store.free_delivery_from ? 0 : store.delivery_fee;
  await db.prepare('UPDATE orders SET subtotal = ?, delivery_fee = ?, total = ? WHERE id = ?').bind(subtotal, fee, subtotal + fee, orderId).run();
}

/** Puts the goods of an order back on the shelf (cancelled or brought back). */
function restockStatements(db, items) {
  const time = now();
  return items
    .filter((item) => item.state !== 'removed')
    .map((item) =>
      db
        .prepare('UPDATE products SET stock = stock + ?, updated_at = ? WHERE id = ?')
        .bind(item.quantity, time, item.state === 'replaced' ? item.replacement_id : item.product_id),
    );
}

/** Runs a job after the answer was sent (push messages must never slow down or break a request). */
function later(ctx, job) {
  if (ctx?.waitUntil) ctx.waitUntil(job);
  return job;
}

/** Push message to the customer of an order (only customers with an account and the app). */
const tellCustomer = (env, db, ctx, order, body, data = {}) =>
  order.customer_id
    ? later(ctx, sendPush(env, db, 'customer', [order.customer_id], { title: shopOf(env).name, body, data: { orderId: order.id, ...data } }))
    : null;

/** Push message to team members. */
const tellStaff = (env, db, ctx, ids, title, body, data = {}) => later(ctx, sendPush(env, db, 'staff', ids, { title, body, data }));

/** A paid (or test) order is ready to be taken: its rider, or every team member who is online, gets a push. */
async function announceOrder(env, db, ctx, order) {
  if (order.status !== 'new' || !WORKABLE.includes(order.payment_status)) return;
  const ids = order.staff_id
    ? [order.staff_id]
    : (await all(db.prepare('SELECT id FROM staff WHERE active = 1 AND online = 1'))).map((row) => row.id);
  tellStaff(env, db, ctx, ids, 'New order', `${order.code} · ${money(shopOf(env), order.total)}`, { orderId: order.id, kind: 'new_order' });
}

/** A chat message as a prepared statement; the text is stored encrypted. */
const addMessage = async (env, db, thread, sender, body) =>
  db.prepare('INSERT INTO messages (thread, sender, body, created_at) VALUES (?, ?, ?, ?)').bind(thread, sender, await seal(env, body), now());

const getMessages = async (env, db, thread) => {
  const rows = (await all(db.prepare('SELECT id, sender, body, created_at FROM messages WHERE thread = ? ORDER BY id DESC LIMIT 200').bind(thread))).reverse();
  return Promise.all(rows.map(async (m) => ({
    id: m.id,
    from: m.sender,
    // Older messages were stored before encryption.
    text: String(m.body).startsWith('v1.') ? (await unseal(env, m.body)) ?? '' : m.body,
    at: m.created_at,
  })));
};

function staffProfile(row) {
  return {
    id: row.id, staffId: row.staff_code, name: row.name, phone: row.phone, role: row.role, active: Boolean(row.active),
    online: Boolean(row.online), shareLocation: Boolean(row.share_location), acceptCalls: Boolean(row.accept_calls),
  };
}

/** Moves an order to the next status, but only from the expected one and only for its rider. */
async function advance(db, order, staffId, from, to, extra = {}) {
  const fields = Object.keys(extra);
  const sets = ['status = ?', ...fields.map((f) => `${f} = ?`)].join(', ');
  const result = await db
    .prepare(`UPDATE orders SET ${sets} WHERE id = ? AND staff_id = ? AND status IN (${from.map(() => '?').join(', ')})`)
    .bind(to, ...fields.map((f) => extra[f]), order.id, staffId, ...from)
    .run();
  if (!result.meta.changes) throw new HttpError(409, 'wrong_status', 'The order is not in the right state for this step.');
}

async function ownOrder(db, id, staffId) {
  const order = await getOrder(db, id);
  if (order.staff_id !== staffId) throw new HttpError(403, 'not_yours', 'This order belongs to someone else.');
  return order;
}

/**
 * Cancels an order that is not on the way yet: puts the goods back on the
 * shelf and gives back the reserved amount. A charged amount is refunded.
 */
async function cancelOrder(env, db, id, reason, message = 'The store cancelled this order. You will not be charged.') {
  const result = await db
    .prepare(`UPDATE orders SET status = 'cancelled', problem = ?, finished_at = ? WHERE id = ? AND status IN ('new', 'packing', 'ready')`)
    .bind(reason, now(), id)
    .run();
  if (!result.meta.changes) throw new HttpError(409, 'wrong_status', 'This order can no longer be cancelled.');
  await db.batch([...restockStatements(db, await getItems(db, id)), await addMessage(env, db, `order:${id}`, 'system', message)]);
  let order = await getOrder(db, id);
  if (order.payment_status === PAYMENT.authorized || order.payment_status === PAYMENT.pending) {
    order = await releasePayment(env, db, order);
  } else if (order.payment_status === PAYMENT.paid || order.payment_status === PAYMENT.partiallyRefunded) {
    const left = order.amount_captured - order.amount_refunded;
    if (left > 0) await refundPayment(env, db, order, left, reason);
  }
  return getOrder(db, id);
}

// ---------------------------------------------------------------- customers

route('GET', '/v1/health', null, async () => json({ ok: true }));

/** The shop's public settings: name, colours, currency, store position, delivery area. Used by the apps and the dashboard. */
route('GET', '/v1/config', null, async ({ db, env }) => json({ shop: publicShop(shopOf(env), env, await getStore(db)) }));

// ------------------------------------------------------------ address search
// The apps never hold the Google server key: they ask this server, which asks Google.

async function geocode(env, params) {
  if (!env.GOOGLE_MAPS_SERVER_KEY) throw new HttpError(503, 'maps_off', 'Address search is not set up for this shop.');
  const query = new URLSearchParams({ ...params, key: env.GOOGLE_MAPS_SERVER_KEY, language: 'en' });
  const response = await fetch(`${env.GOOGLE_API_BASE || 'https://maps.googleapis.com'}/maps/api/geocode/json?${query}`);
  const data = await response.json().catch(() => ({}));
  if (data.status === 'ZERO_RESULTS') return [];
  if (data.status !== 'OK') {
    console.error('Geocoding error', data.status, data.error_message);
    throw new HttpError(502, 'maps_error', 'The address search is not available right now.');
  }
  const part = (result, ...types) => result.address_components?.find((c) => types.some((t) => c.types?.includes(t)))?.long_name || '';
  return data.results.slice(0, 5).map((result) => ({
    label: result.formatted_address,
    area: part(result, 'neighborhood', 'sublocality', 'sublocality_level_1', 'locality'),
    location: { lat: result.geometry.location.lat, lng: result.geometry.location.lng },
  }));
}

route('GET', '/v1/geo/reverse', null, async ({ db, env, request, url }) => {
  const lat = coordinate(Number(url.searchParams.get('lat')), 'lat', 90);
  const lng = coordinate(Number(url.searchParams.get('lng')), 'lng', 180);
  await limit(db, request, 'geo', 30);
  const results = await geocode(env, { latlng: `${lat},${lng}` });
  return json({ result: results[0] || null });
});

route('GET', '/v1/geo/search', null, async ({ db, env, request, url }) => {
  const q = text(url.searchParams.get('q') || '', 'q', { max: 120 });
  await limit(db, request, 'geo', 30);
  const shop = shopOf(env);
  // Prefer results around the store: a box of the delivery radius.
  const r = Math.max(shop.delivery?.radiusKm || 10, 5) / 111;
  const { lat, lng } = shop.store;
  const results = await geocode(env, {
    address: q,
    bounds: `${lat - r},${lng - r}|${lat + r},${lng + r}`,
    ...(shop.country ? { components: `country:${shop.country}` } : {}),
  });
  return json({ results });
});

route('GET', '/v1/catalog', null, async ({ db }) => {
  const [store, categories, products] = await Promise.all([
    getStore(db),
    all(db.prepare('SELECT id, name, short_name, tint FROM categories ORDER BY sort')),
    all(db.prepare('SELECT id, category_id, name, unit, price, old_price, stock, image_url FROM products WHERE visible = 1 ORDER BY sort')),
  ]);
  return json({
    store: { name: store.name, open: Boolean(store.is_open), freeDeliveryFrom: store.free_delivery_from, deliveryFee: store.delivery_fee },
    categories: categories.map((c) => ({ id: c.id, name: c.name, shortName: c.short_name, tint: c.tint })),
    products: products.map((p) => ({
      id: p.id, categoryId: p.category_id, name: p.name, unit: p.unit, price: p.price, oldPrice: p.old_price,
      inStock: p.stock > 0, imageUrl: p.image_url,
    })),
  });
});

route('POST', '/v1/orders', 'customer', async ({ db, env, ctx, request, body, customer }) => {
  await limit(db, request, 'order', 10);
  const input = await body();
  // Name and phone from the order, or from the customer's account.
  const profile = (await unseal(env, customer.profile)) || {};
  const customerName = text(input.customer?.name || profile.name, 'customer.name', { max: 80 });
  const customerPhone = text(input.customer?.phone || profile.phone, 'customer.phone', { max: 30 });
  const address = text(input.address?.line, 'address.line', { max: 200 });
  const area = text(input.address?.area, 'address.area', { max: 80, required: false });
  const note = text(input.note, 'note', { max: 300, required: false });
  const lat = input.address?.lat == null ? null : coordinate(input.address.lat, 'address.lat', 90);
  const lng = input.address?.lng == null ? null : coordinate(input.address.lng, 'address.lng', 180);
  const slotStart = text(input.slot?.start, 'slot.start', { max: 40, required: false });
  const slotEnd = text(input.slot?.end, 'slot.end', { max: 40, required: false });

  if (!Array.isArray(input.items) || !input.items.length || input.items.length > 60) {
    throw new HttpError(400, 'bad_items', '"items" must list 1 to 60 products.');
  }
  const wanted = new Map();
  for (const item of input.items) {
    const id = text(item?.productId, 'items.productId', { max: 60 });
    wanted.set(id, (wanted.get(id) || 0) + integer(item?.quantity, 'items.quantity', { min: 1, max: 50 }));
  }

  const store = await getStore(db);
  if (!store.is_open) throw new HttpError(409, 'store_closed', 'The store is closed right now.');
  const shop = shopOf(env);
  if (lat != null && lng != null && shop.delivery?.radiusKm) {
    const km = distanceKm(shop.store, { lat, lng });
    if (km > shop.delivery.radiusKm) {
      throw new HttpError(400, 'outside_area', `We deliver up to ${shop.delivery.radiusKm} km from the store. This address is ${km.toFixed(1)} km away.`);
    }
  }

  // Prices always come from the database, never from the app.
  const ids = [...wanted.keys()];
  const products = await all(
    db.prepare(`SELECT id, name, unit, price, stock FROM products WHERE visible = 1 AND id IN (${ids.map(() => '?').join(', ')})`).bind(...ids),
  );
  if (products.length !== ids.length) throw new HttpError(400, 'unknown_product', 'At least one product is not available any more.');
  const short = products.filter((p) => p.stock < wanted.get(p.id)).map((p) => ({ productId: p.id, name: p.name, available: p.stock }));
  if (short.length) return json({ error: { code: 'out_of_stock', message: 'Not enough stock for some products.', products: short } }, 409);

  const subtotal = products.reduce((sum, p) => sum + p.price * wanted.get(p.id), 0);
  const fee = subtotal >= store.free_delivery_from ? 0 : store.delivery_fee;
  const token = randomToken();
  const tokenHash = await sha256(token);
  const time = now();
  const orderId = '(SELECT id FROM orders WHERE tracking_token_hash = ?)';
  // Personal data only encrypted; the plain columns stay empty.
  const pii = await seal(env, { name: customerName, phone: customerPhone, area, address, note, lat, lng });

  try {
    // One transaction: if any product runs out in this very moment, nothing is saved.
    await db.batch([
      db
        .prepare(
          `INSERT INTO orders (tracking_token_hash, customer_id, pii, customer_name, customer_phone, area, address, note, lat, lng, deliver_now,
             slot_start, slot_end, subtotal, delivery_fee, total, payment_status, created_at)
           VALUES (?, ?, ?, '', '', '', '', '', NULL, NULL, ?, ?, ?, ?, ?, ?, ?, ?)`,
        )
        .bind(tokenHash, customer.id, pii, bool(!slotStart), slotStart || null, slotEnd || null,
          subtotal, fee, subtotal + fee, env.PAYMENTS === 'stripe' ? 'pending' : 'test', time),
      // The account remembers name, phone and the last address for the next order.
      db.prepare('UPDATE customers SET profile = ?, address = ? WHERE id = ?').bind(
        await seal(env, { ...profile, name: customerName, phone: customerPhone }),
        await seal(env, { line: address, area, note, lat, lng, ...(input.address?.label ? { label: String(input.address.label).slice(0, 30) } : {}) }),
        customer.id,
      ),
      db.prepare(`UPDATE orders SET code = ? || '-' || (2000 + id) WHERE tracking_token_hash = ?`).bind(shopOf(env).orderPrefix || 'BQ', tokenHash),
      ...products.flatMap((p) => [
        db
          .prepare(`INSERT INTO order_items (order_id, product_id, name, unit, price, quantity) VALUES (${orderId}, ?, ?, ?, ?, ?)`)
          .bind(tokenHash, p.id, p.name, p.unit, p.price, wanted.get(p.id)),
        db.prepare('UPDATE products SET stock = stock - ?, updated_at = ? WHERE id = ?').bind(wanted.get(p.id), time, p.id),
      ]),
    ]);
  } catch (error) {
    if (String(error?.message || error).includes('CHECK')) {
      throw new HttpError(409, 'out_of_stock', 'A product just sold out. Please check your cart.');
    }
    throw error;
  }

  const order = await db.prepare('SELECT * FROM orders WHERE tracking_token_hash = ?').bind(tokenHash).first();
  let payment = null;
  if (paymentsOn(env)) {
    try {
      payment = await startPayment(env, db, order);
    } catch (error) {
      // Without a payment the order cannot go ahead: free the stock again.
      await cancelOrder(env, db, order.id, 'Payment could not be started', 'The payment could not be started. Nothing was charged.').catch(() => null);
      throw error;
    }
  }
  else await announceOrder(env, db, ctx, order);
  // The token is shown once. The app keeps it to follow the order.
  return json({ order: await shapeOrder(env, order, await getItems(db, order.id), { forCustomer: true }), trackingToken: token, payment }, 201);
});

/** Opens an order for the customer who holds its tracking token. */
async function trackedOrder(db, id, request, url) {
  const token = request.headers.get('x-tracking-token') || url.searchParams.get('token') || '';
  const order = await getOrder(db, id);
  if (token && (await sha256(token)) === order.tracking_token_hash) return order;
  // A logged-in customer may open their own orders without the token.
  const session = await sessionFrom(request, db);
  if (session?.role === 'customer' && order.customer_id === session.id) return order;
  throw new HttpError(404, 'not_found', 'This order does not exist.');
}

route('GET', '/v1/orders/:id', null, async ({ env, db, params, request, url }) => {
  const order = await trackedOrder(db, params.id, request, url);
  let rider = null;
  if (order.staff_id) {
    const staff = await db.prepare('SELECT name, share_location, accept_calls, lat, lng, located_at FROM staff WHERE id = ?').bind(order.staff_id).first();
    const driving = order.status === 'onway' || order.status === 'arrived';
    rider = {
      name: staff.name.split(' ')[0],
      acceptsCalls: Boolean(staff.accept_calls),
      // The position is only passed on while this order is being driven and the rider shares it.
      location: driving && staff.share_location && staff.lat != null ? { lat: staff.lat, lng: staff.lng, at: staff.located_at } : null,
    };
  }
  return json({ order: await shapeOrder(env, order, await getItems(db, order.id), { forCustomer: true }), rider });
});

/** The app reports that the payment sheet finished. The server asks Stripe what really happened. */
route('POST', '/v1/orders/:id/payment', null, async ({ db, env, ctx, params, request, url }) => {
  let order = await trackedOrder(db, params.id, request, url);
  if (paymentsOn(env) && order.payment_status === PAYMENT.pending) {
    order = await syncPayment(env, db, order);
    await announceOrder(env, db, ctx, order);
  }
  return json({ order: await shapeOrder(env, order, await getItems(db, order.id), { forCustomer: true }) });
});

/** The customer closed the payment sheet without paying: the order is dropped and its stock freed. */
route('POST', '/v1/orders/:id/abandon', null, async ({ db, env, params, request, url }) => {
  let order = await trackedOrder(db, params.id, request, url);
  if (paymentsOn(env)) order = await syncPayment(env, db, order);
  if (order.payment_status !== PAYMENT.pending && order.payment_status !== PAYMENT.failed) {
    throw new HttpError(409, 'already_paid', 'This order is already paid.');
  }
  order = await cancelOrder(env, db, order.id, 'Not paid', 'The order was not paid and has been dropped.');
  return json({ order: await shapeOrder(env, order, await getItems(db, order.id), { forCustomer: true }) });
});

/** Invoices of an order (after delivery) and credit notes. */
route('GET', '/v1/orders/:id/invoices', null, async ({ env, db, params, request, url }) => {
  const order = await trackedOrder(db, params.id, request, url);
  return json({ invoices: await orderInvoices(db, shopOf(env), order.id) });
});

route('GET', '/v1/orders/:id/messages', null, async ({ env, db, params, request, url }) => {
  const order = await trackedOrder(db, params.id, request, url);
  return json({ messages: await getMessages(env, db, `order:${order.id}`) });
});

route('POST', '/v1/orders/:id/messages', null, async ({ env, db, ctx, params, request, url, body }) => {
  const order = await trackedOrder(db, params.id, request, url);
  const message = text((await body()).text, 'text', { max: 1000 });
  await (await addMessage(env, db, `order:${order.id}`, 'customer', message)).run();
  if (order.staff_id) tellStaff(env, db, ctx, [order.staff_id], `Customer · ${order.code}`, message.slice(0, 200), { orderId: order.id, kind: 'chat' });
  return json({ messages: await getMessages(env, db, `order:${order.id}`) }, 201);
});

// ------------------------------------------------------------ customer accounts
// Customers sign in with Apple or Google. The account keeps name, phone and
// the last address (encrypted). The customer can delete it at any time; then
// the account and all personal data of its orders are removed.

async function customerOut(env, row) {
  const profile = (await unseal(env, row.profile)) || {};
  const address = await unseal(env, row.address);
  return {
    id: row.id,
    provider: row.provider,
    name: profile.name || '',
    phone: profile.phone || '',
    email: profile.email || '',
    address: address || null,
    since: row.created_at,
  };
}

async function signIn(env, db, provider, subject, details, providerToken = null) {
  const identity = await lookupHash(env, `${provider}:${subject}`);
  const time = now();
  let row = await db.prepare('SELECT * FROM customers WHERE identity = ?').bind(identity).first();
  if (!row) {
    const profile = await seal(env, { name: details.name || '', email: details.email || '', phone: '' });
    await db.prepare('INSERT INTO customers (identity, provider, profile, created_at, last_login_at) VALUES (?, ?, ?, ?, ?)')
      .bind(identity, provider, profile, time, time).run();
  } else {
    // Apple sends the name only at the very first sign-in: keep what the account has.
    const profile = (await unseal(env, row.profile)) || {};
    const next = { ...profile, name: profile.name || details.name || '', email: details.email || profile.email || '' };
    await db.prepare('UPDATE customers SET profile = ?, last_login_at = ? WHERE id = ?').bind(await seal(env, next), time, row.id).run();
  }
  if (providerToken) await db.prepare('UPDATE customers SET provider_token = ? WHERE identity = ?').bind(await seal(env, providerToken), identity).run();
  row = await db.prepare('SELECT * FROM customers WHERE identity = ?').bind(identity).first();
  return json({ ...(await createSession(db, 'customer', row.id)), customer: await customerOut(env, row) });
}

route('POST', '/v1/auth/google', null, async ({ db, env, request, body }) => {
  await limit(db, request, 'auth', 20);
  const input = await body();
  const who = await verifyIdToken(env, 'google', text(input.idToken, 'idToken', { max: 8000 }));
  return signIn(env, db, 'google', who.subject, { name: who.name, email: who.emailVerified ? who.email : '' });
});

route('POST', '/v1/auth/apple', null, async ({ db, env, request, body }) => {
  await limit(db, request, 'auth', 20);
  const input = await body();
  const who = await verifyIdToken(env, 'apple', text(input.identityToken, 'identityToken', { max: 8000 }), {
    nonce: text(input.nonce, 'nonce', { max: 200 }),
  });
  const name = [input.givenName, input.familyName].filter((part) => typeof part === 'string' && part.trim()).join(' ').slice(0, 80);
  // Kept only to revoke the Apple login when the account is deleted.
  const appleToken = await appleRefreshToken(env, text(input.authorizationCode, 'authorizationCode', { max: 2000, required: false }), who.audience);
  return signIn(env, db, 'apple', who.subject, { name, email: who.email }, appleToken);
});

/**
 * Sign in with Apple on Android runs in the browser. Apple posts the result
 * here; this page hands it back to the app (see the sign_in_with_apple package).
 */
route('POST', '/v1/auth/apple/callback', null, async ({ request, env }) => {
  const form = await request.text();
  if (form.length > 20_000) throw new HttpError(413, 'too_large', 'The answer from Apple is too large.');
  const app = shopOf(env).apps?.customer?.androidId || '';
  return new Response(null, { status: 303, headers: { location: `intent://callback?${form}#Intent;package=${app};scheme=signinwithapple;end` } });
});

/** Demo login without Apple or Google, only where DEMO_LOGIN is "yes" (local demonstrations and tests). */
route('POST', '/v1/auth/demo', null, async ({ db, env, request, body }) => {
  if (env.DEMO_LOGIN !== 'yes') throw new HttpError(404, 'not_found', 'There is nothing at this address.');
  await limit(db, request, 'auth', 20);
  const input = await body();
  const device = text(input.device, 'device', { max: 100, required: false }) || randomToken(12);
  return signIn(env, db, 'demo', device, { name: text(input.name, 'name', { max: 80, required: false }) });
});

route('GET', '/v1/me', 'customer', async ({ env, customer }) => json({ customer: await customerOut(env, customer) }));

route('PATCH', '/v1/me', 'customer', async ({ db, env, customer, body }) => {
  const input = await body();
  const profile = (await unseal(env, customer.profile)) || {};
  if (input.name !== undefined) profile.name = text(input.name, 'name', { max: 80, required: false });
  if (input.phone !== undefined) profile.phone = text(input.phone, 'phone', { max: 30, required: false });
  await db.prepare('UPDATE customers SET profile = ? WHERE id = ?').bind(await seal(env, profile), customer.id).run();
  return json({ customer: await customerOut(env, await db.prepare('SELECT * FROM customers WHERE id = ?').bind(customer.id).first()) });
});

route('PUT', '/v1/me/address', 'customer', async ({ db, env, customer, body }) => {
  const input = await body();
  const address = {
    label: text(input.label, 'label', { max: 30, required: false }) || 'Home',
    line: text(input.line, 'line', { max: 200 }),
    area: text(input.area, 'area', { max: 80, required: false }),
    note: text(input.note, 'note', { max: 300, required: false }),
    lat: input.lat == null ? null : coordinate(input.lat, 'lat', 90),
    lng: input.lng == null ? null : coordinate(input.lng, 'lng', 180),
  };
  await db.prepare('UPDATE customers SET address = ? WHERE id = ?').bind(await seal(env, address), customer.id).run();
  return json({ address });
});

route('GET', '/v1/me/orders', 'customer', async ({ db, env, customer }) => {
  const orders = await all(db.prepare('SELECT * FROM orders WHERE customer_id = ? ORDER BY created_at DESC LIMIT 50').bind(customer.id));
  return json({ orders: await Promise.all(orders.map(async (o) => shapeOrder(env, o, await getItems(db, o.id), { forCustomer: true }))) });
});

route('POST', '/v1/me/logout', 'customer', async ({ db, session, body }) => {
  const pushToken = text((await body()).pushToken, 'pushToken', { max: 4096, required: false });
  await db.batch([
    db.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(session.tokenHash),
    // This phone gets no more push messages for this account.
    db.prepare(`DELETE FROM push_devices WHERE token = ? AND role = 'customer'`).bind(pushToken),
  ]);
  return json({ ok: true });
});

/** The app registers the phone for push messages (Firebase token). */
const pushRegistration = (role) => async ({ db, session, body }) => {
  const input = await body();
  const token = text(input.token, 'token', { max: 4096 });
  const platform = ['android', 'ios'].includes(input.platform) ? input.platform : '';
  await registerDevice(db, role, session.id, token, platform);
  return json({ ok: true });
};
route('POST', '/v1/me/push', 'customer', pushRegistration('customer'));
route('POST', '/v1/staff/push', 'staff', pushRegistration('staff'));

/**
 * The customer deletes the account: the account, its logins and all personal
 * data of its orders are removed from the database for good. Amounts and items
 * of past orders stay without any link to the person (bookkeeping).
 */
route('DELETE', '/v1/me', 'customer', async ({ db, env, customer }) => {
  const open = await db
    .prepare(`SELECT COUNT(*) AS n FROM orders WHERE customer_id = ? AND status IN ('new', 'packing', 'ready', 'onway', 'arrived')`)
    .bind(customer.id)
    .first();
  if (open.n) throw new HttpError(409, 'open_orders', 'You have an order on its way. You can delete your account once it is delivered.');
  const orders = await all(db.prepare('SELECT id FROM orders WHERE customer_id = ?').bind(customer.id));
  await forgetOrders(db, orders.map((o) => o.id));
  // Sign in with Apple: the Apple login for this shop is revoked too.
  if (customer.provider === 'apple' && customer.provider_token) await appleRevoke(env, await unseal(env, customer.provider_token));
  await db.batch([
    db.prepare(`DELETE FROM sessions WHERE role = 'customer' AND subject_id = ?`).bind(customer.id),
    db.prepare(`DELETE FROM push_devices WHERE role = 'customer' AND subject_id = ?`).bind(customer.id),
    db.prepare('UPDATE orders SET customer_id = NULL WHERE customer_id = ?').bind(customer.id),
    db.prepare('DELETE FROM customers WHERE id = ?').bind(customer.id),
  ]);
  await audit(db, null, 'account_deleted', '', `A customer deleted their account (${orders.length} orders made anonymous)`);
  return json({ deleted: true });
});

// -------------------------------------------------------- riders and packers

route('POST', '/v1/staff/login', null, async ({ db, request, body }) => {
  await limit(db, request, 'auth', 20);
  const input = await body();
  const code = text(input.staffId, 'staffId', { max: 40 }).toUpperCase();
  const password = text(input.password, 'password', { max: 200 });
  const row = await db.prepare('SELECT * FROM staff WHERE staff_code = ? AND active = 1').bind(code).first();
  await checkLogin(db, 'staff', row, password);
  return json({ ...(await createSession(db, 'staff', row.id)), staff: staffProfile(row) });
});

route('POST', '/v1/staff/logout', 'staff', async ({ db, session, body }) => {
  const pushToken = text((await body()).pushToken, 'pushToken', { max: 4096, required: false });
  await db.batch([
    db.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(session.tokenHash),
    db.prepare(`DELETE FROM push_devices WHERE token = ? AND role = 'staff'`).bind(pushToken),
    db.prepare('UPDATE staff SET online = 0 WHERE id = ?').bind(session.id),
  ]);
  return json({ ok: true });
});

route('GET', '/v1/staff/me', 'staff', async ({ staff }) => json({ staff: staffProfile(staff) }));

route('PATCH', '/v1/staff/me', 'staff', async ({ db, session, body }) => {
  const input = await body();
  const columns = { online: 'online', shareLocation: 'share_location', acceptCalls: 'accept_calls' };
  const changes = Object.keys(columns).filter((key) => typeof input[key] === 'boolean');
  if (!changes.length) throw new HttpError(400, 'nothing_to_change', 'Send online, shareLocation or acceptCalls as true or false.');
  await db
    .prepare(`UPDATE staff SET ${changes.map((key) => `${columns[key]} = ?`).join(', ')} WHERE id = ?`)
    .bind(...changes.map((key) => bool(input[key])), session.id)
    .run();
  return json({ staff: staffProfile(await db.prepare('SELECT * FROM staff WHERE id = ?').bind(session.id).first()) });
});

route('POST', '/v1/staff/location', 'staff', async ({ db, session, staff, body }) => {
  const input = await body();
  const lat = coordinate(input.lat, 'lat', 90);
  const lng = coordinate(input.lng, 'lng', 180);
  if (!staff.share_location) return json({ ok: true, stored: false });
  await db.prepare('UPDATE staff SET lat = ?, lng = ?, located_at = ? WHERE id = ?').bind(lat, lng, now(), session.id).run();
  return json({ ok: true, stored: true });
});

route('GET', '/v1/staff/orders', 'staff', async ({ db, env, session }) => {
  // "Today" follows the shop's time zone.
  const today = dayStart(shopOf(env));
  const orders = await all(
    db
      .prepare(
        `SELECT * FROM orders WHERE
           (status = 'new' AND (staff_id IS NULL OR staff_id = ?1) AND payment_status IN (${WORKABLE_SQL})
              AND id NOT IN (SELECT order_id FROM order_declines WHERE staff_id = ?1))
           OR (staff_id = ?1 AND status IN ('packing', 'ready', 'onway', 'arrived'))
           OR (staff_id = ?1 AND status IN ('delivered', 'returned') AND finished_at >= ?2)
         ORDER BY created_at DESC LIMIT 100`,
      )
      .bind(session.id, today),
  );
  const shaped = [];
  for (const order of orders) shaped.push(await shapeOrder(env, order, await getItems(db, order.id)));
  return json({ orders: shaped });
});

route('GET', '/v1/staff/orders/:id', 'staff', async ({ env, db, session, params }) => {
  const order = await getOrder(db, params.id);
  if (order.staff_id !== session.id && !(order.status === 'new' && order.staff_id == null)) {
    throw new HttpError(403, 'not_yours', 'This order belongs to someone else.');
  }
  if (!WORKABLE.includes(order.payment_status)) throw new HttpError(404, 'not_found', 'This order does not exist.');
  return json({ order: await shapeOrder(env, order, await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/confirm', 'staff', async ({ env, db, ctx, session, params }) => {
  const order = await getOrder(db, params.id);
  // Whoever confirms first gets the order.
  const result = await db
    .prepare(
      `UPDATE orders SET status = 'packing', staff_id = ?1, confirmed_at = ?2
       WHERE id = ?3 AND status = 'new' AND (staff_id IS NULL OR staff_id = ?1) AND payment_status IN (${WORKABLE_SQL})`,
    )
    .bind(session.id, now(), order.id)
    .run();
  if (!result.meta.changes) throw new HttpError(409, 'taken', 'Someone else already took this order.');
  await (await addMessage(env, db, `order:${order.id}`, 'system', 'Your order was confirmed and is being packed.')).run();
  tellCustomer(env, db, ctx, order, 'Your order was confirmed and is being packed.');
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/decline', 'staff', async ({ env, db, session, params, body }) => {
  const order = await getOrder(db, params.id);
  const reason = text((await body()).reason, 'reason', { max: 200 });
  if (order.status !== 'new') throw new HttpError(409, 'wrong_status', 'Only a new order can be passed on.');
  await db.batch([
    db.prepare('INSERT OR REPLACE INTO order_declines (order_id, staff_id, reason, created_at) VALUES (?, ?, ?, ?)').bind(order.id, session.id, reason, now()),
    db.prepare(`UPDATE orders SET staff_id = NULL WHERE id = ? AND staff_id = ? AND status = 'new'`).bind(order.id, session.id),
    await addMessage(env, db, `staff:${session.id}`, 'staff', `I can't take ${order.code}: ${reason}.`),
  ]);
  return json({ ok: true });
});

/**
 * While packing: tick an item, untick it, pack less than ordered (1.3 of
 * 2 kg), replace it or take it off the order. The customer pays only what is
 * packed: the card is charged when packing is finished.
 */
route('POST', '/v1/staff/orders/:id/items/:productId', 'staff', async ({ env, db, ctx, session, params, body }) => {
  const order = await ownOrder(db, params.id, session.id);
  if (order.status !== 'packing') throw new HttpError(409, 'wrong_status', 'Items can only be changed while packing.');
  const input = await body();
  const item = await db.prepare('SELECT * FROM order_items WHERE order_id = ? AND product_id = ?').bind(order.id, params.productId).first();
  if (!item) throw new HttpError(404, 'not_found', 'This product is not on the order.');
  const done = item.state === 'replaced' || item.state === 'removed';
  const setState = (state) => db.prepare('UPDATE order_items SET state = ? WHERE order_id = ? AND product_id = ?').bind(state, order.id, item.product_id);
  const time = now();

  let note = null;
  if (input.action === 'packed' || input.action === 'unpacked') {
    if (done) throw new HttpError(409, 'already_handled', 'This item was already replaced or removed.');
    await db
      .prepare('UPDATE order_items SET state = ?, packed_quantity = NULL WHERE order_id = ? AND product_id = ?')
      .bind(input.action === 'packed' ? 'packed' : 'open', order.id, item.product_id)
      .run();
  } else if (input.action === 'quantity') {
    if (done) throw new HttpError(409, 'already_handled', 'This item was already replaced or removed.');
    const amount = Number(input.quantity);
    if (!Number.isFinite(amount) || amount <= 0 || amount > item.quantity) {
      throw new HttpError(400, 'bad_quantity', `The packed amount must be more than 0 and at most ${item.quantity}.`);
    }
    const packed = Math.round(amount * 1000) / 1000;
    const short = packed < item.quantity ? packed : null;
    note = short == null ? null : `${item.name}: only ${short} instead of ${item.quantity} (${item.unit}) was there. You only pay for ${short}.`;
    await db.batch([
      db.prepare(`UPDATE order_items SET state = 'packed', packed_quantity = ? WHERE order_id = ? AND product_id = ?`).bind(short, order.id, item.product_id),
      ...(note ? [await addMessage(env, db, `order:${order.id}`, 'staff', note)] : []),
    ]);
  } else if (input.action === 'remove') {
    if (done) throw new HttpError(409, 'already_handled', 'This item was already replaced or removed.');
    note = `${item.name} is out of stock. I took it off your order; you are not charged for it.`;
    await db.batch([
      setState('removed'),
      // The reserved pieces are not on the shelf, so nothing goes back into stock.
      await addMessage(env, db, `order:${order.id}`, 'staff', note),
    ]);
  } else if (input.action === 'replace') {
    if (done) throw new HttpError(409, 'already_handled', 'This item was already replaced or removed.');
    const replacementId = text(input.replacementId, 'replacementId', { max: 60 });
    const replacement = await db.prepare('SELECT id, name, unit, price FROM products WHERE id = ? AND visible = 1').bind(replacementId).first();
    if (!replacement || replacement.id === item.product_id) throw new HttpError(400, 'unknown_product', 'This replacement is not available.');
    try {
      await db.batch([
        db.prepare('UPDATE products SET stock = stock - ?, updated_at = ? WHERE id = ?').bind(item.quantity, time, replacement.id),
        db
          .prepare(
            `UPDATE order_items SET state = 'replaced', replacement_id = ?, replacement_name = ?, replacement_unit = ?, replacement_price = ?
             WHERE order_id = ? AND product_id = ?`,
          )
          .bind(replacement.id, replacement.name, replacement.unit, replacement.price, order.id, item.product_id),
        await addMessage(env, db, `order:${order.id}`, 'staff', `${item.name} is out of stock. I packed ${replacement.name} instead. Tell me if that is not okay.`),
      ]);
      note = `${item.name} is out of stock. ${replacement.name} was packed instead.`;
    } catch (error) {
      if (String(error?.message || error).includes('CHECK')) throw new HttpError(409, 'out_of_stock', 'The replacement is out of stock too.');
      throw error;
    }
  } else {
    throw new HttpError(400, 'bad_action', '"action" must be packed, unpacked, quantity, replace or remove.');
  }
  await recalculate(db, order.id);
  if (note) tellCustomer(env, db, ctx, order, note);
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/packed', 'staff', async ({ db, env, session, params }) => {
  const order = await ownOrder(db, params.id, session.id);
  const open = await db.prepare(`SELECT COUNT(*) AS n FROM order_items WHERE order_id = ? AND state = 'open'`).bind(order.id).first();
  if (open.n) throw new HttpError(409, 'items_open', 'Tick every item first, or mark it as not available.');
  if (order.status !== 'packing') throw new HttpError(409, 'wrong_status', 'The order is not in the right state for this step.');
  // Now the real amount is known: charge it. Fails without moving the order on.
  if (paymentsOn(env)) await capturePayment(env, db, order);
  await advance(db, order, session.id, ['packing'], 'ready', { packed_at: now() });
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/start', 'staff', async ({ env, db, ctx, session, params }) => {
  const order = await ownOrder(db, params.id, session.id);
  await advance(db, order, session.id, ['ready'], 'onway', { started_at: now() });
  await (await addMessage(env, db, `order:${order.id}`, 'system', 'Your order is on the way.')).run();
  tellCustomer(env, db, ctx, order, 'Your order is on the way.');
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/arrive', 'staff', async ({ env, db, ctx, session, params }) => {
  const order = await ownOrder(db, params.id, session.id);
  await advance(db, order, session.id, ['onway'], 'arrived', { arrived_at: now() });
  await (await addMessage(env, db, `order:${order.id}`, 'system', 'Your rider has arrived.')).run();
  tellCustomer(env, db, ctx, order, 'Your rider has arrived.');
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/complete', 'staff', async ({ env, db, ctx, session, params, body }) => {
  const order = await ownOrder(db, params.id, session.id);
  const input = await body();
  const handover = text(input.handover, 'handover', { max: 80 });
  const note = text(input.note, 'note', { max: 300, required: false });
  const time = now();
  await advance(db, order, session.id, ['arrived'], 'delivered', { handover: note ? `${handover} · ${note}` : handover, finished_at: time });
  // The invoice: what was really packed and charged.
  await issueInvoice(db, shopOf(env), await getOrder(db, order.id), await getItems(db, order.id), time);
  tellCustomer(env, db, ctx, order, 'Delivered. Enjoy! Your invoice is in the app.', { kind: 'delivered' });
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

/** The customer could not be reached: the order goes back to the store and into stock. */
route('POST', '/v1/staff/orders/:id/unreachable', 'staff', async ({ env, db, session, params }) => {
  const order = await ownOrder(db, params.id, session.id);
  await advance(db, order, session.id, ['onway', 'arrived'], 'returned', {
    problem: 'Customer not reachable', handover: 'Not delivered · returned to store', finished_at: now(),
  });
  await db.batch([
    ...restockStatements(db, await getItems(db, order.id)),
    await addMessage(env, db, `staff:${session.id}`, 'staff', `${order.code}: customer not reachable. I'm bringing the order back.`),
  ]);
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/problem', 'staff', async ({ env, db, session, params, body }) => {
  const order = await ownOrder(db, params.id, session.id);
  if (!ACTIVE.includes(order.status)) throw new HttpError(409, 'wrong_status', 'A problem can only be reported for an order in progress.');
  const input = await body();
  const reason = text(input.reason, 'reason', { max: 80 });
  const note = text(input.note, 'note', { max: 300, required: false });
  await db.batch([
    db.prepare('UPDATE orders SET problem = ? WHERE id = ?').bind(reason, order.id),
    await addMessage(env, db, `staff:${session.id}`, 'staff', note ? `${order.code}: ${reason}. ${note}` : `${order.code}: ${reason}.`),
  ]);
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/feedback', 'staff', async ({ env, db, session, params, body }) => {
  const order = await ownOrder(db, params.id, session.id);
  if (order.status !== 'delivered' && order.status !== 'returned') throw new HttpError(409, 'wrong_status', 'Feedback is given after the delivery.');
  const input = await body();
  const tags = Array.isArray(input.tags) ? input.tags.slice(0, 8).map((tag) => text(tag, 'tags', { max: 40 })) : [];
  const note = text(input.note, 'note', { max: 300, required: false });
  const parts = [...tags, ...(note ? [note] : [])];
  if (!parts.length) throw new HttpError(400, 'empty', 'Pick a point or write a note first.');
  await db.prepare('UPDATE orders SET feedback = ? WHERE id = ?').bind(parts.join(' · '), order.id).run();
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

/** Chats of a rider: `store`, or the id of one of their orders. */
async function staffThread(db, session, chat) {
  if (chat === 'store') return `staff:${session.id}`;
  const order = await ownOrder(db, chat, session.id);
  return `order:${order.id}`;
}

route('GET', '/v1/staff/chats/:chat', 'staff', async ({ env, db, session, params }) =>
  json({ messages: await getMessages(env, db, await staffThread(db, session, params.chat)) }));

route('POST', '/v1/staff/chats/:chat', 'staff', async ({ env, db, ctx, session, params, body }) => {
  const thread = await staffThread(db, session, params.chat);
  const message = text((await body()).text, 'text', { max: 1000 });
  await (await addMessage(env, db, thread, 'staff', message)).run();
  if (thread.startsWith('order:')) tellCustomer(env, db, ctx, await getOrder(db, thread.slice(6)), message.slice(0, 200), { kind: 'chat' });
  return json({ messages: await getMessages(env, db, thread) }, 201);
});

// ------------------------------------------------------------- store owner

/** Creates the first owner account. Works only once and only with the setup key. */
route('POST', '/v1/setup', null, async ({ db, env, body }) => {
  const input = await body();
  if (!env.SETUP_KEY || text(input.setupKey, 'setupKey', { max: 200 }) !== env.SETUP_KEY) {
    throw new HttpError(403, 'forbidden', 'The setup key is missing or wrong.');
  }
  const existing = await db.prepare('SELECT COUNT(*) AS n FROM owners').first();
  if (existing.n) throw new HttpError(409, 'already_set_up', 'An owner account already exists.');
  const email = text(input.email, 'email', { max: 120 }).toLowerCase();
  const password = text(input.password, 'password', { max: 200 });
  if (password.length < 10) throw new HttpError(400, 'weak_password', 'The password needs at least 10 characters.');
  await db.batch([
    db.prepare('INSERT INTO owners (email, name, password_hash, created_at) VALUES (?, ?, ?, ?)')
      .bind(email, text(input.name, 'name', { max: 80, required: false }), await hashPassword(password), now()),
    // A new shop starts with the name and delivery rules of its settings file.
    db.prepare('UPDATE store SET name = ?, free_delivery_from = ?, delivery_fee = ?, updated_at = ? WHERE id = 1').bind(
      text(input.storeName, 'storeName', { max: 80, required: false }) || shopOf(env).name,
      shopOf(env).delivery?.freeFrom ?? 3000,
      shopOf(env).delivery?.fee ?? 500,
      now(),
    ),
  ]);
  return json({ ok: true }, 201);
});

route('POST', '/v1/owner/login', null, async ({ db, env, request, body }) => {
  await limit(db, request, 'auth', 20);
  const input = await body();
  const email = text(input.email, 'email', { max: 120 }).toLowerCase();
  const password = text(input.password, 'password', { max: 200 });
  const row = await db.prepare('SELECT * FROM owners WHERE email = ?').bind(email).first();
  await checkLogin(db, 'owners', row, password);
  // Two-step login: after the password, the six-digit code from the authenticator app.
  if (row.totp_on) {
    if (!input.code) throw new HttpError(401, 'code_required', 'Enter the six-digit code from your authenticator app.');
    if (!(await totpCheck(await unseal(env, row.totp), input.code))) {
      await db.prepare('UPDATE owners SET failed_logins = failed_logins + 1 WHERE id = ?').bind(row.id).run();
      throw new HttpError(401, 'wrong_code', 'The code is not correct.');
    }
  }
  const session = await createSession(db, 'owner', row.id);
  await audit(db, { role: 'owner', id: row.id }, 'login');
  return json({ ...session, owner: { email: row.email, name: row.name, twoStep: Boolean(row.totp_on) } });
});

route('GET', '/v1/owner/security', 'owner', async ({ db, session }) => {
  const row = await db.prepare('SELECT totp_on FROM owners WHERE id = ?').bind(session.id).first();
  return json({ twoStep: Boolean(row.totp_on) });
});

/** Starts the two-step login: a new secret for the authenticator app. Active only after /confirm. */
route('POST', '/v1/owner/2fa/start', 'owner', async ({ db, env, session }) => {
  const row = await db.prepare('SELECT email, totp_on FROM owners WHERE id = ?').bind(session.id).first();
  if (row.totp_on) throw new HttpError(409, 'already_on', 'Two-step login is already switched on.');
  const secret = totpSecret();
  await db.prepare('UPDATE owners SET totp = ? WHERE id = ?').bind(await seal(env, secret), session.id).run();
  return json({ secret, uri: totpUri(secret, row.email, `${shopOf(env).shortName} Dashboard`) });
});

route('POST', '/v1/owner/2fa/confirm', 'owner', async ({ db, env, session, body }) => {
  const row = await db.prepare('SELECT totp FROM owners WHERE id = ?').bind(session.id).first();
  if (!row.totp || !(await totpCheck(await unseal(env, row.totp), (await body()).code))) {
    throw new HttpError(400, 'wrong_code', 'The code is not correct. Check the time on your phone and try again.');
  }
  await db.prepare('UPDATE owners SET totp_on = 1 WHERE id = ?').bind(session.id).run();
  await audit(db, session, 'two_step_on');
  return json({ twoStep: true });
});

route('POST', '/v1/owner/2fa/off', 'owner', async ({ db, env, session, body }) => {
  const input = await body();
  const row = await db.prepare('SELECT * FROM owners WHERE id = ?').bind(session.id).first();
  await checkLogin(db, 'owners', row, text(input.password, 'password', { max: 200 }));
  if (row.totp_on && !(await totpCheck(await unseal(env, row.totp), input.code))) throw new HttpError(400, 'wrong_code', 'The code is not correct.');
  await db.prepare('UPDATE owners SET totp_on = 0, totp = NULL WHERE id = ?').bind(session.id).run();
  await audit(db, session, 'two_step_off');
  return json({ twoStep: false });
});

/** Privacy: time limit and "delete now" for the dashboard. */
route('GET', '/v1/owner/privacy', 'owner', async ({ db, env }) => {
  const weeks = Number(shopOf(env).privacy?.retentionWeeks ?? 8);
  const [kept, removed, customers] = await Promise.all([
    db.prepare("SELECT COUNT(*) AS n FROM orders WHERE pii_removed_at IS NULL").first(),
    db.prepare('SELECT COUNT(*) AS n FROM orders WHERE pii_removed_at IS NOT NULL').first(),
    db.prepare('SELECT COUNT(*) AS n FROM customers').first(),
  ]);
  return json({ retentionWeeks: weeks, ordersWithPersonalData: kept.n, ordersAnonymous: removed.n, customerAccounts: customers.n });
});

route('POST', '/v1/owner/privacy/run', 'owner', async ({ db, env, session, body }) => {
  const input = await body();
  const weeks = input.weeks == null ? null : integer(input.weeks, 'weeks', { min: 0, max: 520 });
  const removed = await removeOldPersonalData(env, db, weeks);
  await audit(db, session, 'privacy_run', '', `${removed} orders made anonymous`);
  return json({ removed });
});

route('GET', '/v1/owner/audit', 'owner', async ({ db }) =>
  json({ entries: (await all(db.prepare('SELECT at, actor, action, target, detail FROM audit_log ORDER BY id DESC LIMIT 200'))) }));

route('POST', '/v1/owner/logout', 'owner', async ({ db, session }) => {
  await db.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(session.tokenHash).run();
  return json({ ok: true });
});

route('GET', '/v1/owner/store', 'owner', async ({ db }) => {
  const store = await getStore(db);
  return json({ store: { name: store.name, open: Boolean(store.is_open), freeDeliveryFrom: store.free_delivery_from, deliveryFee: store.delivery_fee } });
});

route('PATCH', '/v1/owner/store', 'owner', async ({ db, body, session }) => {
  const input = await body();
  const sets = [];
  const values = [];
  if (typeof input.open === 'boolean') { sets.push('is_open = ?'); values.push(bool(input.open)); }
  if (input.name != null) { sets.push('name = ?'); values.push(text(input.name, 'name', { max: 80 })); }
  if (input.freeDeliveryFrom != null) { sets.push('free_delivery_from = ?'); values.push(integer(input.freeDeliveryFrom, 'freeDeliveryFrom')); }
  if (input.deliveryFee != null) { sets.push('delivery_fee = ?'); values.push(integer(input.deliveryFee, 'deliveryFee')); }
  if (!sets.length) throw new HttpError(400, 'nothing_to_change', 'Nothing to change.');
  await db.prepare(`UPDATE store SET ${sets.join(', ')}, updated_at = ? WHERE id = 1`).bind(...values, now()).run();
  const store = await getStore(db);
  await audit(db, session, 'store_changed', '');
  return json({ store: { name: store.name, open: Boolean(store.is_open), freeDeliveryFrom: store.free_delivery_from, deliveryFee: store.delivery_fee } });
});

route('GET', '/v1/owner/orders', 'owner', async ({ env, db, url }) => {
  const status = url.searchParams.get('status');
  const since = url.searchParams.get('since') || new Date(Date.now() - 7 * 86_400_000).toISOString();
  const groups = { open: ['new', ...ACTIVE], done: ['delivered', 'returned', 'cancelled'] };
  const statuses = status ? groups[status] || [status] : null;
  const orders = await all(
    statuses
      ? db.prepare(`SELECT * FROM orders WHERE created_at >= ? AND status IN (${statuses.map(() => '?').join(', ')}) ORDER BY created_at DESC LIMIT 300`).bind(since, ...statuses)
      : db.prepare('SELECT * FROM orders WHERE created_at >= ? ORDER BY created_at DESC LIMIT 300').bind(since),
  );
  return json({ orders: await Promise.all(orders.map((order) => shapeOrder(env, order, null))) });
});

route('GET', '/v1/owner/orders/:id', 'owner', async ({ env, db, params }) => {
  const order = await getOrder(db, params.id);
  const refunds = await all(db.prepare('SELECT amount, reason, status, created_at FROM refunds WHERE order_id = ? ORDER BY id').bind(order.id));
  return json({
    order: await shapeOrder(env, order, await getItems(db, order.id)),
    messages: await getMessages(env, db, `order:${order.id}`),
    refunds: refunds.map((r) => ({ amount: r.amount, reason: r.reason, status: r.status, at: r.created_at })),
    invoices: await orderInvoices(db, shopOf(env), order.id),
  });
});

/** Asks Stripe for the current state of the payment, e.g. after a change in the Stripe dashboard. */
route('POST', '/v1/owner/orders/:id/payment/sync', 'owner', async ({ db, env, params }) => {
  let order = await getOrder(db, params.id);
  if (paymentsOn(env)) order = await syncPayment(env, db, order);
  return json({ order: await shapeOrder(env, order, await getItems(db, order.id)) });
});

/** Refund after the charge: all that is left, or a part. Amount in fils. */
route('POST', '/v1/owner/orders/:id/refund', 'owner', async ({ db, env, ctx, params, body, session }) => {
  const input = await body();
  const order = await getOrder(db, params.id);
  const reason = text(input.reason, 'reason', { max: 200 });
  const left = order.amount_captured - order.amount_refunded;
  const amount = input.amount == null ? left : integer(input.amount, 'amount', { min: 1, max: 10_000_000 });
  if (amount <= 0) throw new HttpError(409, 'nothing_left', 'There is nothing left to refund.');
  await refundPayment(env, db, order, amount, reason);
  await (await addMessage(env, db, `order:${order.id}`, 'system', `The store refunded ${money(shopOf(env), amount)}. It reaches your card in 5 to 10 working days.`)).run();
  // After delivery the invoice exists: the refund gets a credit note.
  await issueCreditNote(db, shopOf(env), order, amount, reason, now());
  tellCustomer(env, db, ctx, order, `The store refunded ${money(shopOf(env), amount)}.`);
  await audit(db, session, 'refund', params.id);
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/owner/orders/:id/assign', 'owner', async ({ env, db, ctx, params, body, session }) => {
  const order = await getOrder(db, params.id);
  const staffId = (await body()).staffId;
  if (!['new', 'packing', 'ready'].includes(order.status)) throw new HttpError(409, 'wrong_status', 'The rider cannot be changed once the order is on the way.');
  if (staffId == null) {
    if (order.status !== 'new') throw new HttpError(409, 'wrong_status', 'An order in progress needs a rider.');
    await db.prepare('UPDATE orders SET staff_id = NULL WHERE id = ?').bind(order.id).run();
  } else {
    const staff = await db.prepare('SELECT id FROM staff WHERE id = ? AND active = 1').bind(integer(staffId, 'staffId', { min: 1 })).first();
    if (!staff) throw new HttpError(400, 'unknown_staff', 'This team member does not exist or is deactivated.');
    await db.batch([
      db.prepare('UPDATE orders SET staff_id = ? WHERE id = ?').bind(staff.id, order.id),
      db.prepare('DELETE FROM order_declines WHERE order_id = ? AND staff_id = ?').bind(order.id, staff.id),
    ]);
    tellStaff(env, db, ctx, [staff.id], 'Order for you', `${order.code} was given to you by the store.`, { orderId: order.id, kind: 'assigned' });
  }
  await audit(db, session, 'rider_assigned', params.id);
  return json({ order: await shapeOrder(env, await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/owner/orders/:id/cancel', 'owner', async ({ db, env, ctx, params, body, session }) => {
  const reason = text((await body()).reason, 'reason', { max: 200, required: false }) || 'Cancelled by the store';
  const order = await cancelOrder(env, db, (await getOrder(db, params.id)).id, reason);
  tellCustomer(env, db, ctx, order, 'The store cancelled your order. You will not be charged.');
  await audit(db, session, 'order_cancelled', params.id);
  return json({ order: await shapeOrder(env, order, await getItems(db, order.id)) });
});

const shapeProduct = (p) => ({
  id: p.id, categoryId: p.category_id, name: p.name, unit: p.unit, price: p.price, oldPrice: p.old_price,
  stock: p.stock, reorderLevel: p.reorder_level, visible: Boolean(p.visible), imageUrl: p.image_url,
  level: p.stock === 0 ? 'out' : p.stock <= p.reorder_level ? 'low' : 'ok',
});

route('GET', '/v1/owner/categories', 'owner', async ({ db }) =>
  json({ categories: (await all(db.prepare('SELECT id, name, short_name, tint, sort FROM categories ORDER BY sort'))).map((c) => ({ id: c.id, name: c.name, shortName: c.short_name, tint: c.tint })) }));

route('POST', '/v1/owner/categories', 'owner', async ({ db, body, session }) => {
  const input = await body();
  const name = text(input.name, 'name', { max: 60 });
  const id = name.toLowerCase().normalize('NFKD').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 40) || `cat-${randomToken(4).toLowerCase()}`;
  const tint = /^#[0-9A-Fa-f]{6}$/.test(input.tint || '') ? input.tint : '#E8EBE0';
  try {
    await db
      .prepare('INSERT INTO categories (id, name, short_name, tint, sort) VALUES (?, ?, ?, ?, (SELECT COALESCE(MAX(sort), 0) + 1 FROM categories))')
      .bind(id, name, text(input.shortName, 'shortName', { max: 24, required: false }) || name.slice(0, 24), tint)
      .run();
  } catch (error) {
    if (String(error?.message || error).includes('UNIQUE')) throw new HttpError(409, 'exists', 'A category with this name already exists.');
    throw error;
  }
  await audit(db, session, 'category_added', '');
  return json({ category: { id, name } }, 201);
});

route('GET', '/v1/owner/products', 'owner', async ({ db }) =>
  json({ products: (await all(db.prepare('SELECT * FROM products ORDER BY sort, name'))).map(shapeProduct) }));

function productChanges(input) {
  const sets = [];
  const values = [];
  const add = (column, value) => { sets.push(`${column} = ?`); values.push(value); };
  if (input.name != null) add('name', text(input.name, 'name', { max: 80 }));
  if (input.unit != null) add('unit', text(input.unit, 'unit', { max: 40 }));
  if (input.categoryId != null) add('category_id', text(input.categoryId, 'categoryId', { max: 60 }));
  if (input.price != null) add('price', integer(input.price, 'price'));
  if ('oldPrice' in input) add('old_price', input.oldPrice == null ? null : integer(input.oldPrice, 'oldPrice'));
  if (input.stock != null) add('stock', integer(input.stock, 'stock', { max: 100_000 }));
  if (input.reorderLevel != null) add('reorder_level', integer(input.reorderLevel, 'reorderLevel', { max: 100_000 }));
  if (typeof input.visible === 'boolean') add('visible', bool(input.visible));
  if ('imageUrl' in input) {
    add('image_url', input.imageUrl == null ? null : text(input.imageUrl, 'imageUrl', { max: 500 }));
    add('image_key', null);
  }
  return { sets, values };
}

route('POST', '/v1/owner/products', 'owner', async ({ db, body, session }) => {
  const input = await body();
  const id = text(input.id, 'id', { max: 60 }).toLowerCase();
  if (!/^[a-z0-9-]+$/.test(id)) throw new HttpError(400, 'bad_id', '"id" may only contain letters, digits and hyphens.');
  const category = await db.prepare('SELECT id FROM categories WHERE id = ?').bind(text(input.categoryId, 'categoryId', { max: 60 })).first();
  if (!category) throw new HttpError(400, 'unknown_category', 'This category does not exist.');
  try {
    await db
      .prepare('INSERT INTO products (id, category_id, name, unit, price, old_price, stock, reorder_level, visible, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)')
      .bind(id, category.id, text(input.name, 'name', { max: 80 }), text(input.unit, 'unit', { max: 40 }), integer(input.price, 'price'),
        input.oldPrice == null ? null : integer(input.oldPrice, 'oldPrice'), integer(input.stock ?? 0, 'stock', { max: 100_000 }),
        integer(input.reorderLevel ?? 5, 'reorderLevel', { max: 100_000 }), bool(input.visible ?? true), now())
      .run();
  } catch (error) {
    if (String(error?.message || error).includes('UNIQUE')) throw new HttpError(409, 'exists', 'A product with this id already exists.');
    throw error;
  }
  await audit(db, session, 'product_added', '');
  return json({ product: shapeProduct(await db.prepare('SELECT * FROM products WHERE id = ?').bind(id).first()) }, 201);
});

route('PATCH', '/v1/owner/products/:id', 'owner', async ({ db, env, params, body, session }) => {
  const input = await body();
  const { sets, values } = productChanges(input);
  // A picture address typed in by hand replaces an uploaded picture.
  if ('imageUrl' in input) await dropImage(env, db, params.id);
  if (!sets.length) throw new HttpError(400, 'nothing_to_change', 'Nothing to change.');
  const result = await db.prepare(`UPDATE products SET ${sets.join(', ')}, updated_at = ? WHERE id = ?`).bind(...values, now(), params.id).run();
  if (!result.meta.changes) throw new HttpError(404, 'not_found', 'This product does not exist.');
  await audit(db, session, 'product_changed', params.id);
  return json({ product: shapeProduct(await db.prepare('SELECT * FROM products WHERE id = ?').bind(params.id).first()) });
});

// --------------------------------------------------------- product pictures
// Pictures are uploaded in the dashboard (made smaller in the browser first)
// and kept in the picture store IMAGES (Cloudflare R2). The apps load them
// from /v1/images/<name>.

const IMAGE_TYPES = { 'image/webp': 'webp', 'image/jpeg': 'jpg', 'image/png': 'png' };
const IMAGE_NAME = /^p-[a-z0-9-]+-[0-9a-f]{12}\.(webp|jpg|png)$/;

/** Checks the first bytes, so only real pictures are stored whatever the file claims to be. */
function looksLike(bytes, ext) {
  const b = new Uint8Array(bytes.slice(0, 12));
  if (ext === 'jpg') return b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff;
  if (ext === 'png') return b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4e && b[3] === 0x47;
  return String.fromCharCode(...b.slice(0, 4)) === 'RIFF' && String.fromCharCode(...b.slice(8, 12)) === 'WEBP';
}

async function dropImage(env, db, productId) {
  const row = await db.prepare('SELECT image_key FROM products WHERE id = ?').bind(productId).first();
  if (row?.image_key && env.IMAGES) await env.IMAGES.delete(row.image_key).catch(() => null);
}

route('POST', '/v1/owner/products/:id/image', 'owner', async ({ db, env, request, params, session }) => {
  if (!env.IMAGES) throw new HttpError(503, 'images_off', 'The picture store is not set up for this shop yet.');
  const product = await db.prepare('SELECT id, image_key FROM products WHERE id = ?').bind(params.id).first();
  if (!product) throw new HttpError(404, 'not_found', 'This product does not exist.');
  const type = (request.headers.get('content-type') || '').split(';')[0].trim().toLowerCase();
  const ext = IMAGE_TYPES[type];
  if (!ext) throw new HttpError(415, 'bad_type', 'Send a WebP, JPEG or PNG picture.');
  const data = await request.arrayBuffer();
  if (!data.byteLength || data.byteLength > 2 * 1024 * 1024) throw new HttpError(413, 'too_large', 'The picture must be smaller than 2 MB.');
  if (!looksLike(data, ext)) throw new HttpError(415, 'bad_type', 'This file is not a picture.');
  const key = `p-${product.id}-${randomToken(6)}.${ext}`;
  await env.IMAGES.put(key, data, { httpMetadata: { contentType: type } });
  await db.prepare('UPDATE products SET image_key = ?, image_url = ?, updated_at = ? WHERE id = ?').bind(key, `/v1/images/${key}`, now(), product.id).run();
  if (product.image_key) await env.IMAGES.delete(product.image_key).catch(() => null);
  await audit(db, session, 'product_picture', product.id);
  return json({ product: shapeProduct(await db.prepare('SELECT * FROM products WHERE id = ?').bind(product.id).first()) });
});

route('DELETE', '/v1/owner/products/:id/image', 'owner', async ({ db, env, params, session }) => {
  await dropImage(env, db, params.id);
  const result = await db.prepare('UPDATE products SET image_key = NULL, image_url = NULL, updated_at = ? WHERE id = ?').bind(now(), params.id).run();
  if (!result.meta.changes) throw new HttpError(404, 'not_found', 'This product does not exist.');
  await audit(db, session, 'product_picture_removed', params.id);
  return json({ product: shapeProduct(await db.prepare('SELECT * FROM products WHERE id = ?').bind(params.id).first()) });
});

route('GET', '/v1/images/:name', null, async ({ env, params }) => {
  const object = env.IMAGES && IMAGE_NAME.test(params.name) ? await env.IMAGES.get(params.name) : null;
  if (!object) throw new HttpError(404, 'not_found', 'There is no such picture.');
  return new Response(object.body, {
    headers: {
      'content-type': object.httpMetadata?.contentType || 'image/webp',
      // A picture never changes under its name (a new upload gets a new name).
      'cache-control': 'public, max-age=31536000, immutable',
      'cross-origin-resource-policy': 'cross-origin',
      etag: object.httpEtag,
    },
  });
});

// ------------------------------------------------------ products from Excel
// The dashboard reads an Excel or CSV file and sends its rows here (at most
// 1000 per call). Either every row is fine and all are saved together, or
// nothing is saved and the answer lists the problems by line.

const slug = (value) => String(value ?? '').toLowerCase().normalize('NFKD').replace(/[̀-ͯ]/g, '')
  .replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 60);

route('POST', '/v1/owner/products/import', 'owner', async ({ db, body, session }) => {
  const input = await body(1024 * 1024);
  if (!Array.isArray(input.rows) || !input.rows.length || input.rows.length > 1000) {
    throw new HttpError(400, 'bad_rows', 'Send between 1 and 1000 rows.');
  }
  const products = new Map((await all(db.prepare('SELECT id FROM products'))).map((p) => [p.id, p]));
  const categories = await all(db.prepare('SELECT id, name, sort FROM categories'));
  const categoryOf = new Map();
  for (const c of categories) {
    categoryOf.set(c.id, c.id);
    categoryOf.set(c.name.trim().toLowerCase(), c.id);
  }
  let sort = Math.max(0, ...categories.map((c) => c.sort));
  const newCategories = [];
  const errors = [];
  const seen = new Set();
  const statements = [];
  let created = 0;
  let updated = 0;
  const time = now();

  input.rows.forEach((row, index) => {
    const line = Number.isInteger(row?.line) ? row.line : index + 2;
    const problem = (message) => errors.push({ line, message });
    if (!row || typeof row !== 'object') return problem('Empty row.');
    const name = typeof row.name === 'string' ? row.name.trim() : '';
    const id = slug(row.id || name);
    if (!id) return problem('Needs an id or a name.');
    if (seen.has(id)) return problem(`The id "${id}" appears twice in the file.`);
    seen.add(id);
    const isNew = !products.has(id);
    const number = (field, max) => {
      const value = row[field];
      if (value == null || value === '') return undefined;
      if (!Number.isInteger(value) || value < 0 || value > max) {
        problem(`"${field}" must be a whole number from 0 to ${max}.`);
        return null;
      }
      return value;
    };
    const price = number('price', 100_000_000);
    const oldPrice = number('oldPrice', 100_000_000);
    const stock = number('stock', 100_000);
    if ([price, oldPrice, stock].includes(null)) return;
    const unit = typeof row.unit === 'string' ? row.unit.trim() : '';
    if (name.length > 80 || unit.length > 40) return problem('Name (80) or unit (40 characters) is too long.');
    const imageUrl = typeof row.imageUrl === 'string' ? row.imageUrl.trim() : '';
    if (imageUrl && (!/^https:\/\/\S+$/.test(imageUrl) || imageUrl.length > 500)) return problem('"imageUrl" must be an https:// address.');

    let categoryId;
    const category = typeof row.category === 'string' ? row.category.trim() : '';
    if (category) {
      categoryId = categoryOf.get(category.toLowerCase()) || categoryOf.get(slug(category));
      if (!categoryId) {
        categoryId = slug(category);
        if (!categoryId || category.length > 40) return problem(`The category "${category}" is not a usable name.`);
        sort += 1;
        statements.push(db.prepare('INSERT INTO categories (id, name, short_name, sort) VALUES (?, ?, ?, ?)').bind(categoryId, category, category.slice(0, 16), sort));
        categoryOf.set(category.toLowerCase(), categoryId);
        categoryOf.set(categoryId, categoryId);
        newCategories.push(category);
      }
    }
    if (isNew) {
      if (!name || !unit || price === undefined || !categoryId) return problem('A new product needs name, category, unit and price.');
      statements.push(
        db.prepare(
          `INSERT INTO products (id, category_id, name, unit, price, old_price, stock, visible, image_url, updated_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        ).bind(id, categoryId, name, unit, price, oldPrice ?? null, stock ?? 0, row.visible === false ? 0 : 1, imageUrl || null, time),
      );
      created += 1;
    } else {
      const sets = [];
      const values = [];
      const add = (column, value) => { sets.push(`${column} = ?`); values.push(value); };
      if (name) add('name', name);
      if (unit) add('unit', unit);
      if (categoryId) add('category_id', categoryId);
      if (price !== undefined) add('price', price);
      if (oldPrice !== undefined) add('old_price', oldPrice);
      if (stock !== undefined) add('stock', stock);
      if (typeof row.visible === 'boolean') add('visible', bool(row.visible));
      if (imageUrl) { add('image_url', imageUrl); add('image_key', null); }
      if (!sets.length) return;
      statements.push(db.prepare(`UPDATE products SET ${sets.join(', ')}, updated_at = ? WHERE id = ?`).bind(...values, time, id));
      updated += 1;
    }
  });

  const result = { created, updated, newCategories, errors, saved: false };
  if (errors.length || input.dryRun === true || !statements.length) return json(result);
  // One transaction: all rows or none.
  await db.batch(statements);
  await audit(db, session, 'products_imported', '', `${created} new, ${updated} changed`);
  return json({ ...result, saved: true });
});

// ------------------------------------------------------------------ invoices

/** "2026-12-09" (shop time) to a UTC time stamp; end of day when `end` is set. */
function localDay(shop, value, field, end = false) {
  const parsed = /^\d{4}-\d{2}-\d{2}$/.test(value || '') ? Date.parse(`${value}T00:00:00Z`) : NaN;
  if (Number.isNaN(parsed)) throw new HttpError(400, 'bad_date', `"${field}" must be a date like 2026-12-31.`);
  const start = parsed - (shop.utcOffsetHours ?? 4) * 3_600_000;
  return new Date(start + (end ? 86_400_000 : 0)).toISOString();
}

async function invoicesBetween(db, env, url, max) {
  const shop = shopOf(env);
  const to = url.searchParams.get('to') || new Date(Date.now() + (shop.utcOffsetHours ?? 4) * 3_600_000).toISOString().slice(0, 10);
  const from = url.searchParams.get('from') || `${to.slice(0, 8)}01`;
  const rows = await all(
    db.prepare(
      `SELECT invoices.*, orders.code AS order_code FROM invoices JOIN orders ON orders.id = invoices.order_id
       WHERE issued_at >= ? AND issued_at < ? ORDER BY invoices.id DESC LIMIT ?`,
    ).bind(localDay(shop, from, 'from'), localDay(shop, to, 'to', true), max),
  );
  return { from, to, invoices: rows.map((row) => shapeInvoice(row, shop)) };
}

route('GET', '/v1/owner/invoices', 'owner', async ({ db, env, url }) => json(await invoicesBetween(db, env, url, 1000)));

/** All invoices and credit notes of a period as a CSV file for the bookkeeping (opens in Excel). */
route('GET', '/v1/owner/invoices/export', 'owner', async ({ db, env, url, session }) => {
  const { from, to, invoices } = await invoicesBetween(db, env, url, 50_000);
  const shop = shopOf(env);
  const decimals = shop.currency?.decimals ?? 2;
  const amount = (value, sign) => ((sign * value) / 10 ** decimals).toFixed(decimals);
  const cell = (value) => (/[",\n;]/.test(String(value)) ? `"${String(value).replace(/"/g, '""')}"` : String(value));
  const local = (iso) => new Date(Date.parse(iso) + (shop.utcOffsetHours ?? 4) * 3_600_000).toISOString().replace('T', ' ').slice(0, 16);
  const lines = [['Number', 'Type', 'Date', 'Order', `Net (${shop.currency?.code || 'AED'})`, 'VAT', 'Total', 'VAT rate %', 'Reason']];
  for (const inv of invoices.reverse()) {
    const sign = inv.kind === 'credit' ? -1 : 1;
    lines.push([inv.number, inv.title, local(inv.issuedAt), inv.orderCode || '', amount(inv.net, sign), amount(inv.vat, sign), amount(inv.total, sign), inv.vatRate, inv.reason || '']);
  }
  await audit(db, session, 'invoices_exported', '', `${from} to ${to}`);
  return new Response(`﻿${lines.map((line) => line.map(cell).join(',')).join('\r\n')}\r\n`, {
    headers: {
      'content-type': 'text/csv; charset=utf-8',
      'content-disposition': `attachment; filename="invoices-${from}-${to}.csv"`,
      'cache-control': 'no-store',
    },
  });
});

route('GET', '/v1/owner/staff', 'owner', async ({ db }) => {
  const rows = await all(
    db.prepare(
      `SELECT s.*, (SELECT COUNT(*) FROM orders o WHERE o.staff_id = s.id AND o.status IN ('packing', 'ready', 'onway', 'arrived')) AS active_orders
       FROM staff s ORDER BY s.active DESC, s.name`,
    ),
  );
  return json({
    staff: rows.map((row) => ({
      ...staffProfile(row),
      activeOrders: row.active_orders,
      location: row.share_location && row.lat != null ? { lat: row.lat, lng: row.lng, at: row.located_at } : null,
    })),
  });
});

/** Creates a team account. The password is shown once and has to be passed on by the owner. */
route('POST', '/v1/owner/staff', 'owner', async ({ db, body, session }) => {
  const input = await body();
  const name = text(input.name, 'name', { max: 80 });
  const phone = text(input.phone, 'phone', { max: 30, required: false });
  const role = ['rider', 'packer', 'both'].includes(input.role) ? input.role : 'rider';
  const password = readablePassword();
  const initials = name.split(/\s+/).map((word) => word[0]).join('').slice(0, 2).toUpperCase().replace(/[^A-Z]/g, '') || 'ST';
  const created = await db
    .prepare('INSERT INTO staff (staff_code, name, phone, role, password_hash, created_at) VALUES (?, ?, ?, ?, ?, ?)')
    .bind(`TMP-${randomToken(6)}`, name, phone, role, await hashPassword(password), now())
    .run();
  const id = created.meta.last_row_id;
  // Staff ID as in the designs: initials and a running number, e.g. RK-1042.
  await db.prepare('UPDATE staff SET staff_code = ? WHERE id = ?').bind(`${initials}-${1000 + id}`, id).run();
  await audit(db, session, 'staff_added', '');
  return json({ staff: staffProfile(await db.prepare('SELECT * FROM staff WHERE id = ?').bind(id).first()), oneTimePassword: password }, 201);
});

route('PATCH', '/v1/owner/staff/:id', 'owner', async ({ db, params, body, session }) => {
  const input = await body();
  const sets = [];
  const values = [];
  if (input.name != null) { sets.push('name = ?'); values.push(text(input.name, 'name', { max: 80 })); }
  if (input.phone != null) { sets.push('phone = ?'); values.push(text(input.phone, 'phone', { max: 30, required: false })); }
  if (['rider', 'packer', 'both'].includes(input.role)) { sets.push('role = ?'); values.push(input.role); }
  if (typeof input.active === 'boolean') { sets.push('active = ?'); values.push(bool(input.active)); }
  if (!sets.length) throw new HttpError(400, 'nothing_to_change', 'Nothing to change.');
  const id = Number(params.id);
  const result = await db.prepare(`UPDATE staff SET ${sets.join(', ')} WHERE id = ?`).bind(...values, id).run();
  if (!result.meta.changes) throw new HttpError(404, 'not_found', 'This team member does not exist.');
  // A deactivated account is logged out everywhere at once.
  if (input.active === false) {
    await db.batch([
      db.prepare(`DELETE FROM sessions WHERE role = 'staff' AND subject_id = ?`).bind(id),
      db.prepare('UPDATE staff SET online = 0 WHERE id = ?').bind(id),
      db.prepare(`DELETE FROM push_devices WHERE role = 'staff' AND subject_id = ?`).bind(id),
    ]);
  }
  await audit(db, session, 'staff_changed', params.id);
  return json({ staff: staffProfile(await db.prepare('SELECT * FROM staff WHERE id = ?').bind(id).first()) });
});

route('POST', '/v1/owner/staff/:id/reset-password', 'owner', async ({ db, params, session }) => {
  const id = Number(params.id);
  const password = readablePassword();
  const result = await db.prepare('UPDATE staff SET password_hash = ?, failed_logins = 0, locked_until = NULL WHERE id = ?').bind(await hashPassword(password), id).run();
  if (!result.meta.changes) throw new HttpError(404, 'not_found', 'This team member does not exist.');
  await db.prepare(`DELETE FROM sessions WHERE role = 'staff' AND subject_id = ?`).bind(id).run();
  await audit(db, session, 'staff_password_reset', params.id);
  return json({ oneTimePassword: password });
});

route('GET', '/v1/owner/staff/:id/messages', 'owner', async ({ env, db, params }) =>
  json({ messages: await getMessages(env, db, `staff:${Number(params.id)}`) }));

route('POST', '/v1/owner/staff/:id/messages', 'owner', async ({ env, db, ctx, params, body }) => {
  const thread = `staff:${Number(params.id)}`;
  const message = text((await body()).text, 'text', { max: 1000 });
  await (await addMessage(env, db, thread, 'store', message)).run();
  tellStaff(env, db, ctx, [Number(params.id)], 'Store', message.slice(0, 200), { kind: 'store_chat' });
  return json({ messages: await getMessages(env, db, thread) }, 201);
});

/** Figures for the dashboard. range: today, d7 or d30 (shop time). */
route('GET', '/v1/owner/kpis', 'owner', async ({ db, env, url }) => {
  const range = url.searchParams.get('range') || 'today';
  const days = { today: 1, d7: 7, d30: 30 }[range];
  if (!days) throw new HttpError(400, 'bad_range', '"range" must be today, d7 or d30.');
  const shop = shopOf(env);
  const since = dayStart(shop, days - 1);

  const [sums, byStatus, byHour, top, low] = await Promise.all([
    db
      .prepare(
        `SELECT COUNT(*) AS orders,
                SUM(status = 'cancelled') AS cancelled,
                SUM(status IN ('delivered')) AS delivered,
                COALESCE(SUM(CASE WHEN status = 'delivered' THEN total - amount_refunded END), 0) AS revenue,
                COALESCE(SUM(amount_refunded), 0) AS refunded,
                AVG(CASE WHEN status = 'delivered' AND deliver_now = 1
                         THEN (julianday(finished_at) - julianday(created_at)) * 1440 END) AS delivery_minutes
         FROM orders WHERE created_at >= ? AND payment_status IN (${WORKABLE_SQL}, 'released')`,
      )
      .bind(since)
      .first(),
    all(db.prepare(`SELECT status, COUNT(*) AS n FROM orders WHERE status IN ('new', 'packing', 'ready', 'onway', 'arrived') GROUP BY status`)),
    all(db.prepare(`SELECT CAST(strftime('%H', created_at, ?) AS INTEGER) AS hour, COUNT(*) AS n FROM orders WHERE created_at >= ? AND status != 'cancelled' GROUP BY hour ORDER BY hour`).bind(localModifier(shop), since)),
    all(
      db
        .prepare(
          `SELECT i.product_id AS id, i.name, SUM(i.quantity) AS pieces, SUM(i.quantity * i.price) AS revenue
           FROM order_items i JOIN orders o ON o.id = i.order_id
           WHERE o.created_at >= ? AND o.status != 'cancelled' AND i.state != 'removed'
           GROUP BY i.product_id, i.name ORDER BY pieces DESC LIMIT 5`,
        )
        .bind(since),
    ),
    db.prepare('SELECT SUM(stock = 0) AS out, SUM(stock > 0 AND stock <= reorder_level) AS low FROM products WHERE visible = 1').first(),
  ]);

  const delivered = sums.delivered || 0;
  return json({
    range,
    since,
    orders: sums.orders || 0,
    delivered,
    cancelled: sums.cancelled || 0,
    revenue: sums.revenue,
    refunded: sums.refunded,
    averageBasket: delivered ? Math.round(sums.revenue / delivered) : 0,
    averageDeliveryMinutes: sums.delivery_minutes == null ? null : Math.round(sums.delivery_minutes),
    openNow: Object.fromEntries(byStatus.map((row) => [row.status, row.n])),
    ordersByHour: byHour.map((row) => ({ hour: row.hour, orders: row.n })),
    topProducts: top,
    stock: { out: low.out || 0, low: low.low || 0 },
  });
});

// ------------------------------------------------------------------ Stripe

/** Stripe reports payment changes here. Only works when STRIPE_WEBHOOK_SECRET is set. */
route('POST', '/v1/stripe/webhook', null, async ({ db, env, ctx, request }) => {
  const event = await verifyWebhook(env, request);
  const object = event.data?.object || {};
  const intentId = object.object === 'payment_intent' ? object.id : object.payment_intent;
  if (intentId) {
    const order = await db.prepare('SELECT * FROM orders WHERE payment_intent_id = ?').bind(intentId).first();
    if (order) {
      const after = object.object === 'payment_intent' ? await applyIntent(db, order, object) : await syncPayment(env, db, order);
      if (!WORKABLE.includes(order.payment_status) && after) await announceOrder(env, db, ctx, await getOrder(db, order.id));
    }
  }
  return json({ received: true });
});

// ------------------------------------------------------------------ plumbing

/**
 * Cross-site access. The apps need none and the dashboard is served from the
 * same address, so by default no other website may call this server.
 * ALLOWED_ORIGINS can list exceptions (comma separated).
 */
function corsHeaders(request, env) {
  const allowed = String(env.ALLOWED_ORIGINS || '').split(',').map((entry) => entry.trim()).filter(Boolean);
  const origin = request.headers.get('origin');
  const allow = allowed.includes('*') ? '*' : allowed.includes(origin) ? origin : null;
  if (!allow) return {};
  return {
    'access-control-allow-origin': allow,
    'access-control-allow-methods': 'GET, POST, PATCH, PUT, DELETE, OPTIONS',
    'access-control-allow-headers': 'authorization, content-type, x-tracking-token',
    'access-control-max-age': '86400',
    vary: 'origin',
  };
}

/** Sent with every answer of the server (the dashboard files get theirs from store-dashboard/web/_headers). */
const SECURITY_HEADERS = {
  'strict-transport-security': 'max-age=31536000; includeSubDomains',
  'x-content-type-options': 'nosniff',
  'x-frame-options': 'DENY',
  'referrer-policy': 'no-referrer',
  'permissions-policy': 'camera=(), microphone=(), geolocation=()',
  'cross-origin-resource-policy': 'same-origin',
  'cache-control': 'no-store',
};

async function handle(request, env, ctx) {
  const url = new URL(request.url);
  const path = url.pathname.replace(/\/+$/, '') || '/';
  if (request.method === 'OPTIONS') return new Response(null, { status: 204 });

  let known = false;
  for (const entry of routes) {
    const match = entry.regex.exec(path);
    if (!match) continue;
    known = true;
    if (entry.method !== request.method) continue;

    const db = env.DB;
    const params = Object.fromEntries(entry.names.map((name, index) => [name, decodeURIComponent(match[index + 1])]));
    const context = { request, env, ctx, db, url, params, body: (limit) => readBody(request, limit), session: null, staff: null, customer: null };
    if (entry.role) {
      const session = await sessionFrom(request, db);
      if (!session || session.role !== entry.role) throw new HttpError(401, 'login_required', 'Please log in again.');
      context.session = session;
      if (entry.role === 'staff') {
        context.staff = await db.prepare('SELECT * FROM staff WHERE id = ? AND active = 1').bind(session.id).first();
        if (!context.staff) throw new HttpError(401, 'login_required', 'This account was deactivated.');
      }
      if (entry.role === 'customer') {
        context.customer = await db.prepare('SELECT * FROM customers WHERE id = ?').bind(session.id).first();
        if (!context.customer) throw new HttpError(401, 'login_required', 'Please sign in again.');
      }
    }
    return entry.handler(context);
  }
  if (known) throw new HttpError(405, 'wrong_method', 'This address does not support that method.');
  throw new HttpError(404, 'not_found', 'There is nothing at this address.');
}

export default {
  async fetch(request, env, ctx) {
    let response;
    try {
      response = await handle(request, env, ctx);
    } catch (error) {
      if (error instanceof HttpError) {
        response = json({ error: { code: error.code, message: error.message } }, error.status);
      } else {
        console.error(error);
        response = json({ error: { code: 'server_error', message: 'Something went wrong on the server.' } }, 500);
      }
    }
    const headers = new Headers(response.headers);
    for (const [name, value] of Object.entries({ ...SECURITY_HEADERS, ...corsHeaders(request, env) })) {
      if (!headers.has(name)) headers.set(name, value);
    }
    return new Response(response.body, { status: response.status, headers });
  },

  /**
   * Every 10 minutes (see wrangler.jsonc): picks up missed payments, drops
   * unpaid orders and deletes personal data older than the shop's time limit.
   */
  async scheduled(controller, env, ctx) {
    ctx.waitUntil(removeOldPersonalData(env, env.DB).then((n) => n && console.log(`Privacy clean-up: ${n} orders`)));
    const hourAgo = new Date(Date.now() - 3_600_000).toISOString().slice(0, 16);
    ctx.waitUntil(env.DB.prepare('DELETE FROM geo_calls WHERE substr(key, instr(key, \'|\') + 1) < ?').bind(hourAgo).run());
    ctx.waitUntil(
      cleanUpPayments(env, env.DB, (id, reason) => cancelOrder(env, env.DB, id, reason, 'The order was not paid and has been dropped.')).then(
        (result) => console.log('Payment clean-up', JSON.stringify(result)),
      ),
    );
  },
};
