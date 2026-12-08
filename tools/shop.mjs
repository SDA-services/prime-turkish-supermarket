#!/usr/bin/env node
// White label: one code base, one settings file per shop (shops/<id>/shop.json).
//
//   node tools/shop.mjs new <id> "<Shop name>"   copy the demo shop as a start for a new customer
//   node tools/shop.mjs apply <id>               write the settings of this shop into the apps,
//                                                the dashboard and the local server
//   node tools/shop.mjs check                    check every shop file (used by GitHub)
//
// `apply` also reads these environment variables (never stored in shop.json):
//   API_URL               address of the shop's server, built into the apps
//   GOOGLE_MAPS_API_KEY   Google Maps key for the Android and iPhone apps
//   DEMO=1                allow plain http to a server on the local network (demo builds only)
import { copyFileSync, existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const SHOPS = join(ROOT, 'shops');
const APPS = { customer: 'customer-app/flutter', team: 'driver-app/flutter' };

const fail = (message) => {
  console.error(`\n  ${message}\n`);
  process.exit(1);
};

export function loadShop(id) {
  const file = join(SHOPS, id, 'shop.json');
  if (!existsSync(file)) fail(`There is no shop "${id}". Shops: ${listShops().join(', ') || 'none'}`);
  const shop = JSON.parse(readFileSync(file, 'utf8'));
  const problems = validate(shop, id);
  if (problems.length) fail(`shops/${id}/shop.json has problems:\n  - ${problems.join('\n  - ')}`);
  return shop;
}

const listShops = () => readdirSync(SHOPS, { withFileTypes: true }).filter((e) => e.isDirectory() && !e.name.startsWith('_')).map((e) => e.name);
const isColor = (v) => /^#[0-9A-Fa-f]{6}$/.test(v || '');
const isAppId = (v) => /^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$/.test(v || '');

function validate(shop, folder) {
  const p = [];
  if (shop.id !== folder) p.push(`"id" must be "${folder}" (the folder name)`);
  if (!/^[a-z0-9-]{2,30}$/.test(shop.id || '')) p.push('"id": 2 to 30 small letters, digits or hyphens');
  for (const key of ['name', 'shortName']) if (!shop[key] || String(shop[key]).length > 40) p.push(`"${key}" is missing or longer than 40 characters`);
  if (!/^[A-Z]{1,4}$/.test(shop.orderPrefix || '')) p.push('"orderPrefix": 1 to 4 capital letters, e.g. "PT"');
  if (!/^[A-Z]{3}$/.test(shop.currency?.code || '')) p.push('"currency.code": three capital letters, e.g. "AED"');
  if (![0, 2, 3].includes(shop.currency?.decimals)) p.push('"currency.decimals": 0, 2 or 3');
  if (typeof shop.utcOffsetHours !== 'number' || Math.abs(shop.utcOffsetHours) > 14) p.push('"utcOffsetHours": a number like 4 for Dubai');
  const s = shop.store || {};
  if (typeof s.lat !== 'number' || Math.abs(s.lat) > 90 || typeof s.lng !== 'number' || Math.abs(s.lng) > 180) p.push('"store.lat" and "store.lng": the shop position as numbers');
  const d = shop.delivery || {};
  for (const key of ['radiusKm', 'fee', 'freeFrom', 'minutes']) if (!Number.isInteger(d[key]) || d[key] < 0) p.push(`"delivery.${key}" must be a whole number of 0 or more`);
  for (const key of ['primary', 'primarySoft', 'heroStart', 'heroEnd', 'accent', 'mint', 'background']) {
    if (!isColor(shop.brand?.[key])) p.push(`"brand.${key}" must be a colour like "#0B6B3A"`);
  }
  for (const app of ['customer', 'team']) {
    const a = shop.apps?.[app] || {};
    if (!a.name || a.name.length > 30) p.push(`"apps.${app}.name" is missing or longer than 30 characters`);
    if (!isAppId(a.androidId)) p.push(`"apps.${app}.androidId" must look like "ae.company.app"`);
    if (!isAppId(a.iosId)) p.push(`"apps.${app}.iosId" must look like "ae.company.app"`);
  }
  if (shop.apps?.customer?.androidId === shop.apps?.team?.androidId) p.push('the customer app and the team app need different androidIds');
  const login = shop.login || {};
  if (!login.apple && !login.google) p.push('"login": switch on "apple" or "google" (customers must be able to sign in)');
  for (const key of ['appleServicesId', 'googleServerClientId', 'googleIosClientId']) {
    if (login[key] != null && typeof login[key] !== 'string') p.push(`"login.${key}" must be a text`);
  }
  if (login.googleIosClientId && !/\.apps\.googleusercontent\.com$/.test(login.googleIosClientId)) p.push('"login.googleIosClientId" must end with .apps.googleusercontent.com');
  const inv = shop.invoice || {};
  if (inv.trn && !/^\d{15}$/.test(inv.trn)) p.push('"invoice.trn": the 15-digit Tax Registration Number, or empty');
  if (inv.vatRate != null && (typeof inv.vatRate !== 'number' || inv.vatRate < 0 || inv.vatRate > 30)) p.push('"invoice.vatRate": a number like 5');
  for (const key of ['prefix', 'creditPrefix']) if (inv[key] != null && !/^[A-Z]{1,6}$/.test(inv[key])) p.push(`"invoice.${key}": 1 to 6 capital letters`);
  const push = shop.push || {};
  for (const key of ['projectId', 'senderId', 'apiKey']) if (push[key] != null && typeof push[key] !== 'string') p.push(`"push.${key}" must be a text`);
  const weeks = shop.privacy?.retentionWeeks;
  if (!Number.isInteger(weeks) || weeks < 1 || weeks > 520) p.push('"privacy.retentionWeeks": whole number of weeks between 1 and 520');
  return p;
}

/** "123-abc.apps.googleusercontent.com" -> "com.googleusercontent.apps.123-abc" */
const reversed = (clientId) => (clientId ? `com.googleusercontent.apps.${clientId.replace(/\.apps\.googleusercontent\.com$/, '')}` : '');

/** Colour "#0B6B3A" as the number Flutter expects (0xFF0B6B3A), written in decimal. */
const argb = (hex) => String(parseInt(`FF${hex.slice(1)}`, 16));

function dartDefines(shop, app) {
  const b = shop.brand;
  return {
    SHOP_ID: shop.id,
    SHOP_NAME: shop.name,
    SHOP_SHORT_NAME: shop.shortName,
    APP_NAME: shop.apps[app].name,
    COUNTRY: shop.country || 'AE',
    CURRENCY: shop.currency.code,
    CURRENCY_DECIMALS: String(shop.currency.decimals),
    STORE_LAT: String(shop.store.lat),
    STORE_LNG: String(shop.store.lng),
    STORE_PHONE: shop.store.phone || '',
    DELIVERY_RADIUS_KM: String(shop.delivery.radiusKm),
    DELIVERY_MINUTES: String(shop.delivery.minutes),
    BRAND_PRIMARY: argb(b.primary),
    BRAND_PRIMARY_SOFT: argb(b.primarySoft),
    BRAND_HERO_START: argb(b.heroStart),
    BRAND_HERO_END: argb(b.heroEnd),
    BRAND_ACCENT: argb(b.accent),
    BRAND_MINT: argb(b.mint),
    BRAND_BACKGROUND: argb(b.background),
    API_URL: process.env.API_URL || '',
    MAPS_API_KEY: process.env.GOOGLE_MAPS_API_KEY || '',
    APPLE_MERCHANT_ID: process.env.APPLE_MERCHANT_ID || shop.apps.appleMerchantId || '',
    LOGIN_APPLE: String(Boolean(shop.login?.apple)),
    LOGIN_GOOGLE: String(Boolean(shop.login?.google)),
    APPLE_SERVICES_ID: shop.login?.appleServicesId || '',
    GOOGLE_SERVER_CLIENT_ID: shop.login?.googleServerClientId || '',
    GOOGLE_IOS_CLIENT_ID: shop.login?.googleIosClientId || '',
    PRIVACY_WEEKS: String(shop.privacy?.retentionWeeks ?? 8),
    TEXT_WELCOME_TITLE: encodeURIComponent(shop.ui?.texts?.welcomeTitle || ''),
    TEXT_WELCOME: encodeURIComponent(shop.ui?.texts?.welcomeText || ''),
    TEXT_TAGLINE: encodeURIComponent(shop.ui?.texts?.tagline || ''),
    // Push messages (Firebase). All empty: push is off in this app.
    FCM_PROJECT_ID: shop.push?.projectId || '',
    FCM_SENDER_ID: shop.push?.senderId || '',
    FCM_API_KEY: shop.push?.apiKey || '',
    FCM_ANDROID_APP_ID: shop.push?.[app]?.androidAppId || '',
    FCM_IOS_APP_ID: shop.push?.[app]?.iosAppId || '',
  };
}

const write = (path, content) => {
  mkdirSync(dirname(join(ROOT, path)), { recursive: true });
  writeFileSync(join(ROOT, path), content);
  console.log(`  wrote ${path}`);
};

function apply(id) {
  const shop = loadShop(id);
  const demo = process.env.DEMO === '1' || process.env.DEMO === 'true';
  console.log(`Shop "${shop.name}" (${id})${demo ? ', demo build' : ''}:`);
  for (const [app, dir] of Object.entries(APPS)) {
    const a = shop.apps[app];
    write(`${dir}/shop.defines.json`, `${JSON.stringify(dartDefines(shop, app), null, 2)}\n`);
    write(
      `${dir}/android/app/shop.properties`,
      [
        `# Written by tools/shop.mjs for shop "${id}". Do not edit; change shops/${id}/shop.json.`,
        `applicationId=${a.androidId}`,
        `appName=${a.name.replace(/[\\:=]/g, ' ')}`,
        `mapsApiKey=${process.env.GOOGLE_MAPS_API_KEY || ''}`,
        `cleartext=${demo}`,
        '',
      ].join('\n'),
    );
    write(
      `${dir}/ios/Flutter/Shop.xcconfig`,
      [
        `// Written by tools/shop.mjs for shop "${id}". Do not edit; change shops/${id}/shop.json.`,
        `SHOP_BUNDLE_ID=${a.iosId}`,
        `SHOP_APP_NAME=${a.name}`,
        `MAPS_API_KEY=${process.env.GOOGLE_MAPS_API_KEY || ''}`,
        // Google Sign-In on iPhone answers through this address scheme.
        `GOOGLE_REVERSED_CLIENT_ID=${reversed(shop.login?.googleIosClientId) || 'com.googleusercontent.apps.none'}`,
        '',
      ].join('\n'),
    );
    // Pictures of the shop (logo, hero, ...) into the app; the app shows built-in ones without them.
    const pictures = join(SHOPS, id, 'assets');
    const target = join(ROOT, dir, 'assets/shop');
    mkdirSync(target, { recursive: true });
    for (const file of readdirSync(target)) if (file !== '.gitkeep') rmSync(join(target, file));
    if (existsSync(pictures)) {
      for (const file of readdirSync(pictures)) {
        if (/\.(png|jpg|jpeg|webp)$/i.test(file) && file !== 'icon.png') copyFileSync(join(pictures, file), join(target, file));
      }
    }
    // App icon: shops/<id>/assets/icon.png (1024 x 1024) becomes the icon of both apps.
    const icon = join(pictures, 'icon.png');
    const iconConfig = join(ROOT, dir, 'flutter_launcher_icons.yaml');
    if (existsSync(icon)) {
      write(`${dir}/flutter_launcher_icons.yaml`, [
        `# Written by tools/shop.mjs for shop "${id}".`,
        'flutter_launcher_icons:',
        '  android: true',
        '  ios: true',
        `  image_path: "${icon.replace(/\\/g, '/')}"`,
        '  remove_alpha_ios: true',
        `  adaptive_icon_background: "${shop.brand.primary}"`,
        `  adaptive_icon_foreground: "${icon.replace(/\\/g, '/')}"`,
        '',
      ].join('\n'));
    } else if (existsSync(iconConfig)) {
      rmSync(iconConfig);
    }
  }
  // The dashboard gets the logo too.
  const logo = ['logo.png', 'logo.svg'].map((f) => join(SHOPS, id, 'assets', f)).find((f) => existsSync(f));
  const webShop = join(ROOT, 'store-dashboard/web/shop');
  mkdirSync(webShop, { recursive: true });
  for (const file of readdirSync(webShop)) if (file !== '.gitkeep') rmSync(join(webShop, file));
  if (logo) copyFileSync(logo, join(webShop, logo.endsWith('.svg') ? 'logo.svg' : 'logo.png'));
  // The local server reads the shop from backend/.dev.vars. Other lines in that file (e.g. Stripe keys) stay.
  const varsFile = join(ROOT, 'backend/.dev.vars');
  const kept = existsSync(varsFile) ? readFileSync(varsFile, 'utf8').split('\n').filter((l) => l.trim() && !l.startsWith('SHOP_CONFIG=')) : [];
  const packed = JSON.stringify(shop).replace(/'/g, '\\u0027');
  write('backend/.dev.vars', [...kept, `SHOP_CONFIG='${packed}'`, ''].join('\n'));
  console.log('Done.');
}

function create(id, name) {
  if (!/^[a-z0-9-]{2,30}$/.test(id || '')) fail('Usage: node tools/shop.mjs new <id> "<Shop name>"   (id: small letters, digits, hyphens)');
  if (!name) fail('Please give the shop name too, e.g. node tools/shop.mjs new prime "Prime Turkish Supermarket"');
  if (existsSync(join(SHOPS, id))) fail(`shops/${id} exists already.`);
  const shop = JSON.parse(readFileSync(join(SHOPS, 'demo', 'shop.json'), 'utf8'));
  const word = id.replace(/-/g, '');
  Object.assign(shop, { id, name, shortName: name.split(' ')[0].slice(0, 40), orderPrefix: word.slice(0, 2).toUpperCase() });
  shop.apps.customer = { name: name.slice(0, 30), androidId: `ae.sdaservices.${word}.shop`, iosId: `ae.sdaservices.${word}.shop` };
  shop.apps.team = { name: `${name.split(' ')[0]} Team`.slice(0, 30), androidId: `ae.sdaservices.${word}.team`, iosId: `ae.sdaservices.${word}.team` };
  shop.apps.appleMerchantId = '';
  shop.login = { ...shop.login, appleServicesId: '', googleServerClientId: '', googleIosClientId: '' };
  shop.invoice = { ...shop.invoice, legalName: name, address: '', trn: '', email: '' };
  shop.push = { ...shop.push, projectId: '', senderId: '', apiKey: '', customer: { androidAppId: '', iosAppId: '' }, team: { androidAppId: '', iosAppId: '' } };
  shop.ui = { texts: { welcomeTitle: 'Market fresh.\nAt your door.', welcomeText: `Groceries from ${name}, now or in a time slot you choose.`, tagline: '' } };
  mkdirSync(join(SHOPS, id));
  writeFileSync(join(SHOPS, id, 'shop.json'), `${JSON.stringify(shop, null, 2)}\n`);
  for (const file of ['logo.png']) if (existsSync(join(SHOPS, 'demo', file))) copyFileSync(join(SHOPS, 'demo', file), join(SHOPS, id, file));
  console.log(`Created shops/${id}/shop.json. Now fill in address, position, colours and delivery rules, then run:\n  node tools/shop.mjs apply ${id}`);
}

const isMain = process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const [command, id, name] = process.argv.slice(2);
  if (command === 'apply') apply(id || 'demo');
  else if (command === 'new') create(id, name);
  else if (command === 'check') {
    for (const shop of listShops()) loadShop(shop);
    console.log(`All shop files are fine: ${listShops().join(', ')}`);
  } else fail('Usage: node tools/shop.mjs new <id> "<name>" | apply <id> | check');
}
