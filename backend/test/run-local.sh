#!/usr/bin/env bash
# Starts the server locally with empty test databases, runs the checks, stops it.
#   1. without payments (test orders)
#   2. with payments, against a fake Stripe (test/mock-stripe.mjs)
set -euo pipefail
cd "$(dirname "$0")/.."
# Local addresses must not go through a proxy.
export NO_PROXY="127.0.0.1,localhost${NO_PROXY:+,$NO_PROXY}"
export no_proxy="$NO_PROXY"
PIDS=()
stop_all() {
  # npx starts wrangler, wrangler starts workerd: stop the whole tree.
  for pid in "${PIDS[@]}"; do pkill -TERM -P "$pid" 2>/dev/null || true; done
  for pid in "${PIDS[@]}"; do pkill -TERM -f "wrangler dev --port" 2>/dev/null || true; kill "$pid" 2>/dev/null || true; done
  pkill -TERM -f "$(pwd)/node_modules/@cloudflare/workerd" 2>/dev/null || true
}
trap stop_all EXIT

wait_for() {
  for _ in $(seq 1 60); do
    if curl -fsS "$1" >/dev/null 2>&1; then return 0; fi
    sleep 1
  done
  echo "Server at $1 did not start. Log:" >&2
  tail -n 40 "$2" >&2
  return 1
}

start_server() { # port state-dir log, then extra --var arguments
  local port=$1 state=$2 log=$3
  shift 3
  rm -rf "$state"
  CI=true npx wrangler d1 migrations apply DB --local --persist-to "$state" >/dev/null
  # Test keys only: data key, demo login, and the fake Apple/Google login keys of the mock server.
  npx wrangler dev --port "$port" --persist-to "$state" --test-scheduled --var SETUP_KEY:local-setup-key \
    --var DATA_KEY:MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY= --var DEMO_LOGIN:yes \
    --var GOOGLE_JWKS_URL:http://127.0.0.1:12111/jwks/google --var APPLE_JWKS_URL:http://127.0.0.1:12111/jwks/apple \
    --var GOOGLE_CLIENT_IDS:test-google-client --var APPLE_CLIENT_IDS:ae.baqala.baqala,test.services \
    --var APPLE_AUTH_BASE:http://127.0.0.1:12111 --var APPLE_TEAM_ID:TESTTEAM01 --var APPLE_KEY_ID:TESTKEY001 \
    --var "APPLE_PRIVATE_KEY:$(node -e "const {generateKeyPairSync}=require('crypto');process.stdout.write(generateKeyPairSync('ec',{namedCurve:'P-256'}).privateKey.export({type:'pkcs8',format:'der'}).toString('base64'))")" \
    "$@" >"$log" 2>&1 &
  PIDS+=($!)
  wait_for "http://127.0.0.1:$port/v1/health" "$log"
}

# The fake Stripe also stands in for Google's address search.
node test/mock-stripe.mjs >/tmp/baqala-mock-stripe.log 2>&1 &
PIDS+=($!)

echo "== without payments"
start_server 8799 .wrangler/test-state /tmp/baqala-dev.log \
  --var GOOGLE_MAPS_SERVER_KEY:maps-test-key \
  --var GOOGLE_API_BASE:http://127.0.0.1:12111
API_URL="http://127.0.0.1:8799" SETUP_KEY=local-setup-key node test/api.test.mjs

echo
echo "== with payments (fake Stripe)"
start_server 8798 .wrangler/test-state-payments /tmp/baqala-dev-payments.log \
  --var PAYMENTS:stripe \
  --var STRIPE_SECRET_KEY:sk_test_local \
  --var STRIPE_PUBLISHABLE_KEY:pk_test_local \
  --var STRIPE_WEBHOOK_SECRET:whsec_test_local \
  --var STRIPE_API_BASE:http://127.0.0.1:12111 \
  --var PENDING_TIMEOUT_MINUTES:0
API_URL="http://127.0.0.1:8798" node test/payments.test.mjs
