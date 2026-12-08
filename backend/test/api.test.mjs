// Walks through one whole order against a running server:
// owner sets up, rider logs in, customer orders, rider packs and delivers.
// Run with `npm test` (starts a local server with an empty test database).

const API = process.env.API_URL || 'http://127.0.0.1:8799';
const SETUP_KEY = process.env.SETUP_KEY || 'local-setup-key';
let passed = 0;

async function call(method, path, { token, tracking, body } = {}) {
  const headers = { 'content-type': 'application/json' };
  if (token) headers.authorization = `Bearer ${token}`;
  if (tracking) headers['x-tracking-token'] = tracking;
  const response = await fetch(API + path, { method, headers, body: body ? JSON.stringify(body) : undefined });
  return { status: response.status, data: await response.json().catch(() => null) };
}

function check(name, condition, detail) {
  if (!condition) {
    console.error(`FAILED: ${name}`, detail === undefined ? '' : JSON.stringify(detail));
    process.exit(1);
  }
  passed += 1;
  console.log(`ok  ${name}`);
}

const stockOf = async (token, id) => (await call('GET', '/v1/owner/products', { token })).data.products.find((p) => p.id === id).stock;

// ---- catalogue ----
let r = await call('GET', '/v1/catalog');
check('catalogue lists 6 categories and 30 products', r.status === 200 && r.data.categories.length === 6 && r.data.products.length === 30, r);

// ---- shop settings and address search (white label) ----
r = await call('GET', '/v1/config');
check('the shop settings are public, without secrets', r.status === 200 && r.data.shop.id === 'demo' && r.data.shop.currency.code === 'AED'
  && r.data.shop.store.location.lat === 25.0805 && r.data.shop.maps.search === true && !JSON.stringify(r.data).includes('maps-test-key'), r);
r = await call('GET', '/v1/geo/reverse?lat=25.0812&lng=55.1385');
check('a map position becomes an address', r.status === 200 && r.data.result.label.startsWith('Marina Gate') && r.data.result.area === 'Dubai Marina', r);
r = await call('GET', '/v1/geo/search?q=Marina%20Gate');
check('an address search finds places', r.status === 200 && r.data.results.length === 1 && r.data.results[0].location.lat === 25.0812, r);
r = await call('GET', '/v1/geo/search?q=nowhere');
check('a search without result is an empty list', r.status === 200 && r.data.results.length === 0, r);
r = await call('GET', '/v1/geo/reverse?lat=500&lng=1');
check('a wrong position is refused', r.status === 400, r);

// ---- first owner account ----
r = await call('POST', '/v1/setup', { body: { setupKey: 'wrong', email: 'owner@example.com', password: 'a-long-password' } });
check('setup refuses a wrong key', r.status === 403, r);
r = await call('POST', '/v1/setup', { body: { setupKey: SETUP_KEY, email: 'Owner@Example.com', password: 'short' } });
check('setup refuses a short password', r.status === 400, r);
r = await call('POST', '/v1/setup', { body: { setupKey: SETUP_KEY, email: 'Owner@Example.com', password: 'a-long-password', storeName: 'Test Store' } });
check('setup creates the owner', r.status === 201, r);
r = await call('POST', '/v1/setup', { body: { setupKey: SETUP_KEY, email: 'second@example.com', password: 'a-long-password' } });
check('setup works only once', r.status === 409, r);

r = await call('POST', '/v1/owner/login', { body: { email: 'owner@example.com', password: 'not-the-password' } });
check('owner login refuses a wrong password', r.status === 401, r);
r = await call('POST', '/v1/owner/login', { body: { email: 'owner@example.com', password: 'a-long-password' } });
check('owner logs in', r.status === 200 && r.data.token, r);
const owner = r.data.token;
r = await call('GET', '/v1/owner/products');
check('dashboard data needs a login', r.status === 401, r);

// ---- team accounts ----
r = await call('POST', '/v1/owner/staff', { token: owner, body: { name: 'Rashid Khan', phone: '+971500000001' } });
check('owner creates a rider with staff ID and one-time password', r.status === 201 && /^RK-\d+$/.test(r.data.staff.staffId) && r.data.oneTimePassword, r);
const rashid = r.data;
r = await call('POST', '/v1/owner/staff', { token: owner, body: { name: 'Bilal Aziz', role: 'both' } });
const bilal = r.data;

