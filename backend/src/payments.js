// Payments through Stripe.
//
// How money moves:
//   1. The customer orders: the server creates a PaymentIntent with manual
//      capture. The app shows Stripe's payment sheet (card, Apple Pay,
//      Google Pay). The amount is only reserved on the card.
//   2. The rider marks the order as packed: the server charges the real
//      amount, which can be lower after replacements or removed items.
//      Stripe releases the rest of the reservation by itself.
//   3. The order is cancelled before that: the reservation is released.
//   4. After the charge, only the store owner can refund (all or part).
//
// Settings (wrangler vars and secrets):
//   PAYMENTS                "stripe" to switch payments on, anything else = test orders without payment
//   STRIPE_SECRET_KEY       secret key, sk_test_... for the test mode
//   STRIPE_PUBLISHABLE_KEY  public key for the app, pk_test_...
//   STRIPE_WEBHOOK_SECRET   optional, whsec_... of a webhook pointing to /v1/stripe/webhook
//   ALLOW_LIVE_PAYMENTS     must be "yes" before a live key (sk_live_...) is accepted
//   STRIPE_API_BASE         only for tests: address of a fake Stripe

import { shopOf } from './shop.js';
import { HttpError, now } from './lib.js';

export const paymentsOn = (env) => env.PAYMENTS === 'stripe';

/** Statuses an order can have in `orders.payment_status`. */
export const PAYMENT = {
  test: 'test', // payments switched off, test order
  pending: 'pending', // waiting for the customer to pay
  authorized: 'authorized', // amount reserved on the card
  paid: 'paid', // charged
  partiallyRefunded: 'partially_refunded',
  refunded: 'refunded',
  released: 'released', // reservation given back, nothing charged
  failed: 'failed', // payment did not go through or the order was abandoned
};

/** Orders the team may work on. Unpaid orders stay hidden. */
export const WORKABLE = [PAYMENT.test, PAYMENT.authorized, PAYMENT.paid, PAYMENT.partiallyRefunded, PAYMENT.refunded];

function secretKey(env) {
  const key = env.STRIPE_SECRET_KEY || '';
  if (!key) throw new HttpError(503, 'payments_not_configured', 'Payments are not set up on the server yet.');
  if (key.startsWith('sk_live_') || key.startsWith('rk_live_')) {
    if (env.ALLOW_LIVE_PAYMENTS !== 'yes') {
      throw new HttpError(503, 'live_key_blocked', 'A live Stripe key is set, but live payments are not switched on.');
    }
  }
  return key;
}

export const testMode = (env) => !String(env.STRIPE_SECRET_KEY || '').includes('_live_');

/** Stripe expects form encoding with brackets for nested values. */
function encode(params, prefix = '', out = new URLSearchParams()) {
  for (const [key, value] of Object.entries(params)) {
    if (value === undefined || value === null) continue;
    const name = prefix ? `${prefix}[${key}]` : key;
    if (Array.isArray(value)) value.forEach((item, i) => (typeof item === 'object' ? encode(item, `${name}[${i}]`, out) : out.append(`${name}[]`, String(item))));
    else if (typeof value === 'object') encode(value, name, out);
    else out.append(name, String(value));
  }
  return out;
}

export async function stripe(env, method, path, params = {}, idempotencyKey) {
  const base = env.STRIPE_API_BASE || 'https://api.stripe.com';
  const headers = { authorization: `Bearer ${secretKey(env)}`, 'stripe-version': '2025-03-31.basil' };
  let url = `${base}${path}`;
  let body;
  if (method === 'GET') {
    const query = encode(params).toString();
    if (query) url += `?${query}`;
  } else {
    headers['content-type'] = 'application/x-www-form-urlencoded';
    body = encode(params).toString();
    if (idempotencyKey) headers['idempotency-key'] = idempotencyKey;
  }
  let response;
  try {
    response = await fetch(url, { method, headers, body });
  } catch {
    throw new HttpError(502, 'payment_provider_unreachable', 'The payment service could not be reached. Please try again.');
  }
  const data = await response.json().catch(() => ({}));
  if (!response.ok) {
    console.error('Stripe error', response.status, data?.error?.type, data?.error?.code, data?.error?.message);
    const error = new HttpError(502, 'payment_error', data?.error?.message || 'The payment service refused the request.');
    error.stripe = data?.error;
    throw error;
  }
  return data;
}

