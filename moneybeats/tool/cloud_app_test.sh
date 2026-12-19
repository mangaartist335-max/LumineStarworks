#!/usr/bin/env bash
# Runs the app's own Supabase code and sync engine against the LOCAL stack
# (test/cloud/). Start it first: supabase start && supabase functions serve
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$here"
status="$("${SUPABASE:-supabase}" status -o json 2>/dev/null | sed -n '/^{/,$p')"
value() { printf '%s' "$status" | python3 -c "import json,sys; print(json.load(sys.stdin)['$1'])"; }
export MB_SUPABASE_URL="$(value API_URL)"
export MB_PUBLISHABLE_KEY="$(value PUBLISHABLE_KEY)"
export MB_MAILPIT_URL="$(value MAILPIT_URL)"
# Local stack only: lets the campaign test set up a sandbox campaign.
export MB_SERVICE_KEY="$(value SERVICE_ROLE_KEY)"
flutter test test/cloud/
