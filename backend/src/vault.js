// Protection of personal data.
//
// Names, phone numbers, addresses, positions and e-mail addresses are stored
// encrypted (AES-256-GCM). The key (DATA_KEY, 32 random bytes in base64) lives
// only in Cloudflare as a secret; the database alone is useless without it.
// Look-ups (e.g. "is this Apple account known?") use a keyed hash (HMAC), so
// the database holds no readable account ids either.
import { HttpError } from './lib.js';

let cached = { raw: undefined, keys: null };

const b64 = {
  encode(bytes) {
    let s = '';
    for (const b of bytes) s += String.fromCharCode(b);
    return btoa(s);
  },
  decode(text) {
    const s = atob(text);
    const out = new Uint8Array(s.length);
    for (let i = 0; i < s.length; i += 1) out[i] = s.charCodeAt(i);
    return out;
  },
};

async function keys(env) {
  const raw = env.DATA_KEY;
  if (cached.raw === raw && cached.keys) return cached.keys;
  if (!raw) throw new HttpError(503, 'not_configured', 'This server has no data key yet. Personal data cannot be stored.');
  let secret;
  try {
    secret = b64.decode(raw);
  } catch {
    secret = new Uint8Array(0);
  }
  if (secret.length !== 32) throw new HttpError(503, 'not_configured', 'The data key of this server is not valid.');
  const base = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveKey']);
  const derive = (info, algorithm, usages) =>
    crypto.subtle.deriveKey({ name: 'HKDF', hash: 'SHA-256', salt: new Uint8Array(32), info: new TextEncoder().encode(info) }, base, algorithm, false, usages);
  const result = {
    aes: await derive('pii-encryption-v1', { name: 'AES-GCM', length: 256 }, ['encrypt', 'decrypt']),
    mac: await derive('lookup-hash-v1', { name: 'HMAC', hash: 'SHA-256', length: 256 }, ['sign']),
  };
  cached = { raw, keys: result };
  return result;
}

/** Encrypts a value (any JSON) into a text "v1.<base64>". */
export async function seal(env, value) {
  if (value == null) return null;
  const { aes } = await keys(env);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = new TextEncoder().encode(JSON.stringify(value));
  const box = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, aes, data));
  const out = new Uint8Array(iv.length + box.length);
  out.set(iv);
  out.set(box, iv.length);
  return `v1.${b64.encode(out)}`;
}

/** Decrypts what seal() made. Returns null for empty or unreadable values. */
export async function unseal(env, sealed) {
  if (!sealed || !String(sealed).startsWith('v1.')) return null;
  const { aes } = await keys(env);
  try {
    const raw = b64.decode(String(sealed).slice(3));
    const plain = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: raw.slice(0, 12) }, aes, raw.slice(12));
    return JSON.parse(new TextDecoder().decode(plain));
  } catch {
    console.error('A protected value could not be decrypted (wrong DATA_KEY?).');
    return null;
  }
}

/** Keyed hash for look-ups, as hex. Same input, same output; not reversible. */
export async function lookupHash(env, value) {
  const { mac } = await keys(env);
  const sig = new Uint8Array(await crypto.subtle.sign('HMAC', mac, new TextEncoder().encode(String(value))));
  return [...sig].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export const base64 = b64;