r = await call('POST', '/v1/staff/login', { body: { staffId: rashid.staff.staffId.toLowerCase(), password: rashid.oneTimePassword } });
check('rider logs in with the staff ID', r.status === 200 && r.data.token, r);
const rider = r.data.token;
const other = (await call('POST', '/v1/staff/login', { body: { staffId: bilal.staff.staffId, password: bilal.oneTimePassword } })).data.token;
r = await call('GET', '/v1/owner/products', { token: rider });
check('a rider cannot open the dashboard data', r.status === 401, r);
r = await call('PATCH', '/v1/staff/me', { token: rider, body: { online: true } });
check('rider goes online', r.status === 200 && r.data.staff.online === true, r);

// ---- customer orders ----
const milkBefore = await stockOf(owner, 'milk');
const cart = [{ productId: 'milk', quantity: 2 }, { productId: 'eggs', quantity: 1 }, { productId: 'loaf', quantity: 1 }, { productId: 'juice', quantity: 1 }];
const customer = { name: 'Omar H.', phone: '+971500000002' };
const address = { line: 'Sadaf 6, Apt 803', area: 'JBR', lat: 25.0772, lng: 55.1336 };
r = await call('POST', '/v1/orders', { body: { customer, address, note: 'Leave it at the reception.', items: cart } });
check('customer places an order, prices come from the server', r.status === 201 && r.data.order.total === 4525 && r.data.order.deliveryFee === 0 && r.data.trackingToken, r);
const order = r.data.order;
const tracking = r.data.trackingToken;
check('the order has a code and no phone number in the customer view', /^BQ-\d+$/.test(order.code) && order.customer.phone === undefined, order);
check('stock went down by the ordered quantity', (await stockOf(owner, 'milk')) === milkBefore - 2);

r = await call('POST', '/v1/orders', { body: { customer, address: { line: 'Far away', lat: 24.4539, lng: 54.3773 }, items: [{ productId: 'water', quantity: 1 }] } });
check('an address outside the delivery area is refused', r.status === 400 && r.data.error.code === 'outside_area', r);
r = await call('POST', '/v1/orders', { body: { customer, address, items: [{ productId: 'water', quantity: 50 }] } });
check('an order beyond the stock is refused as a whole', r.status === 409 && r.data.error.code === 'out_of_stock', r);
r = await call('POST', '/v1/orders', { body: { customer, address, items: [{ productId: 'water', quantity: 1 }] } });
check('a small order pays the delivery fee', r.status === 201 && r.data.order.subtotal === 150 && r.data.order.deliveryFee === 500, r);
const small = r.data.order;

r = await call('GET', `/v1/orders/${order.id}`);
check('an order cannot be opened without its tracking token', r.status === 404, r);
r = await call('GET', `/v1/orders/${order.id}`, { tracking });
check('customer follows the order', r.status === 200 && r.data.order.status === 'new' && r.data.rider === null, r);

// ---- rider works the order ----
r = await call('GET', '/v1/staff/orders', { token: rider });
check('rider sees the new orders', r.status === 200 && r.data.orders.filter((o) => o.status === 'new').length === 2, r);
r = await call('POST', `/v1/staff/orders/${order.id}/confirm`, { token: rider });
check('rider confirms', r.status === 200 && r.data.order.status === 'packing', r);
r = await call('POST', `/v1/staff/orders/${order.id}/confirm`, { token: other });
check('a second rider cannot take the same order', r.status === 409, r);
r = await call('POST', `/v1/staff/orders/${order.id}/packed`, { token: rider });
check('packing cannot be finished with open items', r.status === 409, r);

await call('POST', `/v1/staff/orders/${order.id}/items/milk`, { token: rider, body: { action: 'packed' } });
await call('POST', `/v1/staff/orders/${order.id}/items/eggs`, { token: rider, body: { action: 'packed' } });
r = await call('POST', `/v1/staff/orders/${order.id}/items/juice`, { token: rider, body: { action: 'replace', replacementId: 'applejuice' } });
check('a missing item is replaced, the cheaper price counts', r.status === 200 && r.data.order.total === 4375, r);
r = await call('POST', `/v1/staff/orders/${order.id}/items/loaf`, { token: rider, body: { action: 'remove' } });
check('a missing item is removed and the sum drops', r.status === 200 && r.data.order.total === 3425, r);
r = await call('POST', `/v1/staff/orders/${order.id}/packed`, { token: rider });
check('order is packed', r.status === 200 && r.data.order.status === 'ready', r);
r = await call('POST', `/v1/staff/orders/${order.id}/arrive`, { token: rider });
check('steps cannot be skipped', r.status === 409, r);
r = await call('POST', `/v1/staff/orders/${order.id}/start`, { token: rider });
check('delivery starts', r.status === 200 && r.data.order.status === 'onway', r);

