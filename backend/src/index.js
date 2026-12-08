// The shop's server: one place for the customer app, the driver app and the
// store dashboard. Runs on Cloudflare Workers, data lives in a D1 database.
//
// Who may call what:
//   /v1/catalog, /v1/orders ...   customers (an order is opened with its tracking token)
//   /v1/staff/...                 riders and packers, after login
//   /v1/owner/...                 the store owner (dashboard), after login
//
// One server serves one shop; its settings come from shops/<id>/shop.json
// (see shop.js). Payments run through Stripe (see payments.js). Not in here yet: push
// messages, calls, live updates without polling. See backend/README.md.

import {
  HttpError, checkLogin, coordinate, createSession, hashPassword, integer, json, now,
  randomToken, readBody, readablePassword, sessionFrom, sha256, text,
} from './lib.js';
import {
  PAYMENT, WORKABLE, applyIntent, capturePayment, cleanUpPayments, paymentsOn, refundPayment, releasePayment,
  startPayment, syncPayment, verifyWebhook,
} from './payments.js';
import { dayStart, distanceKm, localModifier, money, publicShop, shopOf } from './shop.js';

const ACTIVE = ['packing', 'ready', 'onway', 'arrived'];
const WORKABLE_SQL = WORKABLE.map((status) => `'${status}'`).join(', ');
const routes = [];

/** Registers a route. `role` is null (open), 'staff' or 'owner'. */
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

const getItems = (db, orderId) =>
  all(db.prepare('SELECT * FROM order_items WHERE order_id = ? ORDER BY rowid').bind(orderId));

/** The order in the form the apps receive. Never contains the tracking token. */
function shapeOrder(order, items, { forCustomer = false } = {}) {
  const shaped = {
    id: order.id,
    code: order.code,
    status: order.status,
    customer: { name: order.customer_name, ...(forCustomer ? {} : { phone: order.customer_phone }) },
    area: order.area,
    address: order.address,
    note: order.note,
    location: order.lat == null ? null : { lat: order.lat, lng: order.lng },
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
  const subtotal = items.reduce((sum, item) => {
    if (item.state === 'removed') return sum;
    // A replacement never costs the customer more than what they ordered.
    const price = item.state === 'replaced' ? Math.min(item.price, item.replacement_price) : item.price;
    return sum + price * item.quantity;
  }, 0);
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

const addMessage = (db, thread, sender, body) =>
  db.prepare('INSERT INTO messages (thread, sender, body, created_at) VALUES (?, ?, ?, ?)').bind(thread, sender, body, now());

const getMessages = async (db, thread) =>
  (await all(db.prepare('SELECT id, sender, body, created_at FROM messages WHERE thread = ? ORDER BY id DESC LIMIT 200').bind(thread)))
    .reverse()
    .map((m) => ({ id: m.id, from: m.sender, text: m.body, at: m.created_at }));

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
  await db.batch([...restockStatements(db, await getItems(db, id)), addMessage(db, `order:${id}`, 'system', message)]);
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

async function geoLimit(db, request) {
  const ip = request.headers.get('cf-connecting-ip') || request.headers.get('x-forwarded-for') || 'local';
  const key = `${ip}|${new Date().toISOString().slice(0, 16)}`;
  const row = await db
    .prepare('INSERT INTO geo_calls (key, n) VALUES (?, 1) ON CONFLICT (key) DO UPDATE SET n = n + 1 RETURNING n')
    .bind(key)
    .first();
  if (row.n > 30) throw new HttpError(429, 'too_many', 'Too many address searches. Please wait a minute.');
}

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
  await geoLimit(db, request);
  const results = await geocode(env, { latlng: `${lat},${lng}` });
  return json({ result: results[0] || null });
});

