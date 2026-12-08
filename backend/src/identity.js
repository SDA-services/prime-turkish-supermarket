// Customer login with Apple or Google.
//
// The app signs in with Apple or Google on the phone and sends the ID token it
// received. The server checks that token itself: signature with the public
// keys Apple or Google publish, issuer, audience (our app ids), expiry and,
// for Apple, the one-time nonce. Only then the customer is logged in.
import { HttpError } from './lib.js';
import { shopOf } from './shop.js';

const PROVIDERS = {
  google: {
    jwks: (env) => env.GOOGLE_JWKS_URL || 'https://www.googleapis.com/oauth2/v3/certs',
    issuers: ['https://accounts.google.com', 'accounts.google.com'],
    // OAuth client ids of the shop: GOOGLE_CLIENT_IDS (comma separated), or
    // the server and iOS client ids from the shop's settings file.
    audiences: (env) => {
      const login = shopOf(env).login || {};
      return list(env.GOOGLE_CLIENT_IDS || [login.googleServerClientId, login.googleIosClientId].filter(Boolean).join(','));
    },
  },
  apple: {
    jwks: (env) => env.APPLE_JWKS_URL || 'https://appleid.apple.com/auth/keys',
    issuers: ['https://appleid.apple.com'],
    // APPLE_CLIENT_IDS (comma separated), or the iOS bundle id and the
    // Services ID (used on Android) from the shop's settings file.
    audiences: (env) => {
      const shop = shopOf(env);
      if (env.APPLE_CLIENT_IDS) return list(env.APPLE_CLIENT_IDS);
      if (!shop.login?.apple) return [];
      return [shop.apps?.customer?.iosId, shop.login.appleServicesId].filter(Boolean);
    },
  },
};

const list = (value) => String(value || '').split(',').map((s) => s.trim()).filter(Boolean);
const keyCache = new Map();

function decodePart(part) {
  const padded = part.replace(/-/g, '+').replace(/_/g, '/').padEnd(Math.ceil(part.length / 4) * 4, '=');
  const s = atob(padded);
  const bytes = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i += 1) bytes[i] = s.charCodeAt(i);
  return bytes;
}

async function publicKey(url, kid, refresh = false) {
  let entry = keyCache.get(url);
  if (!entry || refresh || Date.now() - entry.at > 3_600_000) {
    const response = await fetch(url);
    if (!response.ok) throw new HttpError(502, 'login_unavailable', 'The login service cannot be reached. Please try again.');
    entry = { at: Date.now(), keys: (await response.json()).keys || [] };
    keyCache.set(url, entry);
  }
  const jwk = entry.keys.find((k) => k.kid === kid);
  if (!jwk) {
    if (!refresh) return publicKey(url, kid, true);
    return null;
  }
  return crypto.subtle.importKey('jwk', jwk, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['verify']);
}

const refuse = (message = 'The login could not be confirmed. Please sign in again.') => new HttpError(401, 'login_failed', message);

/**
 * Checks an ID token and returns { provider, subject, email, emailVerified, name }.
 * `nonce`: for Apple the raw nonce the app generated; the token must carry its SHA-256.
 */