r = await call('POST', '/v1/staff/location', { token: rider, body: { lat: 25.08, lng: 55.14 } });
check('rider sends the location', r.status === 200 && r.data.stored === true, r);
r = await call('GET', `/v1/orders/${order.id}`, { tracking });
check('customer sees the rider on the way', r.data.rider?.location?.lat === 25.08 && r.data.rider.name === 'Rashid', r);
await call('PATCH', '/v1/staff/me', { token: rider, body: { shareLocation: false } });
r = await call('GET', `/v1/orders/${order.id}`, { tracking });
check('no location when the rider stops sharing', r.data.rider.location === null, r);

// ---- chat ----
r = await call('POST', `/v1/orders/${order.id}/messages`, { tracking, body: { text: 'Please ring the bell at the side entrance.' } });
check('customer writes to the rider', r.status === 201, r);
r = await call('POST', `/v1/staff/chats/${order.id}`, { token: rider, body: { text: 'Sure, I will use the side entrance.' } });
check('rider answers', r.status === 201 && r.data.messages.at(-1).from === 'staff' && r.data.messages.some((m) => m.from === 'customer'), r);
r = await call('GET', `/v1/staff/chats/${order.id}`, { token: other });
check('another rider cannot read the chat', r.status === 403, r);

// ---- handover ----
r = await call('POST', `/v1/staff/orders/${order.id}/arrive`, { token: rider });
check('rider arrives', r.status === 200 && r.data.order.status === 'arrived', r);
r = await call('POST', `/v1/staff/orders/${order.id}/complete`, { token: rider, body: { handover: 'Left at the door', note: 'with the concierge' } });
check('delivery is completed', r.status === 200 && r.data.order.status === 'delivered' && r.data.order.handover === 'Left at the door · with the concierge', r);
r = await call('POST', `/v1/staff/orders/${order.id}/feedback`, { token: rider, body: { tags: ['Address hard to find'] } });
check('rider gives feedback', r.status === 200 && r.data.order.feedback === 'Address hard to find', r);

// ---- owner: figures, cancel, accounts ----
r = await call('GET', '/v1/owner/kpis?range=today', { token: owner });
check('figures add up', r.status === 200 && r.data.orders === 2 && r.data.delivered === 1 && r.data.revenue === 3425 && r.data.openNow.new === 1, r);
const waterBefore = await stockOf(owner, 'water');
r = await call('POST', `/v1/owner/orders/${small.id}/cancel`, { token: owner, body: { reason: 'Test' } });
check('owner cancels an order', r.status === 200 && r.data.order.status === 'cancelled', r);
check('cancelled goods are back in stock', (await stockOf(owner, 'water')) === waterBefore + 1);
r = await call('POST', '/v1/owner/categories', { token: owner, body: { name: 'Turkish Delights' } });
check('owner adds a category', r.status === 201 && r.data.category.id === 'turkish-delights', r);
r = await call('POST', '/v1/owner/products', { token: owner, body: { id: 'lokum', categoryId: 'turkish-delights', name: 'Lokum', unit: '250 g', price: 1500, stock: 20 } });
check('owner adds a product to the new category', r.status === 201 && r.data.product.level === 'ok', r);
r = await call('GET', '/v1/catalog');
check('customers see the new product', r.data.products.some((p) => p.id === 'lokum') && r.data.categories.length === 7, r.data.categories);
r = await call('PATCH', '/v1/owner/products/water', { token: owner, body: { stock: 3, reorderLevel: 10 } });
check('owner changes the stock', r.status === 200 && r.data.product.stock === 3 && r.data.product.level === 'low', r);
r = await call('PATCH', '/v1/owner/store', { token: owner, body: { open: false } });
r = await call('POST', '/v1/orders', { body: { customer, address, items: [{ productId: 'water', quantity: 1 }] } });
check('no orders while the store is closed', r.status === 409 && r.data.error.code === 'store_closed', r);

r = await call('PATCH', `/v1/owner/staff/${bilal.staff.id}`, { token: owner, body: { active: false } });
r = await call('GET', '/v1/staff/me', { token: other });
check('a deactivated account is logged out at once', r.status === 401, r);
r = await call('POST', `/v1/owner/staff/${rashid.staff.id}/reset-password`, { token: owner });
check('owner resets a password', r.status === 200 && r.data.oneTimePassword !== rashid.oneTimePassword, r);
r = await call('GET', '/v1/staff/me', { token: rider });
check('the old login ends after a password reset', r.status === 401, r);

for (let i = 0; i < 5; i += 1) await call('POST', '/v1/staff/login', { body: { staffId: rashid.staff.staffId, password: 'wrong' } });
r = await call('POST', '/v1/staff/login', { body: { staffId: rashid.staff.staffId, password: 'wrong' } });
check('five wrong passwords lock the account for a while', r.status === 429, r);

console.log(`\nAll ${passed} checks passed.`);
