#!/usr/bin/env bash
# End-to-end tests: the real production build of BuildBrief against
# stripe-mock (Stripe's official mock API) and a small mock Supabase.
# Covers billing, phone layouts and the PWA, site-wide checks (security
# headers, links, accessibility, privacy features, real sign-in, small
# screens) and a walkthrough of the phone app.
#
# Needs stripe-mock on your PATH (go install github.com/stripe/stripe-mock@latest,
# or `docker run -p 12111:12111 stripe/stripe-mock`) and Playwright's Chromium.
#
#   tests/billing/run.sh
set -euo pipefail
cd "$(dirname "$0")/../.."

cleanup() { kill $(jobs -p) 2>/dev/null || true; }
trap cleanup EXIT

if ! curl -s -o /dev/null http://localhost:12111/v1/customers -u sk_test_x:; then
  stripe-mock -http-port 12111 -https-port 12112 > /dev/null 2>&1 &
  sleep 2
fi
PORT=54321 node tests/billing/mock-supabase.cjs > /dev/null 2>&1 &

export NEXT_PUBLIC_SUPABASE_URL=http://127.0.0.1:54321
export NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=anon-key
export NEXT_PUBLIC_SITE_URL=http://localhost:3200
export STRIPE_SECRET_KEY=sk_test_e2e
export STRIPE_MOCK_URL=http://localhost:12111
export STRIPE_WEBHOOK_SECRET=whsec_e2e_secret
export SUPABASE_SECRET_KEY=service-key
# stripe-mock's sample subscription uses this price; treat it as Pro+.
export STRIPE_PRICE_PRO_PLUS=price_1PgafmB7WZ01zgkW6dKueIc5

npx next build > /dev/null
npx next start -p 3200 > /dev/null 2>&1 &
for _ in $(seq 1 30); do curl -s -o /dev/null http://localhost:3200/pricing && break; sleep 1; done

node tests/billing/sync.unit.cjs
node tests/billing/billing.e2e.cjs
node tests/billing/browser.e2e.cjs
node --experimental-strip-types --no-warnings tests/billing/site.e2e.mjs

# The phone app, through its web build (needs `npm install` in apps/mobile).
if [ -d apps/mobile/node_modules ]; then
  MOBILE_WEB_DIR="$(mktemp -d)/app"
  (cd apps/mobile && EXPO_PUBLIC_SUPABASE_URL="$NEXT_PUBLIC_SUPABASE_URL" EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY=anon-key \
    EXPO_PUBLIC_API_BASE_URL=http://localhost:3200 CI=1 npx expo export --platform web --output-dir "$MOBILE_WEB_DIR" > /dev/null)
  MOBILE_WEB_DIR="$MOBILE_WEB_DIR" node --experimental-strip-types --no-warnings tests/billing/mobile.e2e.cjs
else
  echo "skipped - phone app checks (run npm install in apps/mobile to include them)"
fi
