#!/usr/bin/env bash
# Starts the server locally with an empty test database, runs the checks, stops it.
set -euo pipefail
cd "$(dirname "$0")/.."
PORT=8799
STATE=.wrangler/test-state
rm -rf "$STATE"
CI=true npx wrangler d1 migrations apply baqala --local --persist-to "$STATE" >/dev/null
npx wrangler dev --port "$PORT" --persist-to "$STATE" --var SETUP_KEY:local-setup-key >/tmp/baqala-dev.log 2>&1 &
SERVER=$!
trap 'kill "$SERVER" 2>/dev/null || true' EXIT
for _ in $(seq 1 60); do
  if curl -fsS "http://127.0.0.1:$PORT/v1/health" >/dev/null 2>&1; then break; fi
  sleep 1
done
API_URL="http://127.0.0.1:$PORT" SETUP_KEY=local-setup-key node test/api.test.mjs
