// The payment flow against a running server that talks to test/mock-stripe.mjs.
// Run with `npm test`.
import { createHmac } from 'node:crypto';

const API = process.env.API_URL || 'http://127.0.0.1:8798';
const STRIPE = process.env.MOCK_STRIPE_URL || 'http://127.0.0.1:12111';
const SETUP_KEY = 'local-setup-key';
const WEBHOOK_SECRET = 'whsec_test_local';
let passed = 0;

async function call(method, path, { token, tracking, body, headers = {}, raw } = {}) {
  const h = { 'content-type': 'application/json', ...headers };
  if (token) h.authorization = `Bearer ${token}`;
  if (tracking) h['x-tracking-token'] = tracking;
  const response = await fetch(API + path, { method, headers: h, body: raw ?? (body ? JSON.stringify(body) : undefined) });
  return { status: response.status, data: await response.json().catch(() => null) };
}
const stripe = async (path, form = {}) => {
  const get = path.startsWith('/test/intents');
  return (await fetch(STRIPE + path, { method: get ? 'GET' : 'POST', body: get ? undefined : new URLSearchParams(form) })).json();
};

function check(name, condition, detail) {
  if (!condition) {
    console.error(`FAILED: ${name}`, detail === undefined ? '' : JSON.stringify(detail));
    process.exit(1);
  }
  passed += 1;
  console.log(`ok  ${name}`);
}

const stockOf = async (token, id) => (await call('GET', '/v1/owner/products', { token })).data.products.find((p) => p.id === id).stock;
const customer = { name: 'Lina K.', phone: '+971500000003' };
const address = { line: 'Residences 5, Apt 402', area: 'Bluewaters' };
const shopper = (await call('POST', '/v1/auth/demo', { body: { name: 'Pay Tester' } })).data.token;
const order = (items) => call('POST', '/v1/orders', { token: shopper, body: { customer, address, items } });
const intentIdOf = async (owner, id) => {
  // The intent id is not sent to apps; the mock numbers intents in order, so look it up there by metadata.
  for (let n = 1; n < 200; n += 1) {
    const intent = await stripe(`/test/intents/pi_${n}`);
    if (intent?.metadata?.order_id === String(id)) return intent.id;
  }
  return null;
};

// ---- live keys stay blocked unless switched on on purpose ----
const { stripe: stripeCall } = await import('../src/payments.js');
let blocked = null;
try {
  await stripeCall({ STRIPE_SECRET_KEY: 'sk_live_example' }, 'GET', '/v1/balance');
} catch (error) {
  blocked = error.code;
}
check('a live Stripe key is refused while live payments are off', blocked === 'live_key_blocked', blocked);

// ---- accounts ----
await call('POST', '/v1/setup', { body: { setupKey: SETUP_KEY, email: 'owner@example.com', password: 'a-long-password' } });
const owner = (await call('POST', '/v1/owner/login', { body: { email: 'owner@example.com', password: 'a-long-password' } })).data.token;
const riderAccount = (await call('POST', '/v1/owner/staff', { token: owner, body: { name: 'Rashid Khan' } })).data;
const rider = (await call('POST', '/v1/staff/login', { body: { staffId: riderAccount.staff.staffId, password: riderAccount.oneTimePassword } })).data.token;
check('owner and rider are set up', owner && rider);

// ---- 1. order, pay with Apple Pay, pack with one item less, charge, refund ----
const strawberriesBefore = await stockOf(owner, 'strawberry');
let r = await order([{ productId: 'strawberry', quantity: 2 }, { productId: 'yogurt', quantity: 4 }, { productId: 'donut', quantity: 1 }]);
check('an order returns what the payment sheet needs', r.status === 201 && r.data.payment?.clientSecret?.includes('_secret_') && r.data.payment.publishableKey === 'pk_test_local' && r.data.payment.testMode === true, r.data);
check('the new order waits for payment', r.data.order.payment.status === 'pending', r.data.order.payment);
check('stock is reserved while the customer pays', (await stockOf(owner, 'strawberry')) === strawberriesBefore - 2);
const a = r.data.order;
const aToken = r.data.trackingToken;
const aIntent = await intentIdOf(owner, a.id);
check('the reservation asks Stripe for manual capture of the order total', (await stripe(`/test/intents/${aIntent}`)).amount === a.total, a.total);

r = await call('GET', '/v1/staff/orders', { token: rider });
check('riders do not see an unpaid order', !r.data.orders.some((o) => o.id === a.id), r.data.orders.map((o) => o.id));
r = await call('POST', `/v1/staff/orders/${a.id}/confirm`, { token: rider });
check('an unpaid order cannot be confirmed', r.status === 409, r);

