#!/usr/bin/env node
// Starts a shop on this computer for a demonstration:
//   server + store dashboard on http://localhost:8787, reachable by phones in the same Wi-Fi.
//
//   npm run demo                 the demo shop
//   npm run demo -- prime        the shop in shops/prime
//   npm run demo -- prime fresh  start again with an empty database
//
// On the first start it creates the owner login, two riders and a few sample
// orders and writes all logins to demo-logins.txt. Stop with Ctrl+C.
//
// Optional, in backend/.dev.vars (never commit this file):
//   STRIPE_SECRET_KEY=sk_test_...        card payments in test mode
//   STRIPE_PUBLISHABLE_KEY=pk_test_...
//   GOOGLE_MAPS_SERVER_KEY=...           address search in the apps
//   GOOGLE_MAPS_BROWSER_KEY=...          Google map in the dashboard (otherwise OpenStreetMap)
import { spawn, spawnSync } from 'node:child_process';
import { randomBytes } from 'node:crypto';
import { existsSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { networkInterfaces } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const BACKEND = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const ROOT = resolve(BACKEND, '..');
const PORT = Number(process.env.PORT || 8787);
const [shopId = 'demo', fresh] = process.argv.slice(2);
const windows = process.platform === 'win32';
const npx = (args, options = {}) => (options.wait === false ? spawn : spawnSync)('npx', args, { cwd: BACKEND, stdio: 'inherit', shell: windows, ...options });

// 1. Settings of the shop into the apps and the local server.
const applied = spawnSync(process.execPath, [join(ROOT, 'tools/shop.mjs'), 'apply', shopId], { stdio: 'inherit', env: { ...process.env, DEMO: '1' } });
if (applied.status !== 0) process.exit(1);
const shop = JSON.parse(readFileSync(join(ROOT, 'shops', shopId, 'shop.json'), 'utf8'));

// Personal data is stored encrypted. The demo keeps its own data key in
// backend/.dev.vars (made once), so the demo data stays readable between starts.
{
  const file = join(BACKEND, '.dev.vars');
  const current = readFileSync(file, 'utf8');
  if (!/^DATA_KEY=/m.test(current)) writeFileSync(file, `${current.trimEnd()}\nDATA_KEY=${randomBytes(32).toString('base64')}\n`);
}
const vars = Object.fromEntries(
  readFileSync(join(BACKEND, '.dev.vars'), 'utf8').split('\n').filter((l) => /^[A-Z_]+=/.test(l)).map((l) => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1).replace(/^'|'$/g, '')]),
);
const payments = Boolean(vars.STRIPE_SECRET_KEY);

// 2. Local database of this shop.
const state = join(BACKEND, '.wrangler', `demo-${shopId}`);
if (fresh === 'fresh') rmSync(state, { recursive: true, force: true });
const firstRun = !existsSync(state);
console.log(`\nPreparing the database of "${shop.name}" ...`);
if (npx(['wrangler', 'd1', 'migrations', 'apply', 'DB', '--local', '--persist-to', state], { stdio: ['ignore', 'ignore', 'inherit'], env: { ...process.env, CI: 'true' } }).status !== 0) {
  console.error('The database could not be prepared. Did you run "npm install" in the backend folder?');
  process.exit(1);
}

// 3. Server and dashboard.
const setupKey = randomBytes(12).toString('hex');
const server = npx(
  [
    'wrangler', 'dev', '--ip', '0.0.0.0', '--port', String(PORT), '--persist-to', state, '--var', `SETUP_KEY:${setupKey}`,
    // Demo login in the customer app, for phones without Apple or Google login set up.
    '--var', 'DEMO_LOGIN:yes',
    ...(payments ? ['--var', 'PAYMENTS:stripe'] : []),
  ],
  { wait: false, stdio: ['ignore', 'pipe', 'inherit'] },
);
server.stdout.on('data', () => {});
const stop = () => {
  if (windows) spawnSync('taskkill', ['/pid', String(server.pid), '/T', '/F'], { stdio: 'ignore' });
  else server.kill('SIGTERM');
  process.exit(0);
};
process.on('SIGINT', stop);
process.on('SIGTERM', stop);

const base = `http://127.0.0.1:${PORT}`;
async function call(method, path, body, token) {
  const response = await fetch(base + path, {
    method,
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  return { status: response.status, data: await response.json().catch(() => null) };
}
for (let i = 0; ; i += 1) {
  try {
    if ((await fetch(`${base}/v1/health`)).ok) break;
  } catch { /* not up yet */ }
  if (i > 90) {
    console.error('The server did not start.');
    stop();
  }
  await new Promise((r) => setTimeout(r, 1000));
}

// 4. First start: owner, riders, sample orders.
const loginsFile = join(ROOT, 'demo-logins.txt');
if (firstRun || !existsSync(loginsFile)) {
  const email = 'owner@demo.shop';
  const password = `demo-${randomBytes(4).toString('hex')}`;
  const setup = await call('POST', '/v1/setup', { setupKey, email, password, name: 'Store owner' });
  if (setup.status === 201) {
    const token = (await call('POST', '/v1/owner/login', { email, password })).data.token;
    const riders = [];
    for (const [name, phone] of [['Rashid Khan', '+971500000101'], ['Imran Siddiqui', '+971500000102']]) {
      const r = await call('POST', '/v1/owner/staff', { name, phone, role: 'both' }, token);
      riders.push(`${name}: Staff ID ${r.data.staff.staffId}, password ${r.data.oneTimePassword}`);
    }
    if (!payments) {
      const { lat, lng } = shop.store;
      const samples = [
        ['Sara A.', '+971500000201', 'Building 4, Apt 1203', 0.006, 0.004, [['milk', 2], ['eggs', 1], ['loaf', 1]]],
        ['Omar H.', '+971500000202', 'Tower B, Apt 805', -0.008, 0.009, [['banana', 1], ['apple', 2], ['water', 6]]],
        ['Lina K.', '+971500000203', 'Villa 12', 0.012, -0.007, [['cheese', 1], ['baguette', 2], ['juice', 1]]],
      ];
      for (const [name, phone, line, dLat, dLng, items] of samples) {
        const shopper = (await call('POST', '/v1/auth/demo', { name })).data.token;
        await call('POST', '/v1/orders', {
          customer: { name, phone },
          address: { line, area: 'near the store', lat: lat + dLat, lng: lng + dLng },
          items: items.map(([productId, quantity]) => ({ productId, quantity })),
        }, shopper);
      }
    }
    writeFileSync(
      loginsFile,
      [`Demo logins for "${shop.name}" (created ${new Date().toLocaleString()})`, '', 'Store dashboard', `  Email:    ${email}`, `  Password: ${password}`, '', 'Team app (riders and packers)', ...riders.map((r) => `  ${r}`), ''].join('\n'),
    );
  }
}

// 5. Where to open it.
const lan = Object.values(networkInterfaces()).flat().filter((a) => a && a.family === 'IPv4' && !a.internal).map((a) => a.address);
console.log(`
================================================================
  ${shop.name} is running.

  Store dashboard on this PC:   http://localhost:${PORT}
${lan.map((ip) => `  From a phone in the same Wi-Fi: http://${ip}:${PORT}`).join('\n')}

  Logins: see demo-logins.txt in the project folder
  Payments: ${payments ? 'Stripe test mode (card 4242 4242 4242 4242)' : 'off (orders are test orders)'}

  In the apps, set the server address to one of the "phone" addresses above.
  Stop with Ctrl+C.
================================================================
`);
if (existsSync(loginsFile)) console.log(readFileSync(loginsFile, 'utf8'));
