# Plans, payments and the installable app

BuildBrief has three plans, billed through Stripe:

| Plan | Price | Blueprints / 24h | App builds & fixes / 24h | Extras |
|---|---|---|---|---|
| Free | $0 | 5 | 5 | Same allowances as before billing existed |
| Pro | $9.99/month | 25 | 20 | |
| Pro+ | $20.00/month | 75 | 60 | Builds apps with `ANTHROPIC_MODEL_PREMIUM`, when set |

The numbers live in one place, [`lib/plans.ts`](../lib/plans.ts) (copied to
`apps/mobile/src/shared/plans.ts` for display). Change them there.

Until Stripe is configured, billing simply stays off: everyone is on Free,
the pricing page shows "Coming soon", and nothing else changes.

---

## Manual setup (about 15 minutes, all in test mode)

### 1. Run the database migration

Supabase → **SQL Editor** → paste and run
[`supabase/migrations/0006_subscriptions.sql`](../supabase/migrations/0006_subscriptions.sql).

It adds the `subscriptions` table (users can read only their own row and can
never write to it) and makes the old self-delete function refuse while a
paid plan is active.

### 2. Get your keys

| Variable | Where to find it | Notes |
|---|---|---|
| `STRIPE_SECRET_KEY` | Stripe Dashboard → turn on **Test mode** → Developers → API keys → Secret key (`sk_test_…`) | Server only. Never `NEXT_PUBLIC_`. |
| `SUPABASE_SECRET_KEY` | Supabase → Project Settings → API Keys → **Secret key** (`sb_secret_…`) or the legacy `service_role` key | Server only. Used only by the Stripe webhook and account deletion. |
| `STRIPE_WEBHOOK_SECRET` | Created in step 4 (`whsec_…`) | Server only. |
| `NEXT_PUBLIC_SITE_URL` | Your site's address, e.g. `https://buildbrief-beta.vercel.app` | Used for the Checkout and portal return links. |

### 3. Create the products, prices and customer portal

From the project folder:

```bash
STRIPE_SECRET_KEY=sk_test_... NEXT_PUBLIC_SITE_URL=https://your-site.vercel.app \
  npm run stripe:setup -- --webhook-url https://your-site.vercel.app/api/stripe/webhook
```

The script:
- creates **BuildBrief Pro** ($9.99/month) and **BuildBrief Pro+** ($20.00/month), with the lookup keys the app uses to find them;
- configures the customer portal so customers can switch between Pro and Pro+, update their card, see invoices and cancel at period end;
- with `--webhook-url`, creates the webhook endpoint and prints its signing secret (`STRIPE_WEBHOOK_SECRET`).

It's safe to run again, and it refuses live keys unless you add `--live`.

<details>
<summary>Prefer the Dashboard?</summary>

- Product catalog → add two products with monthly USD prices of $9.99 and $20.00.
  Either give the prices the lookup keys `buildbrief_pro_monthly` and
  `buildbrief_pro_plus_monthly`, or put the price IDs in `STRIPE_PRICE_PRO`
  and `STRIPE_PRICE_PRO_PLUS`. Adding metadata `plan` = `pro` / `pro_plus` to
  each price keeps plans correct even if you change prices later.
- Settings → Billing → Customer portal → allow switching between the two
  products, payment method updates, invoice history and cancellation.
- Developers → Webhooks → add an endpoint at `https://your-site/api/stripe/webhook`
  listening for `checkout.session.completed`, `checkout.session.async_payment_succeeded`
  and `customer.subscription.created/updated/deleted/paused/resumed`.
</details>

### 4. Add the variables to Vercel

Vercel → your project → Settings → Environment Variables. Add
`STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `SUPABASE_SECRET_KEY` and
`NEXT_PUBLIC_SITE_URL` (optional: `ANTHROPIC_MODEL_PREMIUM`), then redeploy.

### 5. Try it in test mode

1. Sign in, open **Pricing**, choose **Upgrade to Pro**.
2. On Stripe's checkout page use card `4242 4242 4242 4242`, any future date, any CVC and postcode.
3. You land on Settings → Plan & billing, which switches to **Pro** within a few seconds (once the webhook arrives).
4. **Manage billing** opens Stripe's portal: switch to Pro+, cancel, or update the card, and watch Settings follow.

More test cards: `4000 0000 0000 0341` (card attaches, later payments fail →
`past_due`, plan kept while Stripe retries), `4000 0025 0000 3155`
(3D Secure), `4000 0000 0000 9995` (declined).

To test webhooks locally, install the Stripe CLI and run
`stripe listen --forward-to localhost:3000/api/stripe/webhook`, then use the
`whsec_…` it prints as `STRIPE_WEBHOOK_SECRET`.

### 6. Before taking real money

- [ ] Finish Stripe account activation (business details, bank account).
- [ ] Re-run the setup script with your live key (`--live`), and put the live keys and the live webhook secret in Vercel.
- [ ] Have the [Terms](../app/terms/page.tsx) and [Privacy Policy](../app/privacy/page.tsx) reviewed for your business and location (they're plain-English starting points), and set a support email in `lib/site.ts`.
- [ ] Decide on sales tax / VAT (Stripe Tax can be switched on in the Dashboard).
- [ ] Optional: in Stripe → Settings → Public details, add your Terms and Privacy URLs so Checkout links to them.

---

## How it works

- **Checkout** (`POST /api/billing/checkout`): signed-in website users only
  (same-origin check against CSRF). Creates the Stripe customer once, then a
  subscription Checkout Session. Someone already paying is sent to the portal
  instead, so nobody ends up with two subscriptions.
- **Webhook** (`POST /api/stripe/webhook`): verifies the `Stripe-Signature`
  against the raw body (forged, tampered and replayed events are rejected),
  then re-reads the subscription from Stripe and copies plan, status, renewal
  date and cancellation into `subscriptions`. Out-of-order or retried events
  can't leave a stale plan; a cancelled duplicate can't downgrade a paid
  subscription; prices that aren't BuildBrief plans unlock nothing.
- **Portal** (`POST /api/billing/portal`): Stripe's hosted page for switching,
  cancelling, cards and invoices.
- **Permissions**: every AI request (new blueprint, regenerate, build, fix)
  looks up the plan on the server and applies that plan's 24-hour allowance.
  Paid features stay on for `active`, `trialing` and `past_due`
  (Stripe retrying a card); anything else is Free.
- **Account deletion** (website and app) cancels the subscription in Stripe
  first, then deletes the account.
- **Phone app**: shows the plan and today's usage but never offers purchases
  or links to them, so it stays within App Store guideline 3.1.3(f) and
  Google Play's rules for free companion apps. Plans bought on the website
  apply in the app automatically.

## Installable app (PWA)

The website installs like an app ("Install app" in the sidebar, or the
browser's Add to Home Screen): web app manifest with maskable icons and
shortcuts, a service worker (`public/sw.js`) that only caches static build
files and icons (never pages or account data), and a friendly offline screen.
The service worker registers in production builds only.

## Tests

| Command | What it checks |
|---|---|
| `npm test` | Built-app checker and repair edits |
| `npm run test:db` | Database security on a real Postgres: users can't read others' plans, can't grant themselves a plan, can't erase usage history; deletion rules (set `PGHOST`, `PGPORT`, `PGUSER`) |
| `npm run test:billing` | The production build against stripe-mock and a mock Supabase: webhook signature checks (missing, forged, tampered, replayed), plan syncing, Checkout, portal, CSRF and app-store guards, plan limits, account deletion, phone layouts, Chrome's installability check, service-worker caching and offline mode |