export async function verifyIdToken(env, provider, token, { nonce } = {}) {
  const p = PROVIDERS[provider];
  if (!p) throw new HttpError(400, 'bad_provider', 'Sign in with Apple or Google.');
  const audiences = p.audiences(env);
  if (!audiences.length) throw new HttpError(503, 'login_not_configured', `Sign in with ${provider === 'apple' ? 'Apple' : 'Google'} is not set up for this shop yet.`);
  const parts = String(token || '').split('.');
  if (parts.length !== 3 || token.length > 8000) throw refuse();

  let header;
  let claims;
  try {
    header = JSON.parse(new TextDecoder().decode(decodePart(parts[0])));
    claims = JSON.parse(new TextDecoder().decode(decodePart(parts[1])));
  } catch {
    throw refuse();
  }
  if (header.alg !== 'RS256' || !header.kid) throw refuse();
  const key = await publicKey(p.jwks(env), header.kid);
  if (!key) throw refuse();
  const ok = await crypto.subtle.verify('RSASSA-PKCS1-v1_5', key, decodePart(parts[2]), new TextEncoder().encode(`${parts[0]}.${parts[1]}`));
  if (!ok) throw refuse();

  const nowSec = Math.floor(Date.now() / 1000);
  if (!p.issuers.includes(claims.iss)) throw refuse();
  const aud = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
  if (!aud.some((a) => audiences.includes(a))) throw refuse();
  if (typeof claims.exp !== 'number' || claims.exp < nowSec - 60) throw refuse('The login has expired. Please sign in again.');
  if (typeof claims.iat === 'number' && claims.iat > nowSec + 300) throw refuse();
  if (!claims.sub) throw refuse();
  if (provider === 'apple') {
    if (!nonce) throw refuse();
    const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(nonce)));
    const hex = [...digest].map((b) => b.toString(16).padStart(2, '0')).join('');
    if (claims.nonce !== hex) throw refuse();
  }
  return {
    provider,
    subject: String(claims.sub),
    email: typeof claims.email === 'string' ? claims.email : '',
    emailVerified: claims.email_verified === true || claims.email_verified === 'true',
    name: typeof claims.name === 'string' ? claims.name : '',
    audience: aud.find((a) => audiences.includes(a)),
  };
}

// ---------------------------------------------------------------- Apple tokens
// Apple requires apps with Sign in with Apple to revoke the login when the
// customer deletes the account. For that the server keeps Apple's refresh
// token. Needs the shop's Apple key: APPLE_TEAM_ID, APPLE_KEY_ID and the
// secret APPLE_PRIVATE_KEY (the .p8 file). Without them nothing is stored.

const appleBase = (env) => env.APPLE_AUTH_BASE || 'https://appleid.apple.com';
const b64url = (bytes) => btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

async function appleClientSecret(env, clientId) {
  const pem = String(env.APPLE_PRIVATE_KEY || '').replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'ECDSA', namedCurve: 'P-256' }, false, ['sign']);
  const now = Math.floor(Date.now() / 1000);
  const head = b64url(new TextEncoder().encode(JSON.stringify({ alg: 'ES256', kid: env.APPLE_KEY_ID })));
  const body = b64url(new TextEncoder().encode(JSON.stringify({ iss: env.APPLE_TEAM_ID, iat: now, exp: now + 300, aud: 'https://appleid.apple.com', sub: clientId })));
  const sig = new Uint8Array(await crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, key, new TextEncoder().encode(`${head}.${body}`)));
  return `${head}.${body}.${b64url(sig)}`;
}

export const appleKeysReady = (env) => Boolean(env.APPLE_TEAM_ID && env.APPLE_KEY_ID && env.APPLE_PRIVATE_KEY);

/** Exchanges the one-time authorization code for Apple's refresh token. Null if not possible. */
export async function appleRefreshToken(env, code, clientId) {
  if (!appleKeysReady(env) || !code || !clientId) return null;
  try {
    const response = await fetch(`${appleBase(env)}/auth/token`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ grant_type: 'authorization_code', code, client_id: clientId, client_secret: await appleClientSecret(env, clientId) }),
    });
    const data = await response.json().catch(() => ({}));
    return response.ok && data.refresh_token ? { token: data.refresh_token, clientId } : null;
  } catch (error) {
    console.error('Apple token exchange failed', error);
    return null;
  }
}

/** Revokes the Apple login (best effort). */
export async function appleRevoke(env, stored) {
  if (!appleKeysReady(env) || !stored?.token) return false;
  try {
    const response = await fetch(`${appleBase(env)}/auth/revoke`, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({ client_id: stored.clientId, client_secret: await appleClientSecret(env, stored.clientId), token: stored.token, token_type_hint: 'refresh_token' }),
    });
    return response.ok;
  } catch (error) {
    console.error('Apple revoke failed', error);
    return false;
  }
}
