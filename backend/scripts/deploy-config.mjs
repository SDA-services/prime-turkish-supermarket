// Used by the "Server" workflow on GitHub. Finds the D1 database "baqala" in
// the Cloudflare account (or creates it on the first run) and writes
// wrangler.deploy.json, the settings file with the database id filled in.
import { execFileSync } from 'node:child_process';
import { readFileSync, writeFileSync } from 'node:fs';

const NAME = 'baqala';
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
writeFileSync('wrangler.deploy.json', `${JSON.stringify(config, null, 2)}\n`);
console.log(`Using database ${NAME} (${id}).`);