await stripe(`/test/pay/${aIntent}`, { wallet: 'apple_pay' });
r = await call('POST', `/v1/orders/${a.id}/payment`, { tracking: aToken });
check('after the payment sheet the amount is reserved', r.data.order.payment.status === 'authorized' && r.data.order.payment.authorized === a.total, r.data.order.payment);
check('the payment method is shown as text', r.data.order.payment.method === 'Apple Pay · Visa •••• 4242', r.data.order.payment.method);

r = await call('GET', '/v1/staff/orders', { token: rider });
check('the paid order reaches the riders', r.data.orders.some((o) => o.id === a.id));
await call('POST', `/v1/staff/orders/${a.id}/confirm`, { token: rider });
r = await call('POST', `/v1/staff/orders/${a.id}/items/strawberry`, { token: rider, body: { action: 'quantity', quantity: 1.5 } });
check('the rider packs less than ordered (1.5 of 2)', r.status === 200 && r.data.order.items.find((i) => i.productId === 'strawberry').packedQuantity === 1.5, r.data);
await call('POST', `/v1/staff/orders/${a.id}/items/yogurt`, { token: rider, body: { action: 'packed' } });
r = await call('POST', `/v1/staff/orders/${a.id}/items/donut`, { token: rider, body: { action: 'remove' } });
const packedTotal = r.data.order.total;
check('a removed item lowers the total below the reserved amount', packedTotal < a.total, { packedTotal, reserved: a.total });
r = await call('POST', `/v1/staff/orders/${a.id}/packed`, { token: rider });
check('packing charges the real amount', r.status === 200 && r.data.order.payment.status === 'paid' && r.data.order.payment.charged === packedTotal, r.data);
const intentA = await stripe(`/test/intents/${aIntent}`);
check('Stripe charged only the packed amount', intentA.status === 'succeeded' && intentA.amount_received === packedTotal, intentA);
await call('POST', `/v1/staff/orders/${a.id}/start`, { token: rider });
await call('POST', `/v1/staff/orders/${a.id}/arrive`, { token: rider });
r = await call('POST', `/v1/staff/orders/${a.id}/complete`, { token: rider, body: { handover: 'Handed to customer' } });
r = await call('GET', `/v1/orders/${a.id}/invoices`, { tracking: aToken });
check('the delivered order has a receipt over the charged amount (shop without VAT number)', r.data.invoices.length === 1
  && r.data.invoices[0].title === 'Receipt' && r.data.invoices[0].total === packedTotal && r.data.invoices[0].vat === 0, r.data);

r = await call('POST', `/v1/owner/orders/${a.id}/refund`, { token: rider, body: { amount: 100, reason: 'x' } });
check('a rider cannot refund', r.status === 401, r);
r = await call('POST', `/v1/owner/orders/${a.id}/refund`, { token: owner, body: { amount: 100 } });
check('a refund needs a reason', r.status === 400, r);
r = await call('POST', `/v1/owner/orders/${a.id}/refund`, { token: owner, body: { amount: 525, reason: 'Strawberries were bruised' } });
check('owner refunds a part', r.status === 200 && r.data.order.payment.status === 'partially_refunded' && r.data.order.payment.refunded === 525, r.data);
r = await call('POST', `/v1/owner/orders/${a.id}/refund`, { token: owner, body: { amount: packedTotal, reason: 'Too much' } });
check('a refund larger than what is left is refused', r.status === 400 && r.data.error.code === 'too_much', r);
r = await call('POST', `/v1/owner/orders/${a.id}/refund`, { token: owner, body: { reason: 'Customer unhappy' } });
check('owner refunds the rest', r.status === 200 && r.data.order.payment.status === 'refunded' && r.data.order.payment.refunded === packedTotal, r.data);
r = await call('GET', `/v1/owner/orders/${a.id}`, { token: owner });
check('the refunds are listed with their reasons', r.data.refunds.length === 2 && r.data.refunds[0].reason === 'Strawberries were bruised', r.data.refunds);
check('the customer is told about the refund', r.data.messages.some((m) => m.text.includes('refunded AED 5.25')), r.data.messages);
check('each refund after delivery gets a credit note', r.data.invoices.length === 3 && r.data.invoices.filter((i) => i.kind === 'credit').map((i) => i.total).join() === `525,${packedTotal - 525}`
  && /^CN-\d{4}-000002$/.test(r.data.invoices[2].number) && r.data.invoices[1].title === 'Credit Note', r.data.invoices);

// ---- 2. paid order cancelled by the store before packing: reservation released ----
const milkBefore = await stockOf(owner, 'milk');
r = await order([{ productId: 'milk', quantity: 3 }]);
const b = r.data.order;
const bIntent = await intentIdOf(owner, b.id);
await stripe(`/test/pay/${bIntent}`);
await call('POST', `/v1/orders/${b.id}/payment`, { tracking: r.data.trackingToken });
r = await call('POST', `/v1/owner/orders/${b.id}/cancel`, { token: owner, body: { reason: 'Out of milk' } });
check('cancelling releases the reservation', r.status === 200 && r.data.order.status === 'cancelled' && r.data.order.payment.status === 'released', r.data);
check('Stripe cancelled the reservation', (await stripe(`/test/intents/${bIntent}`)).status === 'canceled');
check('the stock is back', (await stockOf(owner, 'milk')) === milkBefore);