/** Creates the reservation for a new order. Returns what the app needs to show the payment sheet. */
export async function startPayment(env, db, order) {
  const intent = await stripe(
    env,
    'POST',
    '/v1/payment_intents',
    {
      amount: order.total,
      currency: (shopOf(env).currency?.code || 'AED').toLowerCase(),
      capture_method: 'manual',
      automatic_payment_methods: { enabled: true },
      description: `Order ${order.code}`,
      metadata: { order_id: order.id, order_code: order.code },
    },
    `order-${order.id}-create`,
  );
  await db.prepare('UPDATE orders SET payment_intent_id = ? WHERE id = ?').bind(intent.id, order.id).run();
  return {
    provider: 'stripe',
    clientSecret: intent.client_secret,
    publishableKey: env.STRIPE_PUBLISHABLE_KEY || null,
    testMode: testMode(env),
  };
}

/** "Visa •••• 4242", "Apple Pay · Visa •••• 4242" from a Stripe charge. */
function methodLabel(charge) {
  const card = charge?.payment_method_details?.card;
  if (!card) return charge?.payment_method_details?.type || null;
  const brand = card.brand ? card.brand[0].toUpperCase() + card.brand.slice(1) : 'Card';
  const wallet = { apple_pay: 'Apple Pay', google_pay: 'Google Pay', samsung_pay: 'Samsung Pay', link: 'Link' }[card.wallet?.type];
  const label = `${brand} •••• ${card.last4 || '????'}`;
  return wallet ? `${wallet} · ${label}` : label;
}

/**
 * Writes the state of a PaymentIntent into the order. Used after the app
 * reports a payment, by the webhook and by the regular clean-up.
 */
export async function applyIntent(db, order, intent) {
  if (!order || order.payment_intent_id !== intent.id) return order;
  const charge = typeof intent.latest_charge === 'object' ? intent.latest_charge : null;
  let status = order.payment_status;
  const changes = {};
  if (intent.status === 'requires_capture') {
    if (status === PAYMENT.pending || status === PAYMENT.failed) status = PAYMENT.authorized;
    changes.amount_authorized = intent.amount_capturable ?? intent.amount;
  } else if (intent.status === 'succeeded') {
    if ([PAYMENT.pending, PAYMENT.authorized, PAYMENT.failed].includes(status)) status = PAYMENT.paid;
    changes.amount_captured = intent.amount_received ?? intent.amount;
    if (!order.amount_authorized) changes.amount_authorized = intent.amount;
  } else if (intent.status === 'canceled') {
    if (status === PAYMENT.authorized) status = PAYMENT.released;
    else if (status === PAYMENT.pending) status = PAYMENT.failed;
  }
  if (charge) {
    const label = methodLabel(charge);
    if (label) changes.payment_method = label;
    if (typeof charge.amount_refunded === 'number' && charge.amount_refunded > (order.amount_refunded || 0)) {
      changes.amount_refunded = charge.amount_refunded;
      status = charge.amount_refunded >= (changes.amount_captured || order.amount_captured) ? PAYMENT.refunded : PAYMENT.partiallyRefunded;
    }
  }
  changes.payment_status = status;
  const columns = Object.keys(changes);
  await db
    .prepare(`UPDATE orders SET ${columns.map((c) => `${c} = ?`).join(', ')} WHERE id = ?`)
    .bind(...columns.map((c) => changes[c]), order.id)
    .run();
  return db.prepare('SELECT * FROM orders WHERE id = ?').bind(order.id).first();
}

export async function syncPayment(env, db, order) {
  if (!order.payment_intent_id) return order;
  const intent = await stripe(env, 'GET', `/v1/payment_intents/${order.payment_intent_id}`, { expand: ['latest_charge'] });
  return applyIntent(db, order, intent);
}

/** Charges the packed order. Charges nothing and releases everything when the bag is empty. */
export async function capturePayment(env, db, order) {
  if (!order.payment_intent_id || order.payment_status === PAYMENT.test) return order;
  if (order.payment_status === PAYMENT.paid) return order;
  if (order.payment_status !== PAYMENT.authorized) {
    throw new HttpError(409, 'not_paid', 'This order has no valid payment. Ask the store.');
  }
  if (order.total <= 0) return releasePayment(env, db, order);
  const amount = Math.min(order.total, order.amount_authorized || order.total);
  try {
    const intent = await stripe(
      env,
      'POST',
      `/v1/payment_intents/${order.payment_intent_id}/capture`,
      { amount_to_capture: amount, expand: ['latest_charge'] },
      `order-${order.id}-capture-${amount}`,
    );
    return applyIntent(db, order, intent);
  } catch (error) {
    await db.prepare('UPDATE orders SET problem = ? WHERE id = ?').bind('Payment could not be charged', order.id).run();
    throw new HttpError(409, 'capture_failed', 'The payment could not be charged. The store has been told; do not hand over the order yet.');
  }
}

