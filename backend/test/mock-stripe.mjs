// A small stand-in for the Stripe API, so the payment flow can be tested
// without network access or a Stripe account. Implements only what the
// server uses, with Stripe's rules for manual capture and refunds.
//
// Extra test controls (not part of Stripe):
//   POST /test/pay/:id          the customer completes the payment sheet
//   POST /test/fail-next-capture the next capture is declined
//   GET  /test/intents/:id      raw state of a PaymentIntent
import { createSign, generateKeyPairSync } from 'node:crypto';
import http from 'node:http';

// Stand-in for Apple's and Google's login keys: one RSA key the "providers"
// sign ID tokens with, and a second one an attacker would use.
const provider = generateKeyPairSync('rsa', { modulusLength: 2048 });
const attacker = generateKeyPairSync('rsa', { modulusLength: 2048 });
const jwk = { ...provider.publicKey.export({ format: 'jwk' }), kid: 'test-key', alg: 'RS256', use: 'sig' };
const b64url = (value) => Buffer.from(value).toString('base64url');
function signToken(claims, wrongKey) {
  const head = b64url(JSON.stringify({ alg: 'RS256', kid: 'test-key', typ: 'JWT' }));
  const body = b64url(JSON.stringify(claims));
  const signature = createSign('RSA-SHA256').update(`${head}.${body}`).sign((wrongKey ? attacker : provider).privateKey);
  return `${head}.${body}.${signature.toString('base64url')}`;
}

const PORT = Number(process.env.MOCK_STRIPE_PORT || 12111);
const intents = new Map();
const revoked = [];
const pushes = [];
const charges = new Map();
const idempotent = new Map();
let counter = 0;
let failNextCapture = false;

const send = (res, status, data) => {
  res.writeHead(status, { 'content-type': 'application/json' });
  res.end(JSON.stringify(data));
};
const fail = (res, status, message, code = 'invalid_request') =>
  send(res, status, { error: { type: 'invalid_request_error', code, message } });

function withCharge(intent, expand) {
  if (!expand || !intent.latest_charge) return intent;
  return { ...intent, latest_charge: charges.get(intent.latest_charge) };
}