route('GET', '/v1/geo/search', null, async ({ db, env, request, url }) => {
  const q = text(url.searchParams.get('q') || '', 'q', { max: 120 });
  await geoLimit(db, request);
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

route('POST', '/v1/orders', null, async ({ db, env, body }) => {
  const input = await body();
  const customerName = text(input.customer?.name, 'customer.name', { max: 80 });
  const customerPhone = text(input.customer?.phone, 'customer.phone', { max: 30 });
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

  try {
    // One transaction: if any product runs out in this very moment, nothing is saved.
    await db.batch([
      db
        .prepare(
          `INSERT INTO orders (tracking_token_hash, customer_name, customer_phone, area, address, note, lat, lng, deliver_now,
             slot_start, slot_end, subtotal, delivery_fee, total, payment_status, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        )
        .bind(tokenHash, customerName, customerPhone, area, address, note, lat, lng, bool(!slotStart), slotStart || null, slotEnd || null,
          subtotal, fee, subtotal + fee, env.PAYMENTS === 'stripe' ? 'pending' : 'test', time),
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
  // The token is shown once. The app keeps it to follow the order.
  return json({ order: shapeOrder(order, await getItems(db, order.id), { forCustomer: true }), trackingToken: token, payment }, 201);
});

/** Opens an order for the customer who holds its tracking token. */
async function trackedOrder(db, id, request, url) {
  const token = request.headers.get('x-tracking-token') || url.searchParams.get('token') || '';
  const order = await getOrder(db, id);
  if (!token || (await sha256(token)) !== order.tracking_token_hash) {
    throw new HttpError(404, 'not_found', 'This order does not exist.');
  }
  return order;
}

route('GET', '/v1/orders/:id', null, async ({ db, params, request, url }) => {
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
  return json({ order: shapeOrder(order, await getItems(db, order.id), { forCustomer: true }), rider });
});

/** The app reports that the payment sheet finished. The server asks Stripe what really happened. */
route('POST', '/v1/orders/:id/payment', null, async ({ db, env, params, request, url }) => {
  let order = await trackedOrder(db, params.id, request, url);
  if (paymentsOn(env) && order.payment_status === PAYMENT.pending) order = await syncPayment(env, db, order);
  return json({ order: shapeOrder(order, await getItems(db, order.id), { forCustomer: true }) });
});

/** The customer closed the payment sheet without paying: the order is dropped and its stock freed. */
route('POST', '/v1/orders/:id/abandon', null, async ({ db, env, params, request, url }) => {
  let order = await trackedOrder(db, params.id, request, url);
  if (paymentsOn(env)) order = await syncPayment(env, db, order);
  if (order.payment_status !== PAYMENT.pending && order.payment_status !== PAYMENT.failed) {
    throw new HttpError(409, 'already_paid', 'This order is already paid.');
  }
  order = await cancelOrder(env, db, order.id, 'Not paid', 'The order was not paid and has been dropped.');
  return json({ order: shapeOrder(order, await getItems(db, order.id), { forCustomer: true }) });
});

route('GET', '/v1/orders/:id/messages', null, async ({ db, params, request, url }) => {
  const order = await trackedOrder(db, params.id, request, url);
  return json({ messages: await getMessages(db, `order:${order.id}`) });
});

route('POST', '/v1/orders/:id/messages', null, async ({ db, params, request, url, body }) => {
  const order = await trackedOrder(db, params.id, request, url);
  const message = text((await body()).text, 'text', { max: 1000 });
  await addMessage(db, `order:${order.id}`, 'customer', message).run();
  return json({ messages: await getMessages(db, `order:${order.id}`) }, 201);
});

// -------------------------------------------------------- riders and packers

route('POST', '/v1/staff/login', null, async ({ db, body }) => {
  const input = await body();
  const code = text(input.staffId, 'staffId', { max: 40 }).toUpperCase();
  const password = text(input.password, 'password', { max: 200 });
  const row = await db.prepare('SELECT * FROM staff WHERE staff_code = ? AND active = 1').bind(code).first();
  await checkLogin(db, 'staff', row, password);
  return json({ ...(await createSession(db, 'staff', row.id)), staff: staffProfile(row) });
});

route('POST', '/v1/staff/logout', 'staff', async ({ db, session }) => {
  await db.batch([
    db.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(session.tokenHash),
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
  for (const order of orders) shaped.push(shapeOrder(order, await getItems(db, order.id)));
  return json({ orders: shaped });
});

route('GET', '/v1/staff/orders/:id', 'staff', async ({ db, session, params }) => {
  const order = await getOrder(db, params.id);
  if (order.staff_id !== session.id && !(order.status === 'new' && order.staff_id == null)) {
    throw new HttpError(403, 'not_yours', 'This order belongs to someone else.');
  }
  if (!WORKABLE.includes(order.payment_status)) throw new HttpError(404, 'not_found', 'This order does not exist.');
  return json({ order: shapeOrder(order, await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/confirm', 'staff', async ({ db, session, params }) => {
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
  await addMessage(db, `order:${order.id}`, 'system', 'Your order was confirmed and is being packed.').run();
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/decline', 'staff', async ({ db, session, params, body }) => {
  const order = await getOrder(db, params.id);
  const reason = text((await body()).reason, 'reason', { max: 200 });
  if (order.status !== 'new') throw new HttpError(409, 'wrong_status', 'Only a new order can be passed on.');
  await db.batch([
    db.prepare('INSERT OR REPLACE INTO order_declines (order_id, staff_id, reason, created_at) VALUES (?, ?, ?, ?)').bind(order.id, session.id, reason, now()),
    db.prepare(`UPDATE orders SET staff_id = NULL WHERE id = ? AND staff_id = ? AND status = 'new'`).bind(order.id, session.id),
    addMessage(db, `staff:${session.id}`, 'staff', `I can't take ${order.code}: ${reason}.`),
  ]);
  return json({ ok: true });
});

/** While packing: tick an item, untick it, replace it or take it off the order. */
route('POST', '/v1/staff/orders/:id/items/:productId', 'staff', async ({ db, session, params, body }) => {
  const order = await ownOrder(db, params.id, session.id);
  if (order.status !== 'packing') throw new HttpError(409, 'wrong_status', 'Items can only be changed while packing.');
  const input = await body();
  const item = await db.prepare('SELECT * FROM order_items WHERE order_id = ? AND product_id = ?').bind(order.id, params.productId).first();
  if (!item) throw new HttpError(404, 'not_found', 'This product is not on the order.');
  const done = item.state === 'replaced' || item.state === 'removed';
  const setState = (state) => db.prepare('UPDATE order_items SET state = ? WHERE order_id = ? AND product_id = ?').bind(state, order.id, item.product_id);
  const time = now();

  if (input.action === 'packed' || input.action === 'unpacked') {
    if (done) throw new HttpError(409, 'already_handled', 'This item was already replaced or removed.');
    await setState(input.action === 'packed' ? 'packed' : 'open').run();
  } else if (input.action === 'remove') {
    if (done) throw new HttpError(409, 'already_handled', 'This item was already replaced or removed.');
    await db.batch([
      setState('removed'),
      // The reserved pieces are not on the shelf, so nothing goes back into stock.
      addMessage(db, `order:${order.id}`, 'staff', `${item.name} is out of stock. I removed it and you get the money back.`),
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
        addMessage(db, `order:${order.id}`, 'staff', `${item.name} is out of stock. I packed ${replacement.name} instead. Tell me if that is not okay.`),
      ]);
    } catch (error) {
      if (String(error?.message || error).includes('CHECK')) throw new HttpError(409, 'out_of_stock', 'The replacement is out of stock too.');
      throw error;
    }
  } else {
    throw new HttpError(400, 'bad_action', '"action" must be packed, unpacked, replace or remove.');
  }
  await recalculate(db, order.id);
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/packed', 'staff', async ({ db, env, session, params }) => {
  const order = await ownOrder(db, params.id, session.id);
  const open = await db.prepare(`SELECT COUNT(*) AS n FROM order_items WHERE order_id = ? AND state = 'open'`).bind(order.id).first();
  if (open.n) throw new HttpError(409, 'items_open', 'Tick every item first, or mark it as not available.');
  if (order.status !== 'packing') throw new HttpError(409, 'wrong_status', 'The order is not in the right state for this step.');
  // Now the real amount is known: charge it. Fails without moving the order on.
  if (paymentsOn(env)) await capturePayment(env, db, order);
  await advance(db, order, session.id, ['packing'], 'ready', { packed_at: now() });
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/start', 'staff', async ({ db, session, params }) => {
  const order = await ownOrder(db, params.id, session.id);
  await advance(db, order, session.id, ['ready'], 'onway', { started_at: now() });
  await addMessage(db, `order:${order.id}`, 'system', 'Your order is on the way.').run();
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/arrive', 'staff', async ({ db, session, params }) => {
  const order = await ownOrder(db, params.id, session.id);
  await advance(db, order, session.id, ['onway'], 'arrived', { arrived_at: now() });
  await addMessage(db, `order:${order.id}`, 'system', 'Your rider has arrived.').run();
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/complete', 'staff', async ({ db, session, params, body }) => {
  const order = await ownOrder(db, params.id, session.id);
  const input = await body();
  const handover = text(input.handover, 'handover', { max: 80 });
  const note = text(input.note, 'note', { max: 300, required: false });
  await advance(db, order, session.id, ['arrived'], 'delivered', { handover: note ? `${handover} · ${note}` : handover, finished_at: now() });
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

/** The customer could not be reached: the order goes back to the store and into stock. */
route('POST', '/v1/staff/orders/:id/unreachable', 'staff', async ({ db, session, params }) => {
  const order = await ownOrder(db, params.id, session.id);
  await advance(db, order, session.id, ['onway', 'arrived'], 'returned', {
    problem: 'Customer not reachable', handover: 'Not delivered · returned to store', finished_at: now(),
  });
  await db.batch([
    ...restockStatements(db, await getItems(db, order.id)),
    addMessage(db, `staff:${session.id}`, 'staff', `${order.code}: customer not reachable. I'm bringing the order back.`),
  ]);
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/problem', 'staff', async ({ db, session, params, body }) => {
  const order = await ownOrder(db, params.id, session.id);
  if (!ACTIVE.includes(order.status)) throw new HttpError(409, 'wrong_status', 'A problem can only be reported for an order in progress.');
  const input = await body();
  const reason = text(input.reason, 'reason', { max: 80 });
  const note = text(input.note, 'note', { max: 300, required: false });
  await db.batch([
    db.prepare('UPDATE orders SET problem = ? WHERE id = ?').bind(reason, order.id),
    addMessage(db, `staff:${session.id}`, 'staff', note ? `${order.code}: ${reason}. ${note}` : `${order.code}: ${reason}.`),
  ]);
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/staff/orders/:id/feedback', 'staff', async ({ db, session, params, body }) => {
  const order = await ownOrder(db, params.id, session.id);
  if (order.status !== 'delivered' && order.status !== 'returned') throw new HttpError(409, 'wrong_status', 'Feedback is given after the delivery.');
  const input = await body();
  const tags = Array.isArray(input.tags) ? input.tags.slice(0, 8).map((tag) => text(tag, 'tags', { max: 40 })) : [];
  const note = text(input.note, 'note', { max: 300, required: false });
  const parts = [...tags, ...(note ? [note] : [])];
  if (!parts.length) throw new HttpError(400, 'empty', 'Pick a point or write a note first.');
  await db.prepare('UPDATE orders SET feedback = ? WHERE id = ?').bind(parts.join(' · '), order.id).run();
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

/** Chats of a rider: `store`, or the id of one of their orders. */
async function staffThread(db, session, chat) {
  if (chat === 'store') return `staff:${session.id}`;
  const order = await ownOrder(db, chat, session.id);
  return `order:${order.id}`;
}

route('GET', '/v1/staff/chats/:chat', 'staff', async ({ db, session, params }) =>
  json({ messages: await getMessages(db, await staffThread(db, session, params.chat)) }));

route('POST', '/v1/staff/chats/:chat', 'staff', async ({ db, session, params, body }) => {
  const thread = await staffThread(db, session, params.chat);
  await addMessage(db, thread, 'staff', text((await body()).text, 'text', { max: 1000 })).run();
  return json({ messages: await getMessages(db, thread) }, 201);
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

route('POST', '/v1/owner/login', null, async ({ db, body }) => {
  const input = await body();
  const email = text(input.email, 'email', { max: 120 }).toLowerCase();
  const password = text(input.password, 'password', { max: 200 });
  const row = await db.prepare('SELECT * FROM owners WHERE email = ?').bind(email).first();
  await checkLogin(db, 'owners', row, password);
  return json({ ...(await createSession(db, 'owner', row.id)), owner: { email: row.email, name: row.name } });
});

route('POST', '/v1/owner/logout', 'owner', async ({ db, session }) => {
  await db.prepare('DELETE FROM sessions WHERE token_hash = ?').bind(session.tokenHash).run();
  return json({ ok: true });
});

route('GET', '/v1/owner/store', 'owner', async ({ db }) => {
  const store = await getStore(db);
  return json({ store: { name: store.name, open: Boolean(store.is_open), freeDeliveryFrom: store.free_delivery_from, deliveryFee: store.delivery_fee } });
});

route('PATCH', '/v1/owner/store', 'owner', async ({ db, body }) => {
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
  return json({ store: { name: store.name, open: Boolean(store.is_open), freeDeliveryFrom: store.free_delivery_from, deliveryFee: store.delivery_fee } });
});

route('GET', '/v1/owner/orders', 'owner', async ({ db, url }) => {
  const status = url.searchParams.get('status');
  const since = url.searchParams.get('since') || new Date(Date.now() - 7 * 86_400_000).toISOString();
  const groups = { open: ['new', ...ACTIVE], done: ['delivered', 'returned', 'cancelled'] };
  const statuses = status ? groups[status] || [status] : null;
  const orders = await all(
    statuses
      ? db.prepare(`SELECT * FROM orders WHERE created_at >= ? AND status IN (${statuses.map(() => '?').join(', ')}) ORDER BY created_at DESC LIMIT 300`).bind(since, ...statuses)
      : db.prepare('SELECT * FROM orders WHERE created_at >= ? ORDER BY created_at DESC LIMIT 300').bind(since),
  );
  return json({ orders: orders.map((order) => shapeOrder(order, null)) });
});

route('GET', '/v1/owner/orders/:id', 'owner', async ({ db, params }) => {
  const order = await getOrder(db, params.id);
  const refunds = await all(db.prepare('SELECT amount, reason, status, created_at FROM refunds WHERE order_id = ? ORDER BY id').bind(order.id));
  return json({
    order: shapeOrder(order, await getItems(db, order.id)),
    messages: await getMessages(db, `order:${order.id}`),
    refunds: refunds.map((r) => ({ amount: r.amount, reason: r.reason, status: r.status, at: r.created_at })),
  });
});

/** Asks Stripe for the current state of the payment, e.g. after a change in the Stripe dashboard. */
route('POST', '/v1/owner/orders/:id/payment/sync', 'owner', async ({ db, env, params }) => {
  let order = await getOrder(db, params.id);
  if (paymentsOn(env)) order = await syncPayment(env, db, order);
  return json({ order: shapeOrder(order, await getItems(db, order.id)) });
});

/** Refund after the charge: all that is left, or a part. Amount in fils. */
route('POST', '/v1/owner/orders/:id/refund', 'owner', async ({ db, env, params, body }) => {
  const input = await body();
  const order = await getOrder(db, params.id);
  const reason = text(input.reason, 'reason', { max: 200 });
  const left = order.amount_captured - order.amount_refunded;
  const amount = input.amount == null ? left : integer(input.amount, 'amount', { min: 1, max: 10_000_000 });
  if (amount <= 0) throw new HttpError(409, 'nothing_left', 'There is nothing left to refund.');
  await refundPayment(env, db, order, amount, reason);
  await addMessage(db, `order:${order.id}`, 'system', `The store refunded ${money(shopOf(env), amount)}. It reaches your card in 5 to 10 working days.`).run();
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/owner/orders/:id/assign', 'owner', async ({ db, params, body }) => {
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
  }
  return json({ order: shapeOrder(await getOrder(db, order.id), await getItems(db, order.id)) });
});

route('POST', '/v1/owner/orders/:id/cancel', 'owner', async ({ db, env, params, body }) => {
  const reason = text((await body()).reason, 'reason', { max: 200, required: false }) || 'Cancelled by the store';
  const order = await cancelOrder(env, db, (await getOrder(db, params.id)).id, reason);
  return json({ order: shapeOrder(order, await getItems(db, order.id)) });
});

const shapeProduct = (p) => ({
  id: p.id, categoryId: p.category_id, name: p.name, unit: p.unit, price: p.price, oldPrice: p.old_price,
  stock: p.stock, reorderLevel: p.reorder_level, visible: Boolean(p.visible), imageUrl: p.image_url,
  level: p.stock === 0 ? 'out' : p.stock <= p.reorder_level ? 'low' : 'ok',
});

route('GET', '/v1/owner/categories', 'owner', async ({ db }) =>
  json({ categories: (await all(db.prepare('SELECT id, name, short_name, tint, sort FROM categories ORDER BY sort'))).map((c) => ({ id: c.id, name: c.name, shortName: c.short_name, tint: c.tint })) }));

route('POST', '/v1/owner/categories', 'owner', async ({ db, body }) => {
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
  if ('imageUrl' in input) add('image_url', input.imageUrl == null ? null : text(input.imageUrl, 'imageUrl', { max: 500 }));
  return { sets, values };
}

route('POST', '/v1/owner/products', 'owner', async ({ db, body }) => {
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
  return json({ product: shapeProduct(await db.prepare('SELECT * FROM products WHERE id = ?').bind(id).first()) }, 201);
});

route('PATCH', '/v1/owner/products/:id', 'owner', async ({ db, params, body }) => {
  const { sets, values } = productChanges(await body());
  if (!sets.length) throw new HttpError(400, 'nothing_to_change', 'Nothing to change.');
  const result = await db.prepare(`UPDATE products SET ${sets.join(', ')}, updated_at = ? WHERE id = ?`).bind(...values, now(), params.id).run();
  if (!result.meta.changes) throw new HttpError(404, 'not_found', 'This product does not exist.');
  return json({ product: shapeProduct(await db.prepare('SELECT * FROM products WHERE id = ?').bind(params.id).first()) });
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
route('POST', '/v1/owner/staff', 'owner', async ({ db, body }) => {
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
  return json({ staff: staffProfile(await db.prepare('SELECT * FROM staff WHERE id = ?').bind(id).first()), oneTimePassword: password }, 201);
});

route('PATCH', '/v1/owner/staff/:id', 'owner', async ({ db, params, body }) => {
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
    ]);
  }
  return json({ staff: staffProfile(await db.prepare('SELECT * FROM staff WHERE id = ?').bind(id).first()) });
});

route('POST', '/v1/owner/staff/:id/reset-password', 'owner', async ({ db, params }) => {
  const id = Number(params.id);
  const password = readablePassword();
  const result = await db.prepare('UPDATE staff SET password_hash = ?, failed_logins = 0, locked_until = NULL WHERE id = ?').bind(await hashPassword(password), id).run();
  if (!result.meta.changes) throw new HttpError(404, 'not_found', 'This team member does not exist.');
  await db.prepare(`DELETE FROM sessions WHERE role = 'staff' AND subject_id = ?`).bind(id).run();
  return json({ oneTimePassword: password });
});

route('GET', '/v1/owner/staff/:id/messages', 'owner', async ({ db, params }) =>
  json({ messages: await getMessages(db, `staff:${Number(params.id)}`) }));

route('POST', '/v1/owner/staff/:id/messages', 'owner', async ({ db, params, body }) => {
  const thread = `staff:${Number(params.id)}`;
  await addMessage(db, thread, 'store', text((await body()).text, 'text', { max: 1000 })).run();
  return json({ messages: await getMessages(db, thread) }, 201);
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
route('POST', '/v1/stripe/webhook', null, async ({ db, env, request }) => {
  const event = await verifyWebhook(env, request);
  const object = event.data?.object || {};
  const intentId = object.object === 'payment_intent' ? object.id : object.payment_intent;
  if (intentId) {
    const order = await db.prepare('SELECT * FROM orders WHERE payment_intent_id = ?').bind(intentId).first();
    if (order) {
      if (object.object === 'payment_intent') await applyIntent(db, order, object);
      else await syncPayment(env, db, order);
    }
  }
  return json({ received: true });
});

// ------------------------------------------------------------------ plumbing

function corsHeaders(request, env) {
  const allowed = String(env.ALLOWED_ORIGINS || '*').split(',').map((entry) => entry.trim());
  const origin = request.headers.get('origin');
  const allow = allowed.includes('*') ? '*' : allowed.includes(origin) ? origin : null;
  if (!allow) return {};
  return {
    'access-control-allow-origin': allow,
    'access-control-allow-methods': 'GET, POST, PATCH, OPTIONS',
    'access-control-allow-headers': 'authorization, content-type, x-tracking-token',
    'access-control-max-age': '86400',
    vary: 'origin',
  };
}

async function handle(request, env) {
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
    const context = { request, env, db, url, params, body: () => readBody(request), session: null, staff: null };
    if (entry.role) {
      const session = await sessionFrom(request, db);
      if (!session || session.role !== entry.role) throw new HttpError(401, 'login_required', 'Please log in again.');
      context.session = session;
      if (entry.role === 'staff') {
        context.staff = await db.prepare('SELECT * FROM staff WHERE id = ? AND active = 1').bind(session.id).first();
        if (!context.staff) throw new HttpError(401, 'login_required', 'This account was deactivated.');
      }
    }
    return entry.handler(context);
  }
  if (known) throw new HttpError(405, 'wrong_method', 'This address does not support that method.');
  throw new HttpError(404, 'not_found', 'There is nothing at this address.');
}

export default {
  async fetch(request, env) {
    let response;
    try {
      response = await handle(request, env);
    } catch (error) {
      if (error instanceof HttpError) {
        response = json({ error: { code: error.code, message: error.message } }, error.status);
      } else {
        console.error(error);
        response = json({ error: { code: 'server_error', message: 'Something went wrong on the server.' } }, 500);
      }
    }
    const headers = new Headers(response.headers);
    for (const [name, value] of Object.entries(corsHeaders(request, env))) headers.set(name, value);
    return new Response(response.body, { status: response.status, headers });
  },

  /** Every 10 minutes (see wrangler.jsonc): picks up missed payments and drops unpaid orders. */
  async scheduled(controller, env, ctx) {
    const hourAgo = new Date(Date.now() - 3_600_000).toISOString().slice(0, 16);
    ctx.waitUntil(env.DB.prepare('DELETE FROM geo_calls WHERE substr(key, instr(key, \'|\') + 1) < ?').bind(hourAgo).run());
    ctx.waitUntil(
      cleanUpPayments(env, env.DB, (id, reason) => cancelOrder(env, env.DB, id, reason, 'The order was not paid and has been dropped.')).then(
        (result) => console.log('Payment clean-up', JSON.stringify(result)),
      ),
    );
  },
};
