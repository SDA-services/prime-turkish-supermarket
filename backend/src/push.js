// Push messages through Firebase Cloud Messaging (Android and iPhone).
//
// Needs the secret FCM_SERVICE_ACCOUNT: the JSON key of a Google service
// account of the shop's Firebase project (Project settings > Service
// accounts > Generate new private key). Without it nothing is sent and the
// apps keep asking the server every few seconds, as before.

import { now } from './lib.js';

const all = async (statement) => (await statement.all()).results;
const encoder = new TextEncoder();
const b64url = (bytes) => btoa(String.fromCharCode(...new Uint8Array(bytes))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');

function account(env) {
  if (!env.FCM_SERVICE_ACCOUNT) return null;
  try {
    const parsed = JSON.parse(env.FCM_SERVICE_ACCOUNT);
    return parsed.client_email && parsed.private_key && parsed.project_id ? parsed : null;
  } catch {
    console.error('FCM_SERVICE_ACCOUNT is not valid JSON; push messages are off.');
    return null;
  }
}

export const pushReady = (env) => Boolean(account(env));

let cached = { email: '', token: '', expires: 0 };

/** Short-lived Google access token, signed with the service account key (cached for about an hour). */
async function accessToken(env, sa) {
  if (cached.email === sa.client_email && cached.expires > Date.now() + 60_000) return cached.token;
  const tokenUrl = env.GOOGLE_OAUTH_URL || 'https://oauth2.googleapis.com/token';
  const issued = Math.floor(Date.now() / 1000);
  const header = b64url(encoder.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })));
  const claims = b64url(encoder.encode(JSON.stringify({
    iss: sa.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: tokenUrl, iat: issued, exp: issued + 3600,
  })));
  const pem = sa.private_key.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(pem), (c) => c.charCodeAt(0));
  const key = await crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
  const signature = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, encoder.encode(`${header}.${claims}`));
  const response = await fetch(tokenUrl, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: `${header}.${claims}.${b64url(signature)}` }),
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || !data.access_token) throw new Error(`Google refused the push login (${response.status})`);
  cached = { email: sa.client_email, token: data.access_token, expires: Date.now() + (data.expires_in || 3600) * 1000 };
  return cached.token;
}

/**
 * Sends a message to every phone of the given customers or team members.
 * `data` values become texts (FCM only carries texts). Never throws: a push
 * that fails must not break the order flow.
 */
export async function sendPush(env, db, role, ids, { title, body, data = {} }) {
  const sa = account(env);
  const list = [...new Set(ids.filter((id) => id != null))];
  if (!sa || !list.length) return 0;
  try {
    const devices = await all(
      db.prepare(`SELECT token FROM push_devices WHERE role = ? AND subject_id IN (${list.map(() => '?').join(', ')})`).bind(role, ...list),
    );
    if (!devices.length) return 0;
    const token = await accessToken(env, sa);
    const base = env.FCM_BASE || 'https://fcm.googleapis.com';
    const payload = Object.fromEntries(Object.entries(data).map(([k, v]) => [k, String(v)]));
    let sent = 0;
    await Promise.all(devices.map(async ({ token: device }) => {
      const response = await fetch(`${base}/v1/projects/${sa.project_id}/messages:send`, {
        method: 'POST',
        headers: { authorization: `Bearer ${token}`, 'content-type': 'application/json' },
        body: JSON.stringify({
          message: {
            token: device,
            notification: { title, body },
            data: payload,
            android: { priority: 'high', notification: { sound: 'default' } },
            apns: { payload: { aps: { sound: 'default' } } },
          },
        }),
      });
      if (response.ok) {
        sent += 1;
        return;
      }
      const error = await response.json().catch(() => ({}));
      const code = JSON.stringify(error);
      // The app was removed or the token expired: forget this phone.
      if (response.status === 404 || code.includes('UNREGISTERED') || code.includes('registration token is not a valid')) {
        await db.prepare('DELETE FROM push_devices WHERE token = ?').bind(device).run();
      } else {
        console.error(`Push failed (${response.status}): ${code.slice(0, 300)}`);
      }
    }));
    return sent;
  } catch (error) {
    console.error('Push failed:', error?.message || error);
    return 0;
  }
}

/** Stores the push address of a phone for a customer or a team member (one owner per phone). */
export async function registerDevice(db, role, subjectId, token, platform) {
  await db
    .prepare(
      `INSERT INTO push_devices (token, role, subject_id, platform, updated_at) VALUES (?, ?, ?, ?, ?)
       ON CONFLICT (token) DO UPDATE SET role = excluded.role, subject_id = excluded.subject_id, platform = excluded.platform, updated_at = excluded.updated_at`,
    )
    .bind(token, role, subjectId, platform, now())
    .run();
}
