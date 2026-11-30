#!/usr/bin/env bash
# Runs the MoneyBeats backend tests against the LOCAL Supabase stack:
# database tests (pgTAP), Edge Function unit tests, and end-to-end tests
# (Phase 4 accounts and sync, Phase 5 commercial flows).
#
#   cd moneybeats
#   supabase start            # once (needs Docker)
#   ./tool/backend_test.sh
#
# The script serves the Edge Functions itself with throwaway local test
# settings: a fake Stripe test key pointing at a stand-in Stripe API the
# tests run on this machine, and made-up webhook and partner secrets. No
# real provider is contacted and nothing here is a real credential.
#
# Override the commands with SUPABASE=... and DENO=... if they aren't on PATH.

set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$here"

supabase="${SUPABASE:-supabase}"
deno="${DENO:-deno}"

echo "Database tests (pgTAP)..."
"$supabase" test db

echo "Edge Function unit tests..."
"$deno" test --config supabase/functions/deno.json supabase/functions/tests/

status="$("$supabase" status -o json 2>/dev/null | sed -n '/^{/,$p')"
value() { printf '%s' "$status" | python3 -c "import json,sys; print(json.load(sys.stdin)['$1'])"; }
export MB_SUPABASE_URL="$(value API_URL)"
export MB_PUBLISHABLE_KEY="$(value PUBLISHABLE_KEY)"
export MB_SERVICE_KEY="$(value SERVICE_ROLE_KEY)"
export MB_MAILPIT_URL="$(value MAILPIT_URL)"
export MB_DB_URL="$(value DB_URL)"

# Local-only test settings (fake values).
export MB_FAKE_STRIPE_PORT=54399
export MB_STRIPE_WEBHOOK_SECRET=whsec_moneybeats_local_tests_only
export MB_BITLABS_SECRET=bitlabs-local-test-secret-value
export MB_BITLABS_CALLBACK_URL=https://moneybeats.local/functions/v1/bitlabs-callback
env_file="$(mktemp)"
cat > "$env_file" <<EOF
STRIPE_SECRET_KEY=sk_test_moneybeatslocalonly
STRIPE_WEBHOOK_SECRET=$MB_STRIPE_WEBHOOK_SECRET
STRIPE_API_BASE=http://host.docker.internal:$MB_FAKE_STRIPE_PORT
BUSINESS_SITE_URL=http://127.0.0.1:3100
BITLABS_APP_SECRET=$MB_BITLABS_SECRET
BITLABS_CALLBACK_URL=$MB_BITLABS_CALLBACK_URL
MONEYBEATS_PUBLIC_URL=$MB_SUPABASE_URL
EOF

echo "Serving Edge Functions with local test settings..."
"$supabase" functions serve --env-file "$env_file" > "${TMPDIR:-/tmp}/moneybeats-functions.log" 2>&1 &
serve_pid=$!
trap 'kill $serve_pid 2>/dev/null || true; rm -f "$env_file"' EXIT
for _ in $(seq 1 60); do
  code="$(curl -s -o /dev/null -w '%{http_code}' -X POST "$MB_SUPABASE_URL/functions/v1/commercial-maintenance" || true)"
  [ "$code" = "403" ] && break
  sleep 1
done

echo "End-to-end tests against the local stack..."
"$deno" test --config supabase/functions/deno.json --allow-net --allow-env --allow-run=psql --allow-read supabase/tests/functions/

echo "All backend tests passed."
