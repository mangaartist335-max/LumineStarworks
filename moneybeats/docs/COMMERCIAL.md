# MoneyBeats Commercial Revenue Engine and MoneyBeats Business (Phase 5)

Phase 5 builds the commercial side that will fund listener rewards:
businesses buy reviewed campaigns, the payments fund each campaign's
listener reward budget, and listeners take part from the new **Earn** tab.

**What's switched on today:** everything runs end to end in development,
with clearly labelled **sandbox** (test money) campaigns and Stripe in
**test mode**. **What stays off:** real-money campaigns, live payments,
partner activities and any wallet balance or payout. Accepted completions
are recorded as *reward commitments* (what a funded campaign owes). They
can't be withdrawn and the Wallet stays at **$0.00** until Phase 6.

Contents:

1. [How it fits together](#how-it-fits-together)
2. [MoneyBeats Business](#moneybeats-business)
3. [Roles and permissions](#roles-and-permissions)
4. [Campaigns](#campaigns)
5. [Pricing](#pricing)
6. [Payments (Stripe, test mode)](#payments-stripe-test-mode)
7. [Funding, reservations and refunds](#funding-reservations-and-refunds)
8. [Listener participation](#listener-participation)
9. [Partners (BitLabs, prepared)](#partners-bitlabs-prepared)
10. [Database and security](#database-and-security)
11. [Reporting](#reporting)
12. [Sandbox](#sandbox)
13. [Tests](#tests)
14. [Launch readiness](#launch-readiness)

---

## How it fits together

```
MoneyBeats Business (Next.js)      MoneyBeats app (Flutter)
  businesses, staff console          Earn tab, campaign activity
        |  public key only                |  public key only
        v                                 v
  Supabase: Postgres functions + Row Level Security  <----  Stripe webhooks
            Edge Functions (checkout, webhook,               BitLabs callbacks
            refunds, campaign audio, submissions)            (server to server)
```

Every financially meaningful decision (prices, payments, funding, slot
reservations, completion decisions, commitments) is made by trusted server
code: `SECURITY DEFINER` database functions, called directly or through Edge
Functions. Clients only ever hold the public key; Row Level Security and the
functions' own role checks decide what each person can do.

The services named in the Phase 5 brief, and where each one lives:

| Service | Implementation |
| --- | --- |
| CommercialRevenueService | `lib/services/commercial/campaign_services.dart` (app facade), `admin_commercial_report` (server) |
| CommercialPartnerRepository | `partner_conversions`, `private.partner_configs`, `admin_partner_overview` |
| CampaignService | app `CampaignService`; `business_save_campaign`, `business_submit_campaign`, lifecycle functions |
| CampaignFundingService | `create_campaign_order`, `process_payment_event`, `admin_verify_funding`, `private.recompute_campaign_budget` |
| CampaignEligibilityService | app pre-check `CampaignEligibilityService`; authoritative checks in `join_campaign` |
| CampaignParticipationService | app `CampaignParticipationService`; `join_campaign`, `withdraw_participation`, `submit_campaign_activity` |
| RevenueAllocationService | `private.quote_price` and versioned `private.pricing_policies` (50/50 default) |
| CommercialPaymentService | Edge Functions `business-checkout`, `stripe-webhook`, `finance-refund` (+ `_shared/stripe.ts`) |
| PartnerIntegrationService | app `PartnerIntegrationService` (inactive); Edge Function `bitlabs-callback`; `record_partner_conversion` |
| RevenueReportingService | `business_dashboard`, `business_report`, `business_feedback_summary`, `admin_commercial_report`, `admin_reconciliation` |

Commercial revenue, campaign funding, completion decisions and the (future)
wallet are kept apart: orders and budgets belong to campaigns, commitments
belong to participations, and no wallet or ledger table exists yet.

---

## MoneyBeats Business

A separate Next.js 16 + TypeScript app in [`moneybeats/business`](../business),
on the same Supabase project as the music app.

**Pages:** landing, sign-up (with email confirmation), sign-in, password reset,
organisation onboarding, dashboard, campaigns (list, builder with live server
quotes, detail with every lifecycle action), transactions and receipts,
reports (daily, weekly, monthly, per campaign, CSV export), team, settings
(organisation profile, business terms, two-step sign-in, password), pricing
(policy and an illustrative economics simulator), and the MoneyBeats admin
console.

| Dashboard | Campaign builder |
| --- | --- |
| ![Business dashboard](screenshots/phase5_business_dashboard.png) | ![Campaign builder](screenshots/phase5_business_builder.png) |

| Admin console | Pricing simulator |
| --- | --- |
| ![Admin campaign review](screenshots/phase5_business_admin.png) | ![Pricing and economics simulator](screenshots/phase5_business_pricing.png) |

**Run it locally:**

```bash
cd moneybeats
supabase start                      # local stack (Docker)
./tool/backend_test.sh              # optional: all backend tests
cd business
cp .env.example .env.local          # then put the local URL and PUBLISHABLE_KEY from `supabase status`
npm install && npm run dev          # http://127.0.0.1:3100
```

For card checkout locally, serve the functions with Stripe test settings
(see [Payments](#payments-stripe-test-mode)); sandbox organisations work
without any payment provider.

**Deploy it (project owner):** create a separate Vercel project with
*Root Directory* `moneybeats/business`, framework Next.js, and set
`NEXT_PUBLIC_SUPABASE_URL` and `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` (the
**public** key). The app refuses to start with a secret or service-role key.
Add the site's URL (with `/**`) to the Supabase project's Auth redirect URLs.
Until it has a backend, it shows an "Almost ready" page instead of failing.

---

## Roles and permissions

| Role | Where it comes from | Can |
| --- | --- | --- |
| Listener | any signed-in account | join campaigns, submit, see own participations and commitments |
| Business owner | creating an organisation, or an owner's invitation | everything in their organisation: team, terms, campaigns, payments, reports, activity log |
| Business manager | invitation | campaigns, payments, reports |
| Business analyst | invitation | read campaigns, reports and transactions |
| Campaign reviewer | granted by a MoneyBeats administrator | review businesses, campaigns and flagged submissions |
| Finance administrator | granted by an administrator | verify funding, refunds, reconciliation, pricing policies, partner settlements |
| MoneyBeats administrator | bootstrapped once, then granted by administrators | everything above, plus staff roles, switches, partners |

- Organisation roles live in `organization_members`, written only by
  database functions. Invitations are one-time codes (only a hash is
  stored) that only work for the invited, confirmed email.
- Staff roles live in `private.platform_roles` (not reachable from the Data
  API). Nobody can grant themselves a role, and administrators can't grant
  roles to themselves either.
- **Staff tools need a second sign-in factor** (TOTP, `aal2`) while the
  `admin_mfa_required` switch is on (the default). Reviewers can't review
  their own organisation's work.
- Organisation data is isolated by Row Level Security: members only reach
  their own organisation's campaigns, orders and budgets. Businesses never
  see who took part; they get aggregates only.
- Every commercial action is written to the append-only
  `private.commercial_audit_events`. Owners see their organisation's log
  (staff shown as "MoneyBeats staff"); staff see everything.

**Bootstrapping the first administrator** (once per project, from the
Supabase SQL editor, after that person has a confirmed account):

```sql
select private.bootstrap_platform_admin('owner@your-domain.example');
```

It refuses if an administrator already exists. Everyone else is granted
from the admin console (Staff roles).

---

## Campaigns

**Types:** sponsored personal listening (listeners play their own music; no
files are uploaded), artist discovery (an authorised track, uploaded by the
business and fingerprinted by the server), audio evaluation (two Audio
Studio settings compared on the listener's own songs), and commercial
research (questions, optionally with a listening session). Partner
activities are prepared but can't be sold yet.

**Fields** (`public.commercial_campaigns`): type, name, description,
commercial objective, countries, minimum age (18+), start and end, maximum
participants, reward per accepted completion, currency, total price, listener
reward budget, MoneyBeats service fee, processing fee, listening
requirements (completion %, minimum listening seconds, permitted speeds,
replay policy, estimated minutes), feedback questions, consent (what's
collected, why, who receives results, retention), status, pricing policy
version and campaign policy version. Prices are computed by the server on
every save.

**Lifecycle** (validated by the database, with history in
`campaign_state_history`):

```
draft -> submitted_for_review -> approved -> awaiting_funding -> funding_received -> scheduled/active
           |  (changes requested: back to draft)                                     active <-> paused
           '-> cancelled (rejected)                       active -> completed | expired | cancelled -> archived
```

**Going live** needs an approved organisation, approved campaign content,
the current business terms accepted, verified funding covering every
remaining participant, and, for real-money campaigns, the
`production_campaigns` switch, which itself refuses while the terms are a
draft or outside a production deployment. Once reviewed, a campaign's
terms (price, reward, participants, requirements, consent) are locked by
a trigger.

---

## Pricing

Pricing comes from the active, versioned `private.pricing_policies` row.
Version 1 (a development default, to be validated commercially):

- listener allocation **50%** of the subtotal (`listener_allocation_bps = 5000`)
- rewards from $1.00 to $100.00 per completion, suggested **$5.00, $7.50, $10.00**
- 1 to 100,000 participants, ages 18+, up to 180 days, USD
- card processing fees absorbed by MoneyBeats (processing pass-through is
  configurable but zero)

```
listener budget = reward × participants
service fee     = ceil(budget × (10000 − bps) / bps)
total price     = budget + service fee (+ processing, if configured)

100 × $10.00 → $1,000.00 listener budget + $1,000.00 service = $2,000.00
```

Integer cents throughout. A campaign keeps the policy version it was priced
under; finance publishes new versions from the admin console (versions
can't be edited). Every quote shows the disclosure: prices exclude taxes
(added at checkout where they apply), processing fees are paid from the
service allocation, and extra research delivery is quoted separately. The
**pricing simulator** in MoneyBeats Business is an illustrative planning
tool and says so.

---

## Payments (Stripe, test mode)

Stripe is prepared as the payment processor, **in test mode only**, and
depends on Stripe approving MoneyBeats' business model. Campaign payments
are purchases of commercial campaign services: no deposits, stored value or
transfers between users exist.

**Flow:** `business-checkout` asks the database to create (or reuse) the
order at the server price, creates a Stripe customer for the organisation
and a hosted Checkout session for exactly that amount (idempotency keys on
both), and returns the Checkout URL. Card details only ever reach Stripe.

**Webhooks** (`stripe-webhook`, no user JWT: Stripe is authenticated by its
signature):

- The `Stripe-Signature` header is verified against the **raw body** with
  HMAC-SHA256 (`t=<time>,v1=<hex>`, any matching `v1`, 5-minute tolerance),
  exactly as Stripe's official libraries do (a test vector from the official
  library is in the unit tests).
- Events from the wrong mode are refused. Checkout events are **re-checked
  with Stripe's API** (session, payment intent, charge, balance transaction)
  before anything is recorded, so an event body alone never marks an order
  paid; the balance transaction gives the settlement date and Stripe's fee.
- `process_payment_event` records each event id once (duplicates return
  `duplicate`), matches it to the server-created order, validates amount and
  currency, and applies payment, refund and dispute facts as cumulative
  values that only move forward, so events can arrive in any order.
- Unmatched or rejected events are kept for finance to review. Database or
  provider failures return 5xx so Stripe retries.

Handled events: `checkout.session.completed`,
`checkout.session.async_payment_succeeded`,
`checkout.session.async_payment_failed`, `checkout.session.expired`,
`charge.refunded`, `charge.dispute.created`, `charge.dispute.updated`,
`charge.dispute.closed`, `charge.dispute.funds_withdrawn`,
`charge.dispute.funds_reinstated`.

**Setting up Stripe (project owner, test mode):**

1. Create a Stripe account and stay in **Test mode**.
2. Copy the test secret key (`sk_test_...`) from Developers → API keys.
3. Add a webhook endpoint in Developers → Webhooks:
   `https://<project-ref>.supabase.co/functions/v1/stripe-webhook`, with the
   events listed above. Copy its signing secret (`whsec_...`).
4. Store the secrets on the Supabase project (never in Git, the apps or docs):
   ```bash
   supabase secrets set STRIPE_SECRET_KEY=<test secret key> \
     STRIPE_WEBHOOK_SECRET=<webhook signing secret> \
     BUSINESS_SITE_URL=https://<your MoneyBeats Business domain>
   ```
5. Deploy the functions: `supabase functions deploy` (the config already
   sets `verify_jwt = false` for them; they verify callers themselves).
6. To test locally, `stripe listen --forward-to http://127.0.0.1:54321/functions/v1/stripe-webhook`
   prints a local signing secret to use in a local env file passed to
   `supabase functions serve --env-file`.

Live mode needs live keys **and** the `stripe_live_mode` switch, which only
an administrator can turn on, only in production, only with final terms.
A live key is refused while the switch is off.

---

## Funding, reservations and refunds

Each campaign has a `campaign_budgets` row, always recomputed from its
orders inside one locked transaction, and an append-only
`campaign_budget_records` history.

- **Confirmed payment** (provider says paid, confirmed with the API) →
  *unsettled*. It funds nothing yet.
- **Funding verification** (finance, in the admin console) once the funds
  have settled (Stripe's settlement date has passed, or finance confirms
  they checked the dashboard) → the listener share becomes the **reward
  pool**, the rest the **service allocation**.
- **Reservations:** joining reserves one funded slot. The budget row is
  locked, so concurrent joins can never exceed the participant count or the
  pool; a CHECK constraint enforces capacity and a trigger refuses any new
  obligation beyond the usable pool. Reservations expire (2 hours, versioned
  campaign policy) and are released automatically (pg_cron every 5 minutes,
  or the `commercial-maintenance` function).
- **Commitments:** an accepted completion turns its reservation into a
  reward commitment (no new money needed). When every slot is committed
  the campaign completes.
- **Refunds** (`finance-refund`, finance only, MFA) go through Stripe with
  the request id as idempotency key and only count when Stripe's
  `charge.refunded` arrives. **Disputes** hold their listener share; won
  disputes release it, lost ones remove it.
- If a refund or dispute leaves the pool smaller than what's reserved and
  committed, the campaign **pauses** automatically for finance to resolve.
- Cancelling a campaign releases open reservations; accepted commitments
  stay; unused budget is refundable.

---

## Listener participation

The Earn tab lists only campaigns that are active, inside their dates,
funded and with a place left (plus ones you're already in). Filters:
Personal Music, Artist Discovery, Audio Research, Sponsored Sessions and
Optional Activities.

| Earn | Campaign | Completed | Wallet |
| --- | --- | --- | --- |
| ![Earn](screenshots/phase5_earn_list.png) | ![Campaign](screenshots/phase5_earn_campaign.png) | ![Completed](screenshots/phase5_earn_completed.png) | ![Wallet](screenshots/phase5_earn_wallet.png) |

1. **Join:** the app shows the sponsor, reward, requirements, eligibility and
   the consent (purpose, exactly what's collected, who receives results,
   retention). The listener confirms age and country. `join_campaign`
   checks eligibility, consent version and capacity, then reserves a slot.
2. **Do the activity:** play your own song, download and play the artist's
   track (checked against the server fingerprint), or switch between the
   two Audio Studio versions. The Listening Intelligence Engine records the
   listen as usual.
3. **Submit:** the app picks a finished listen recorded since joining (the
   listener can choose), plus the answers. `campaign-submit` validates the
   shape; `submit_campaign_activity` stores the summary, runs the Phase 3/4
   assessment and the campaign's rules (completion, minimum listening,
   speeds, track fingerprint, timing, one listen per completion), and
   records `accepted`, `rejected` (with reasons; retries while reserved if
   allowed) or `needs_review` (a reviewer decides).

Playback data comes from the listener's device and is treated as untrusted.
Meeting the requirements shows the activity was consistent; it **can't
prove a person was paying attention**, which the app and the business
reports say plainly. No camera, microphone or biometric monitoring is used.
No music files or file paths are uploaded. Guest history can't be
submitted (only listens recorded while signed in, after joining).

**Phase 6 hooks** (inactive): `RewardLedgerService`, `WalletBalanceService`,
`RewardSettlementService` and the existing `RewardAuthorizationService` and
`PayoutService`. Commitments carry `withdrawable = false`, enforced by a
CHECK constraint.

---

## Partners (BitLabs, prepared)

Optional partner activities (surveys and offers) are prepared and **off**.
Conversions are only ever recorded from verified server-to-server callbacks,
never from a client SDK, and create **no listener rewards** in Phase 5.
Rewarded advertising (for example Google AdMob rewarded ads) is excluded
from anything cash-convertible.

- Partners see a random id per person (`mb_...`), never the account id or
  email.
- `bitlabs-callback` checks the signature, records each transaction once,
  moves status forward only (pending → confirmed → reversed; reconciliations
  reverse), and keeps the publisher revenue for reconciliation with the
  provider's settlements (recorded by finance).

**Important:** BitLabs' developer documentation couldn't be reached from the
build environment, so the signature check follows BitLabs' published scheme
as recalled (HMAC-SHA1 of the full callback URL without its `hash`
parameter, keyed with the app secret). **Verify it against the current
BitLabs documentation before enabling.**

**Before enabling (project owner):**

1. Confirm BitLabs' current publisher terms allow MoneyBeats' model, and
   review app store rules for offer walls.
2. Get an approved publisher account.
3. In the BitLabs dashboard, set the callback URL (adjust placeholder names
   to BitLabs' current ones):
   `https://<project-ref>.supabase.co/functions/v1/bitlabs-callback?uid=[%USER:ID%]&tx=[%TX%]&type=[%TYPE%]&raw=[%RAW%]&offer=[%OFFER:ID%]`
4. `supabase secrets set BITLABS_APP_SECRET=<app secret> BITLABS_CALLBACK_URL=https://<project-ref>.supabase.co/functions/v1/bitlabs-callback`
5. In the admin console: Partners → mark terms verified and enable, then
   Switches → `partner_bitlabs` on.

---

## Database and security

Migrations (in order, all in `supabase/migrations/`):

| Migration | Contents |
| --- | --- |
| `20261129130000_commercial_accounts.sql` | deployment marker, switches, errors, audit trail, staff roles, organisations, members, invitations, business terms, agreements |
| `20261129130100_commercial_campaigns.sql` | pricing and campaign policies, quotes, campaigns, lifecycle and history, review, campaign audio bucket |
| `20261129130200_commercial_funding.sql` | orders, payment events, disputes, billing customers, refunds, budgets and budget records, funding verification, sandbox payments, reconciliation |
| `20261129130300_commercial_participation.sql` | participations, submissions, reward commitments, shared listening storage, joining, submissions, reviews, maintenance (pg_cron) |
| `20261129130400_commercial_partners_reports.sql` | partner configs, identities, conversions, settlements, business and staff reports, dev sandbox approval |

Security in short:

- Row Level Security on every public table; `anon` has no privileges;
  signed-in users can only **read** commercial tables (writes go through
  checked functions); internal financial records (payment events,
  disputes, refunds, billing customers, staff roles, audit) are in
  `private`, which the Data API doesn't expose.
- Server-only functions (orders, payment events, submissions, partner
  conversions, maintenance) are executable only by the service role.
- Integer minor units and explicit currencies everywhere; append-only
  audit, budget records and state history; unique provider and conversion
  references; monotonic payment facts; locked campaign terms after review;
  capacity and overspending prevented by the database itself.
- Every function sets `search_path = ''`. `supabase db advisors` (security
  and performance) reports no issues, and `supabase db lint` reports none.
- Rate limits on registration, invitations, campaign saves, joining,
  checkout, submissions, assets and refunds.

---

## Reporting

- **Business dashboard and reports** use recorded data only: campaign
  purchases, total paid, verified funding, unsettled payments, allocated
  reward funding, available funding, reserved and committed rewards, active
  campaigns, completed activities, approved completions, completion rate,
  refunds, disputes and the MoneyBeats service allocation. Daily, weekly and
  monthly buckets, per campaign, CSV export (spreadsheet formulas
  neutralised). Feedback is aggregated; free-text answers appear only once
  five people have answered.
- **Staff commercial report** separates gross payments, verified funding,
  refunds, disputes, reward allocation, committed rewards, service
  allocation and provider fees. Operating expenses aren't recorded here, so
  it never claims a profit figure.
- Sandbox figures are always reported separately and labelled.

---

## Sandbox

- `private.deployment_settings.environment` defaults to **production** (the
  strictest). Local development sets `development` in `supabase/seed.sql`
  (which `supabase db push` never runs); staging projects run
  `update private.deployment_settings set environment = 'staging';` once.
- In development and staging, a business can create a **sandbox
  organisation** (approved at once). Its campaigns are sandbox campaigns,
  funded only by sandbox test payments (verified automatically), labelled
  "Test campaign" in the app and "Sandbox · test money" in MoneyBeats
  Business.
- Sandbox funding can't pay for a real campaign, sandbox commitments are
  marked sandbox and never withdrawable, sandbox money is reported apart
  from real revenue, and in a production database sandbox campaigns can't
  be created, listed, joined or paid.
- `dev_approve_sandbox_campaign` (service role, development only) approves
  sandbox campaigns for seed scripts and tests. The browser tests create
  the $5.00 listening, $7.50 artist discovery and $10.00 evaluation/research
  examples with synthetic participants.

---

## Tests

| Suite | Command | Result |
| --- | --- | --- |
| Database (pgTAP), Phase 4 + 5 | `supabase test db` | 242 passed |
| Edge Function unit tests | `deno test --config supabase/functions/deno.json supabase/functions/tests/` | 22 passed |
| End-to-end against the local stack (Stripe stand-in, concurrency, BitLabs) | `./tool/backend_test.sh` | 13 passed (10 commercial steps) |
| App against the local backend | `./tool/cloud_app_test.sh` | 7 passed |
| Flutter unit and widget tests | `flutter test test/unit test/widget` | 183 passed |
| Earn in the browser (web build, local stack) | `node tool/web_earn_e2e.js` | 14 checks passed |
| MoneyBeats Business unit tests | `cd business && npm test` | 8 passed |
| MoneyBeats Business in the browser | `cd business && npm run build && node scripts/e2e.cjs` | 28 checks passed |

Covered: business registration, organisation permissions and isolation,
self-granting refused, MFA for staff, campaign creation, validation, review
and locked terms, pricing and versioning, payment verification, invalid and
old webhook signatures, duplicate and out-of-order events, wrong mode,
currency and amount checks, refunds and disputes, funding verification,
budget reservations, 15 concurrent joins for 5 slots, expiry, eligibility,
listening association, feedback validation, flagged review, partner
callbacks and reconciliation, cross-account access, Row Level Security,
sandbox isolation (including production), budget consistency after account
deletion, and that nothing creates a withdrawable balance.

---

## Launch readiness

Real-money campaigns stay off until every item below is done and recorded.
Nothing here claims a partnership, a payment account or commercial validation
exists.

**Business and legal**

- [ ] Registered business entity and the legal requirements for running paid
      research and sponsored listening in each launch country
- [ ] Final MoneyBeats Business terms (legal review), published as a new
      `private.business_terms` version (the draft blocks real campaigns)
- [ ] Privacy policy and campaign consent wording reviewed (what's collected,
      who receives results, retention, research use)
- [ ] Tax and reporting obligations (sales tax/VAT on campaign purchases;
      future obligations for listener rewards and payouts)
- [ ] Participant age eligibility approach (18+ self-confirmation today) and
      any stronger checks the law requires

**Payments**

- [ ] Stripe account approved for this business model (purchases of
      commercial campaign services; no user deposits or transfers)
- [ ] Live keys stored as Supabase secrets, live webhook endpoint created,
      `stripe_live_mode` turned on in production by an administrator
- [ ] Settlement and operating reserve procedures (when funding is verified,
      how refunds and disputes are covered)

**Commercial**

- [ ] Signed commercial partner agreements (none exist yet)
- [ ] Campaign pricing validated (the 50/50 allocation and $5–$10 examples
      are development defaults)
- [ ] Sustainable reward economics reviewed against real costs (processing,
      support, review, infrastructure)
- [ ] Music licensing and distribution permissions for artist discovery
      audio (rights confirmation and documentation review process)

**Platforms and partners**

- [ ] App Store and Google Play policy review for earning features, research
      participation and partner offers
- [ ] BitLabs (or other partner) terms, approval and signature scheme
      verified before enabling

**Operations**

- [ ] Hosted staging and production projects (`environment` set), Stripe test
      mode on staging, first administrator bootstrapped, staff with MFA
- [ ] MoneyBeats Business deployed as its own Vercel project
- [ ] Monitoring of unmatched payment events, reconciliation mismatches and
      paused campaigns
- [ ] Then: an administrator turns on `production_campaigns` (production
      only, final terms only), with the approvals noted in the audit log

**Phase 6 (not part of Phase 5):** a reward ledger, wallet balances,
settlement of commitments and payouts, with their own legal and provider
review.