// ---- 3. customer closes the payment sheet ----
const eggsBefore = await stockOf(owner, 'eggs');
r = await order([{ productId: 'eggs', quantity: 2 }]);
const c = r.data.order;
r = await call('POST', `/v1/orders/${c.id}/abandon`, { tracking: r.data.trackingToken });
check('an abandoned order is dropped', r.status === 200 && r.data.order.status === 'cancelled' && r.data.order.payment.status === 'failed', r.data);
check('its stock is free again', (await stockOf(owner, 'eggs')) === eggsBefore);

// ---- 4. the card declines the charge at packing ----
r = await order([{ productId: 'apple', quantity: 2 }]);
const d = r.data.order;
await stripe(`/test/pay/${await intentIdOf(owner, d.id)}`);
await call('POST', `/v1/orders/${d.id}/payment`, { tracking: r.data.trackingToken });
await call('POST', `/v1/staff/orders/${d.id}/confirm`, { token: rider });
await call('POST', `/v1/staff/orders/${d.id}/items/apple`, { token: rider, body: { action: 'packed' } });
await stripe('/test/fail-next-capture');
r = await call('POST', `/v1/staff/orders/${d.id}/packed`, { token: rider });
check('a declined charge stops the order', r.status === 409 && r.data.error.code === 'capture_failed', r);
r = await call('GET', `/v1/owner/orders/${d.id}`, { token: owner });
check('the order stays in packing and shows the problem', r.data.order.status === 'packing' && r.data.order.problem === 'Payment could not be charged', r.data.order);
r = await call('POST', `/v1/staff/orders/${d.id}/packed`, { token: rider });
check('trying again charges it', r.status === 200 && r.data.order.payment.status === 'paid', r.data);

// ---- 5. webhook ----
r = await order([{ productId: 'orange', quantity: 1 }, { productId: 'pear', quantity: 3 }]);
const e = r.data.order;
const eIntentId = await intentIdOf(owner, e.id);
const eIntent = await stripe(`/test/pay/${eIntentId}`);
const payload = JSON.stringify({ id: 'evt_1', type: 'payment_intent.amount_capturable_updated', data: { object: eIntent } });
r = await call('POST', '/v1/stripe/webhook', { raw: payload, headers: { 'stripe-signature': `t=${Math.floor(Date.now() / 1000)},v1=${'0'.repeat(64)}` } });
check('a webhook with a wrong signature is refused', r.status === 400, r);
const t = Math.floor(Date.now() / 1000);
const signature = createHmac('sha256', WEBHOOK_SECRET).update(`${t}.${payload}`).digest('hex');
r = await call('POST', '/v1/stripe/webhook', { raw: payload, headers: { 'stripe-signature': `t=${t},v1=${signature}` } });
check('a signed webhook is accepted', r.status === 200, r);
r = await call('GET', `/v1/owner/orders/${e.id}`, { token: owner });
check('the webhook marks the order as paid without the app', r.data.order.payment.status === 'authorized', r.data.order.payment);

// ---- 6. figures ----
r = await call('GET', '/v1/owner/kpis?range=today', { token: owner });
check('unpaid and dropped orders do not count as orders', r.data.orders === 4, r.data);
check('refunds are reported', r.data.refunded === packedTotal, r.data);

// ---- 7. regular clean-up drops orders that were never paid ----
const avocadoBefore = await stockOf(owner, 'avocado');
r = await order([{ productId: 'avocado', quantity: 2 }]);
const f = r.data.order;
check('stock is reserved for the unpaid order', (await stockOf(owner, 'avocado')) === avocadoBefore - 2);
const scheduled = await fetch(`${API}/__scheduled?cron=*/10+*+*+*+*`);
check('the scheduled clean-up runs', scheduled.ok, scheduled.status);
await new Promise((resolve) => setTimeout(resolve, 800));
r = await call('GET', `/v1/owner/orders/${f.id}`, { token: owner });
check('the unpaid order was dropped', r.data.order.status === 'cancelled' && r.data.order.payment.status === 'failed', r.data.order);
check('and its stock is free again', (await stockOf(owner, 'avocado')) === avocadoBefore);
r = await call('GET', `/v1/owner/orders/${e.id}`, { token: owner });
check('paid orders are left alone', r.data.order.status === 'new' && r.data.order.payment.status === 'authorized', r.data.order);

console.log(`\nAll ${passed} payment checks passed.`);