/** Gives the reserved amount back without charging. */
export async function releasePayment(env, db, order) {
  if (!order.payment_intent_id) return order;
  if (![PAYMENT.pending, PAYMENT.authorized].includes(order.payment_status)) return order;
  const intent = await stripe(env, 'POST', `/v1/payment_intents/${order.payment_intent_id}/cancel`, {}, `order-${order.id}-cancel`).catch(
    async (error) => {
      // Already cancelled or never paid: read the real state instead.
      if (error.stripe) return stripe(env, 'GET', `/v1/payment_intents/${order.payment_intent_id}`, {});
      throw error;
    },
  );
  return applyIntent(db, order, intent);
}

/** Refunds part or all of a charged order. Only the store owner calls this. */
export async function refundPayment(env, db, order, amount, reason) {
  if (!order.payment_intent_id || order.payment_status === PAYMENT.test) {
    throw new HttpError(409, 'no_payment', 'This order was not paid through Stripe.');
  }
  if (![PAYMENT.paid, PAYMENT.partiallyRefunded].includes(order.payment_status)) {
    throw new HttpError(409, 'not_charged', 'Nothing has been charged yet. Cancel the order to release the reserved amount.');
  }
  const left = order.amount_captured - order.amount_refunded;
  if (amount > left) throw new HttpError(400, 'too_much', `At most ${left} fils can still be refunded.`);
  const refund = await stripe(
    env,
    'POST',
    '/v1/refunds',
    { payment_intent: order.payment_intent_id, amount, metadata: { order_id: order.id, reason } },
    `order-${order.id}-refund-${order.amount_refunded}-${amount}`,
  );
  const refunded = order.amount_refunded + amount;
  await db.batch([
    db
      .prepare('INSERT INTO refunds (order_id, stripe_refund_id, amount, reason, status, created_at) VALUES (?, ?, ?, ?, ?, ?)')
      .bind(order.id, refund.id, amount, reason, refund.status || 'pending', now()),
    db
      .prepare('UPDATE orders SET amount_refunded = ?, payment_status = ? WHERE id = ?')
      .bind(refunded, refunded >= order.amount_captured ? PAYMENT.refunded : PAYMENT.partiallyRefunded, order.id),
  ]);
  return refund;
}

// ---- webhook ----

const encoder = new TextEncoder();

async function hmacHex(secret, payload) {
  const key = await crypto.subtle.importKey('raw', encoder.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const signature = await crypto.subtle.sign('HMAC', key, encoder.encode(payload));
  return [...new Uint8Array(signature)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** Checks the Stripe-Signature header (t=...,v1=...) and returns the event. */
export async function verifyWebhook(env, request) {
  if (!env.STRIPE_WEBHOOK_SECRET) throw new HttpError(404, 'not_found', 'There is nothing at this address.');
  const payload = await request.text();
  const header = request.headers.get('stripe-signature') || '';
  const parts = Object.fromEntries(header.split(',').map((part) => part.split('=')).filter((p) => p.length === 2));
  const signatures = header.split(',').filter((p) => p.startsWith('v1=')).map((p) => p.slice(3));
  const timestamp = Number(parts.t);
  if (!timestamp || !signatures.length) throw new HttpError(400, 'bad_signature', 'Missing signature.');
  if (Math.abs(Date.now() / 1000 - timestamp) > 300) throw new HttpError(400, 'bad_signature', 'Signature is too old.');
  const expected = await hmacHex(env.STRIPE_WEBHOOK_SECRET, `${timestamp}.${payload}`);
  if (!signatures.includes(expected)) throw new HttpError(400, 'bad_signature', 'Signature does not match.');
  return JSON.parse(payload);
}

// ---- regular clean-up ----

/**
 * Runs every few minutes (cron). Picks up payments the app did not report,
 * and gives up orders that were never paid, so their stock is free again.
 */
export async function cleanUpPayments(env, db, cancelOrder) {
  if (!paymentsOn(env)) return { checked: 0, abandoned: 0 };
  const minutes = Number(env.PENDING_TIMEOUT_MINUTES ?? 30);
  const cutoff = new Date(Date.now() - minutes * 60_000).toISOString();
  const pending = (await db.prepare(`SELECT * FROM orders WHERE payment_status = 'pending' AND status = 'new' LIMIT 50`).all()).results;
  let abandoned = 0;
  for (const order of pending) {
    let current = order;
    try {
      current = await syncPayment(env, db, order);
    } catch (error) {
      console.error('Payment sync failed for order', order.id, error.message);
      continue;
    }
    if (current.payment_status === PAYMENT.pending && current.created_at <= cutoff) {
      await releasePayment(env, db, current).catch(() => null);
      await cancelOrder(current.id, 'Not paid');
      abandoned += 1;
    }
  }
  return { checked: pending.length, abandoned };
}
