// Small helpers shared by all routes: answers, input checks, passwords, logins.

export class HttpError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export const now = () => new Date().toISOString();

export function json(data, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' },
  });
}

/** Reads a JSON body of at most `limit` bytes (64 kB unless a route allows more). */
export async function readBody(request, limit = 64 * 1024) {
  const text = await request.text();
  if (text.length > limit) throw new HttpError(413, 'too_large', 'The request is too large.');
  if (!text) return {};
  try {
    const body = JSON.parse(text);
    if (body && typeof body === 'object' && !Array.isArray(body)) return body;
  } catch {
    // handled below
  }
  throw new HttpError(400, 'bad_json', 'The request body must be a JSON object.');
}

/** A trimmed text of limited length, or an error naming the field. */
export function text(value, field, { max = 200, required = true } = {}) {
  const result = typeof value === 'string' ? value.trim() : '';
  if (!result && required) throw new HttpError(400, 'missing_field', `"${field}" is required.`);
  if (result.length > max) throw new HttpError(400, 'too_long', `"${field}" is longer than ${max} characters.`);
  return result;
}

export function integer(value, field, { min = 0, max = 1_000_000 } = {}) {
  if (!Number.isInteger(value) || value < min || value > max) {
    throw new HttpError(400, 'bad_number', `"${field}" must be a whole number from ${min} to ${max}.`);
  }
  return value;
}

export function coordinate(value, field, limit) {
  if (typeof value !== 'number' || !Number.isFinite(value) || Math.abs(value) > limit) {
    throw new HttpError(400, 'bad_number', `"${field}" is not a valid coordinate.`);
  }
  return value;
}

// ---- passwords and tokens ----

const encoder = new TextEncoder();
const ITERATIONS = 100_000;

const toBase64 = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes)));
const fromBase64 = (value) => Uint8Array.from(atob(value), (c) => c.charCodeAt(0));

async function pbkdf2(password, salt, iterations) {
  const key = await crypto.subtle.importKey('raw', encoder.encode(password), 'PBKDF2', false, ['deriveBits']);
  return crypto.subtle.deriveBits({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations }, key, 256);
}

/** Stored form: pbkdf2$<rounds>$<salt>$<hash>. The password itself is never stored. */
export async function hashPassword(password) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const hash = await pbkdf2(password, salt, ITERATIONS);
  return `pbkdf2$${ITERATIONS}$${toBase64(salt)}$${toBase64(hash)}`;
}

export async function verifyPassword(password, stored) {
  const [scheme, rounds, salt, hash] = String(stored).split('$');
  if (scheme !== 'pbkdf2' || !salt || !hash) return false;
  const expected = fromBase64(hash);
  const actual = new Uint8Array(await pbkdf2(password, fromBase64(salt), Number(rounds)));
  if (actual.length !== expected.length) return false;
  let difference = 0;
  for (let i = 0; i < actual.length; i += 1) difference |= actual[i] ^ expected[i];
  return difference === 0;
}

export async function sha256(value) {
  const digest = await crypto.subtle.digest('SHA-256', encoder.encode(value));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** A random secret for logins and order tracking links. */
export function randomToken(bytes = 32) {
  return [...crypto.getRandomValues(new Uint8Array(bytes))].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** A password a person can read out and type: three short words and two digits. */
export function readablePassword() {
  const words = ['amber', 'basil', 'cedar', 'dune', 'falcon', 'ginger', 'harbor', 'indigo', 'jasmine', 'lemon', 'marina', 'olive', 'pearl', 'saffron', 'tulip', 'violet'];
  const pick = crypto.getRandomValues(new Uint8Array(5));
  return `${words[pick[0] % 16]}-${words[pick[1] % 16]}-${words[pick[2] % 16]}-${(pick[3] % 90) + 10}`;
}

const SESSION_DAYS = { owner: 14, staff: 30, customer: 90 };
const MAX_FAILED_LOGINS = 5;
const LOCK_MINUTES = 15;

export async function createSession(db, role, subjectId) {
  const token = randomToken();
  const expires = new Date(Date.now() + SESSION_DAYS[role] * 86_400_000).toISOString();
  await db
    .prepare('INSERT INTO sessions (token_hash, role, subject_id, created_at, expires_at) VALUES (?, ?, ?, ?, ?)')
    .bind(await sha256(token), role, subjectId, now(), expires)
    .run();
  return { token, expiresAt: expires };
}

/** Who is calling, from the "Authorization: Bearer <token>" header. */
export async function sessionFrom(request, db) {
  const header = request.headers.get('authorization') || '';
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  if (!token) return null;
  const hash = await sha256(token);
  const session = await db.prepare('SELECT role, subject_id, expires_at FROM sessions WHERE token_hash = ?').bind(hash).first();
  if (!session || session.expires_at < now()) return null;
  return { role: session.role, id: session.subject_id, tokenHash: hash };
}

/**
 * Checks a password for one row of `owners` or `staff` and counts failures:
 * after five wrong passwords the account is locked for 15 minutes.
 */
export async function checkLogin(db, table, row, password) {
  const invalid = new HttpError(401, 'wrong_login', 'ID or password is not correct.');
  if (!row) {
    // Same work as for a real account, so the answer time does not reveal which IDs exist.
    await hashPassword(password);
    throw invalid;
  }
  if (row.locked_until && row.locked_until > now()) {
    throw new HttpError(429, 'locked', 'Too many wrong passwords. Try again in 15 minutes.');
  }
  if (await verifyPassword(password, row.password_hash)) {
    if (row.failed_logins) await db.prepare(`UPDATE ${table} SET failed_logins = 0, locked_until = NULL WHERE id = ?`).bind(row.id).run();
    return;
  }
  const failed = row.failed_logins + 1;
  const lock = failed >= MAX_FAILED_LOGINS ? new Date(Date.now() + LOCK_MINUTES * 60_000).toISOString() : null;
  await db
    .prepare(`UPDATE ${table} SET failed_logins = ?, locked_until = ? WHERE id = ?`)
    .bind(lock ? 0 : failed, lock, row.id)
    .run();
  throw invalid;
}
