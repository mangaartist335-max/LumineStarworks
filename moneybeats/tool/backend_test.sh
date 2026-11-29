#!/usr/bin/env bash
# Runs the MoneyBeats backend tests against the LOCAL Supabase stack:
# database tests (pgTAP), Edge Function unit tests, and end-to-end tests.
#
#   cd moneybeats
#   supabase start            # once (needs Docker)
#   supabase functions serve  # in another terminal
#   ./tool/backend_test.sh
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

echo "End-to-end tests against the local stack..."
status="$("$supabase" status -o json 2>/dev/null | sed -n '/^{/,$p')"
value() { printf '%s' "$status" | python3 -c "import json,sys; print(json.load(sys.stdin)['$1'])"; }
export MB_SUPABASE_URL="$(value API_URL)"
export MB_PUBLISHABLE_KEY="$(value PUBLISHABLE_KEY)"
export MB_SERVICE_KEY="$(value SERVICE_ROLE_KEY)"
export MB_MAILPIT_URL="$(value MAILPIT_URL)"
"$deno" test --config supabase/functions/deno.json --allow-net --allow-env supabase/tests/functions/

echo "All backend tests passed."
