// Used by the "Server" workflow on GitHub. Finds the D1 database "baqala" in
// the Cloudflare account (or creates it on the first run) and writes
// wrangler.deploy.json, the settings file with the database id filled in.
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';
import { loadShop } from '../../tools/shop.mjs';

// The shop this server is for (white label). SHOP=<id> picks shops/<id>/shop.json.
const shop = loadShop(process.env.SHOP || 'demo');
// One server and one database per shop. The demo keeps its first names.
const NAME = shop.id === 'demo' ? 'baqala' : `${shop.id}-db`;
const wrangler = (...args) => execFileSync('npx', ['wrangler', ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });
const find = () => JSON.parse(wrangler('d1', 'list', '--json')).find((db) => db.name === NAME);

let database = find();
if (!database) {
  console.log(`Creating the database "${NAME}" ...`);
  wrangler('d1', 'create', NAME);
  database = find();
}
const id = database?.uuid || database?.database_id || database?.id;
if (!id) throw new Error(`Could not find or create the D1 database "${NAME}".`);

// wrangler.jsonc has comments on lines of their own; drop them to get plain JSON.
const config = JSON.parse(readFileSync('wrangler.jsonc', 'utf8').replace(/^\s*\/\/.*$/gm, ''));
config.d1_databases[0].database_id = id;

config.vars.SHOP_CONFIG = JSON.stringify(shop);
config.d1_databases[0].database_name = NAME;
if (shop.id !== 'demo') config.name = `${shop.id}-api`;
config.vars.GOOGLE_MAPS_BROWSER_KEY = process.env.GOOGLE_MAPS_BROWSER_KEY || '';
console.log(`Shop: ${shop.name} (${shop.id}).`);

// Payments: switched on when a Stripe secret key is available to the workflow.
if (process.env.STRIPE_SECRET_KEY) {
  config.vars.PAYMENTS = 'stripe';
  config.vars.STRIPE_PUBLISHABLE_KEY = process.env.STRIPE_PUBLISHABLE_KEY || '';
  if (!config.vars.STRIPE_PUBLISHABLE_KEY) console.warn('STRIPE_PUBLISHABLE_KEY is missing: the app cannot show the payment sheet.');
  console.log(`Payments: on (${process.env.STRIPE_SECRET_KEY.includes('_live_') ? 'LIVE' : 'test mode'}).`);
} else {
  console.log('Payments: off (no STRIPE_SECRET_KEY). Orders are test orders.');
}
writeFileSync('wrangler.deploy.json', `${JSON.stringify(config, null, 2)}\n`);
console.log(`Using database ${NAME} (${id}).`);