const server = http.createServer(async (req, res) => {
  let raw = '';
  for await (const chunk of req) raw += chunk;
  const url = new URL(req.url, 'http://localhost');
  const form = new URLSearchParams(req.method === 'GET' ? url.search : raw);
  const path = url.pathname;

  // Login stand-ins: public keys, and a test-only signer.
  if (path === '/jwks/google' || path === '/jwks/apple') return send(res, 200, { keys: [jwk] });
  if (path === '/test/sign') {
    const input = JSON.parse(raw || '{}');
    return send(res, 200, { token: signToken(input.claims, input.wrongKey) });
  }

  // Apple token stand-ins: code -> refresh token, and revocation.
  if (path === '/auth/token') return send(res, form.get('client_secret')?.split('.').length === 3 ? 200 : 400, { refresh_token: `rt-${form.get('code')}` });
  if (path === '/auth/revoke') {
    revoked.push(form.get('token'));
    return send(res, 200, {});
  }
  if (path === '/test/revoked') return send(res, 200, { revoked });

  // Firebase push stand-ins: Google login for the service account, and sending.
  if (path === '/fcm/token') {
    const parts = (form.get('assertion') || '').split('.');
    return send(res, parts.length === 3 ? 200 : 400, { access_token: 'fcm-access', expires_in: 3600 });
  }
  const fcm = /^\/v1\/projects\/([^/]+)\/messages:send$/.exec(path);
  if (fcm) {
    if (req.headers.authorization !== 'Bearer fcm-access') return send(res, 401, { error: { status: 'UNAUTHENTICATED' } });
    const message = JSON.parse(raw).message;
    if (message.token === 'gone-phone') return send(res, 404, { error: { status: 'NOT_FOUND', details: [{ errorCode: 'UNREGISTERED' }] } });
    pushes.push({ project: fcm[1], ...message });
    return send(res, 200, { name: `projects/${fcm[1]}/messages/${pushes.length}` });
  }
  if (path === '/test/pushes') return send(res, 200, { pushes });

  // Google Geocoding stand-in (used by /v1/geo/...).
  if (path === '/maps/api/geocode/json') {
    if (url.searchParams.get('key') !== 'maps-test-key') return send(res, 200, { status: 'REQUEST_DENIED', results: [] });
    if (url.searchParams.get('address') === 'nowhere') return send(res, 200, { status: 'ZERO_RESULTS', results: [] });
    const [lat, lng] = (url.searchParams.get('latlng') || '25.0812,55.1385').split(',').map(Number);
    return send(res, 200, {
      status: 'OK',
      results: [{
        formatted_address: 'Marina Gate 1, Dubai Marina, Dubai',
        address_components: [{ long_name: 'Dubai Marina', types: ['neighborhood', 'political'] }],
        geometry: { location: { lat, lng } },
      }],
    });
  }

  if (path.startsWith('/test/')) {
    if (path === '/test/fail-next-capture') {
      failNextCapture = true;
      return send(res, 200, { ok: true });
    }
    const id = path.split('/').pop();
    const intent = intents.get(id);
    if (!intent) return fail(res, 404, 'No such intent');
    if (path.startsWith('/test/intents/')) return send(res, 200, intent);
    if (path.startsWith('/test/pay/')) {
      const wallet = form.get('wallet');
      const charge = {
        id: `ch_${++counter}`,
        object: 'charge',
        amount: intent.amount,
        amount_captured: 0,
        amount_refunded: 0,
        payment_method_details: { type: 'card', card: { brand: 'visa', last4: '4242', wallet: wallet ? { type: wallet } : null } },
      };
      charges.set(charge.id, charge);
      Object.assign(intent, { status: 'requires_capture', amount_capturable: intent.amount, latest_charge: charge.id });
      return send(res, 200, intent);
    }
  }

  if (!String(req.headers.authorization || '').startsWith('Bearer sk_test_')) {
    return fail(res, 401, 'Invalid API key', 'api_key_invalid');
  }
  const key = req.headers['idempotency-key'];
  if (key && idempotent.has(key)) return send(res, 200, idempotent.get(key));
  const remember = (data) => {
    if (key) idempotent.set(key, data);
    send(res, 200, data);
  };
  const expand = form.getAll('expand[]').includes('latest_charge');

  if (req.method === 'POST' && path === '/v1/payment_intents') {
    if (form.get('capture_method') !== 'manual') return fail(res, 400, 'Expected manual capture');
    const amount = Number(form.get('amount'));
    if (!Number.isInteger(amount) || amount < 200) return fail(res, 400, 'Amount must be at least 2.00 aed');
    const id = `pi_${++counter}`;
    const intent = {
      id,
      object: 'payment_intent',
      amount,
      currency: form.get('currency'),
      capture_method: 'manual',
      status: 'requires_payment_method',
      client_secret: `${id}_secret_test`,
      amount_capturable: 0,
      amount_received: 0,
      latest_charge: null,
      metadata: { order_id: form.get('metadata[order_id]'), order_code: form.get('metadata[order_code]') },
    };
    intents.set(id, intent);
    return remember(intent);
  }

  const match = path.match(/^\/v1\/payment_intents\/(pi_\d+)(?:\/(capture|cancel))?$/);
  if (match) {
    const intent = intents.get(match[1]);
    if (!intent) return fail(res, 404, 'No such payment_intent', 'resource_missing');
    if (req.method === 'GET') return send(res, 200, withCharge(intent, expand));
    if (match[2] === 'capture') {
      if (intent.status !== 'requires_capture') return fail(res, 400, 'This PaymentIntent could not be captured.', 'payment_intent_unexpected_state');
      if (failNextCapture) {
        failNextCapture = false;
        return fail(res, 402, 'Your card was declined.', 'card_declined');
      }
      const amount = form.has('amount_to_capture') ? Number(form.get('amount_to_capture')) : intent.amount_capturable;
      if (amount > intent.amount_capturable) return fail(res, 400, 'amount_to_capture is too high');
      Object.assign(intent, { status: 'succeeded', amount_received: amount, amount_capturable: 0 });
      charges.get(intent.latest_charge).amount_captured = amount;
      return remember(withCharge(intent, expand));
    }
    if (match[2] === 'cancel') {
      if (!['requires_payment_method', 'requires_capture', 'requires_confirmation', 'requires_action'].includes(intent.status)) {
        return fail(res, 400, 'You cannot cancel this PaymentIntent.', 'payment_intent_unexpected_state');
      }
      Object.assign(intent, { status: 'canceled', amount_capturable: 0 });
      return remember(intent);
    }
  }

  if (req.method === 'POST' && path === '/v1/refunds') {
    const intent = intents.get(form.get('payment_intent'));
    if (!intent || intent.status !== 'succeeded') return fail(res, 400, 'This payment cannot be refunded.');
    const charge = charges.get(intent.latest_charge);
    const amount = form.has('amount') ? Number(form.get('amount')) : intent.amount_received - charge.amount_refunded;
    if (amount <= 0 || charge.amount_refunded + amount > intent.amount_received) return fail(res, 400, 'Refund is larger than the charge.');
    charge.amount_refunded += amount;
    return remember({ id: `re_${++counter}`, object: 'refund', amount, status: 'succeeded', payment_intent: intent.id });
  }

  return fail(res, 404, `Unrecognized request URL (${req.method}: ${path})`);
});

server.listen(PORT, '127.0.0.1', () => console.log(`mock stripe on ${PORT}`));
