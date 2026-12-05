# BuildBrief production readiness

_Prepared December 5, 2026, for the launch, trust, security and compliance update. Written for the owner (Lumine StarWorks) and for whoever gives legal advice._

**What this document is:** a record of what was built and tested, what's still open, and what needs your decision or a lawyer's review.

**What it isn't:** legal advice, a certification, or an independent audit. BuildBrief hasn't been certified or independently audited, and nothing here says it is legally compliant. The legal notes at the end were written from general knowledge. The official government websites couldn't be reached from the build environment, so none of those notes were checked against the official source.

Status labels used below:

- **Done**: built in this update, and an automated test for it ran and passed in this session.
- **Built**: built in this update, and checked by reading the code or the page, but no automated test covers it.
- **Your decision**: needs a choice only you can make (listed again in [Decisions for you](#decisions-for-you)).
- **Legal review**: worth confirming with a lawyer before you rely on it.

---

## The 20 launch items

| # | Item | Status | What's in place | What's still open |
|---|---|---|---|---|
| 1 | Privacy Policy | Built, Legal review | `/privacy`: who is responsible, what is collected (and what isn't), why, AI processing, each provider, processing outside Canada, cookies, retention, rights (download, correct, delete), how to complain (OPC, CAI or local authority), children, changes, contact. | Business address. A named person in charge of personal information (Quebec). Supabase project region. Legal review. |
| 2 | Terms of Service | Built, Your decision, Legal review | `/terms`: agreement with Lumine StarWorks, minimum age, accounts, acceptable use, you own what you make, AI limits, plans and billing (USD, taxes at checkout, currency conversion, auto-renewal, cancel anytime), availability, ending accounts, liability cap (3 months of payments), governing law, changes. | Governing law and province. The promise to give notice before removing a paid feature. Liability cap wording. Legal review. |
| 3 | Refund Policy | Built, Your decision | `/refunds`: what you pay, renewal, how to cancel, refunds (no partial-month refunds except where the law requires one), EU/UK 14-day withdrawal right, billing mistakes, how to ask. | **The refund rule is yours to confirm.** The page says what the app does today; change it if you want something more generous. |
| 4 | Cookie Policy | Done | `/cookies`: a table of every cookie and storage item BuildBrief uses (all essential), Stripe Checkout's own cookies, built-app previews, the mobile app. | Update it if you ever add analytics or ads. |
| 5 | Cookie consent | Done | BuildBrief uses **no optional cookies** today, so no banner appears. Anyone can still open **Cookie preferences** from the footer. The consent system (`lib/consent.ts`, `components/legal/CookieConsent.tsx`) shows a banner automatically, and blocks anything optional until someone agrees, as soon as an optional technology is added to `OPTIONAL_TECHNOLOGIES`. | None, while nothing optional is used. |
| 6 | Consent on forms | Done | Sign-up (website and phone app) has an unticked box: "I'm 16 or older, and I agree to the Terms of Service and Privacy Policy". The server refuses sign-ups without it (tested). What was agreed to is saved with the account: terms version, time and age confirmation. The new-project form says that ideas are sent to the AI. | None. |
| 7 | Data minimisation | Built | Name is optional. No date of birth, ID, phone number or address is collected. Age is a checkbox, not a birth date. Payment details stay with Stripe. Logs record error codes and event types, not emails, passwords, ideas or card details (checked by reading every log line). | Supabase keeps its own sign-in logs; see their retention settings. |
| 8 | Third-party audit | Built | Every service is named in the Privacy Policy with what it receives: Supabase, Vercel, Anthropic, Stripe, and Expo/Apple/Google for the phone app. Fonts are served from BuildBrief's own domain. There are no analytics, ad trackers or social widgets. | Signed data-processing terms with each provider (most are click-through; keep a copy). |
| 9 | No dark patterns | Built | Cancel any time from Settings → Plan & billing → Manage billing, in Stripe's portal. No pre-ticked boxes. No countdowns or fake scarcity. "Most popular" became "Recommended". Deleting an account is clearly labelled and asks you to type DELETE. | None. |
| 10 | No hidden fees | Built | Prices are shown as "$9.99 USD / month" and "$20 USD / month". Pricing explains auto-renewal, taxes at checkout, and that Stripe may show a converted local price. No setup fees. | **Stripe Tax:** decide whether to turn it on (see decisions). |
| 11 | Authentic reviews | Built | There are no reviews, testimonials, ratings or user counts anywhere. The sample blueprint and the "Bubble Pop" example are labelled as written by the BuildBrief team. | If you add reviews later, use only real ones, with permission. |
| 12 | Accurate claims | Built, Your decision | Marketing was checked against what the app does. The homepage screenshots had their app-store captions cropped off (one said "in about a minute", which isn't measured). "Built with the premium model" was removed from the Pro+ description in `scripts/stripe-setup.mjs`. The pricing card only mentions a more capable model when one is actually configured. Plan limits shown come from the same settings the server enforces. | **Your Stripe Dashboard** product description reads "The most popular plan of the app! Only $9.99." There's no data behind "most popular", and it shows on Checkout. Please change it (Product catalog → BuildBrief Pro → Edit). |
| 13 | Alt text | Done | Real screenshots have descriptive alt text. Decorative icons are hidden from screen readers. Icon-only buttons have labels. Automated accessibility checks (axe) found no missing text alternatives. | None. |
| 14 | Colour contrast | Done | Secondary text colour changed from #6d7280 (3.65 to 4.14:1, below the 4.5:1 minimum) to #80869a (4.84:1 or better). Button gradient changed so white text measures 4.71 to 5.14:1 (it was 3.68:1). Automated contrast checks pass on every page tested. | None. |
| 15 | Keyboard navigation | Done | "Skip to main content" link. A visible focus outline everywhere. Dialogs keep focus inside, close with Escape and return focus. The skip link and dialog behaviour were tested in the browser. | Testing with a real screen reader (VoiceOver, NVDA) hasn't been done. |
| 16 | Business information | Built, Your decision | Footer: "© 2026 Lumine StarWorks. All rights reserved. BuildBrief is a product of Lumine StarWorks." Support email: mangaartist335@gmail.com. An About page and a contact section. | **Business address** (and possibly a phone number), which several provinces' online-sales rules expect. A business registration number, if you have one. |
| 17 | Age and children | Built, Your decision | Minimum age 16, confirmed at sign-up and stated in the Terms and Privacy Policy. Under-13s are covered (COPPA), as is Quebec's under-14 parental-consent rule. 16 also matches the highest EU digital-consent age. | **Confirm 16** or choose another age after legal advice. It's set in `lib/site.ts` and `apps/mobile/src/lib/config.ts`. |
| 18 | Email unsubscribe | Built | BuildBrief sends no marketing email. The only emails are sign-in emails from Supabase (confirm your email, reset password) and Stripe receipts. Phone notifications can be switched off in the app's Settings. The Privacy Policy promises an unsubscribe link and asking first, if marketing emails ever start. | Supabase's default sign-in emails come from Supabase's sender. Set up your own sender name and SMTP (Supabase → Authentication → Emails) so people recognise them. |
| 19 | IP and licensing | Built | `THIRD_PARTY_NOTICES.md` lists every open-source package and licence (generated from the installed packages), fonts (Geist, OFL), icons (Lucide, ISC; Ionicons, MIT), sounds (made in-house) and images (BuildBrief's own). The Terms say users own what they make. That's consistent with Anthropic's Commercial Terms, which give customers ownership of outputs. | One package (`libvips`, LGPL, used by Next.js image processing on the server) is flagged for a quick legal look. Trademark search for "BuildBrief" and "Lumine StarWorks" (not done). |
| 20 | Data deletion and export | Done | **Download my data**: Settings → Your data (website) and Settings (phone app) give one JSON file with the account, profile, plan, every project and usage history. It goes through database rules, so it can only contain the requester's own data (tested). **Delete account**: cancels any paid plan in Stripe, then deletes everything (tested). | Stripe keeps payment records it is legally required to keep. The Privacy Policy says so. |

---

## Website and user experience (phases 2, 3 and 5)

- **Homepage:** a clear headline, real app screenshots, the free allowance up front ("5 blueprints and 5 app builds a day. No card needed."), a "Good to know" FAQ, and a footer with Product, Company and Legal links.
- **Sample blueprint** (`/sample`): a full example anyone can read before signing up, labelled as illustrative. A test checks that it matches the exact format the AI produces.
- **New pages:** About, Refund Policy and Cookie Policy. Support now has a Contact section and FAQs about AI and data.
- **Respecting people's time:**
  - Ideas typed into the new-project form are saved on the device and restored after a reload, with a "Start fresh" button. This had a bug that wiped the draft on a full reload; it was found by the new tests and fixed.
  - Limits are shown before people hit them.
  - Wait times are stated ("Usually takes a minute or two").
  - "Help & support" is in the app's sidebar.
- **AI transparency:** blueprints carry "Written by AI (Anthropic's Claude)… It can be wrong or incomplete". The app builder and new-project form say the AI is involved and what's sent to it. The Privacy Policy and Terms have AI sections. Anthropic's Commercial Terms (read in full this session) say Anthropic may not train models on customer content from its services, and that customers own outputs. **Not verified:** how long Anthropic's API keeps data by default (their privacy centre couldn't be reached), so the Privacy Policy says they "may keep it for a limited time as their terms allow".

---

## Security review (phase 4)

| Area | Finding and action | Evidence |
|---|---|---|
| Dependencies (website) | `npm audit` found critical and high advisories in Next.js 16.3.6. Upgraded to **16.4.6**, the patched release, chosen over the 3-day-old 16.5.0. Also updated zod 4.6.7 and eslint-config-next 16.4.6, and applied the non-breaking transitive fixes. | `npm audit`: **0 vulnerabilities** (production and all). |
| Dependencies (phone app) | A critical, Windows-only advisory in `cross-spawn` (build tooling) was fixed without changing any version in `package.json`. **5 moderate** advisories remain in Expo's build tools (`@expo/fingerprint` → `minimatch`, `@expo/ngrok` → `uuid`). They aren't part of the app people install. npm's only suggested fix is downgrading Expo, which would break the app, so they're left for a future Expo update. | `npm audit` in `apps/mobile`: 0 critical, 0 high, 5 moderate. |
| Security headers | Added a Content-Security-Policy (only BuildBrief's own scripts, and connections only to BuildBrief and Supabase), plus HSTS, X-Frame-Options DENY, nosniff, Referrer-Policy, Permissions-Policy and Cross-Origin-Opener-Policy. The `X-Powered-By` header is removed. Project pages also allow `eval`, so built apps such as calculators keep working; those apps run sandboxed with no network access. | Site tests: headers present, and no CSP violations on any page or in a built app. |
| Database access (RLS) | Users can only read and change their own rows. Subscriptions can only be written by the server. Anonymous visitors see nothing. Unknown plans are rejected. | `npm run test:db`: all RLS tests passed. |
| Payments webhook | The Stripe signature is checked on every event. Missing, forged, tampered and replayed events are rejected. The plan is always re-read from Stripe, so duplicate or out-of-order events can't give the wrong plan. Customer creation uses an idempotency key. | Billing tests (23) passed against stripe-mock. |
| Rate limiting | Added to checkout and billing portal (10 a minute), and to account deletion and data download (5 a minute). AI usage already had daily plan limits. This limiter lives in each server instance's memory, so it slows abuse but isn't a hard global cap. | Site tests: the 6th quick download gets 429. |
| Input limits | Idea up to 5,000 characters, target user up to 300, and display name trimmed to 80. | Validation code. |
| Open redirect | Sign-in redirects only accept paths on BuildBrief's own site (already in place from the previous release). | Code review. |
| Logs | No emails, passwords, tokens, ideas or card details are logged. Logs contain error codes, event types and internal IDs. | Every log statement reviewed. |
| Secrets | Server keys are never sent to browsers or the phone app. Keys that appeared in screenshots earlier were rotated. | Code review. `.env*` files aren't committed. |
| Not done | No penetration test or independent security audit. No Web Application Firewall rules. Vercel Firewall rate limiting is optional; it's in your Vercel dashboard. | |

---

## Accessibility review

- **Automated checks:** axe-core 4.13 with the WCAG 2.0/2.1 A and AA rules. Zero violations on these pages:
  - 13 public pages: home, pricing, sample, about, support, privacy, terms, refunds, cookies, sign in, sign up, forgot password, and the 404 page.
  - 4 signed-in pages: dashboard, settings, new project, and a project.
  - 2 dialogs: cookie preferences and the app builder.
- **Fixes in this update:**
  - Contrast (numbers in item 14).
  - Focus outlines.
  - Skip link and main landmarks.
  - Accessible dialogs: role, label, focus trap, Escape, focus return.
  - Labels on icon-only buttons (Restart, Download, Close, Menu).
  - `aria-current` in the sidebar.
  - Alerts announced to screen readers.
  - Reduced-motion support.
  - Required fields and agreement boxes properly labelled.
- **Not done:** testing with real screen readers, and an accessibility audit by a person. Automated tools catch only part of the problems.

---

## Tests run in this session

Every result below was actually run, and passed, on December 5, 2026, against a production build (`next build`).

| Suite | Command | Result |
|---|---|---|
| App checker, repair edits, sample blueprint format | `npm test` | 22 passed |
| Database security (RLS) on Postgres 16 | `npm run test:db` | All passed |
| Stripe sync unit tests | part of `npm run test:billing` | All passed |
| Billing end-to-end (stripe-mock + mock Supabase) | part of `npm run test:billing` | 23 passed |
| Browser: phone layouts, PWA install, offline | part of `npm run test:billing` | All passed |
| Browser: site-wide checks (new) | part of `npm run test:billing` (`tests/billing/site.e2e.mjs`) | 17 checks passed (an earlier 13-check version also passed 8 repeat runs in a row, to rule out timing problems) |
| Phone app walkthrough (new) | part of `npm run test:billing` (`tests/billing/mobile.e2e.cjs`, uses the app's web build at iPhone size) | 9 checks passed, no console errors |
| Lint and type check (website) | `npx eslint`, `npx tsc --noEmit` | Clean |
| Lint and type check (phone app) | in `apps/mobile`: `npx tsc --noEmit`, `npx eslint .` | Clean |
| Dependency audit | `npm audit` (website, phone app) | See security table |

**Payment test (by the owner, Stripe Sandbox):** a real test-mode checkout upgraded an account to Pro, shown as "until Jan 4, 2027". Stripe's webhook delivered successfully (200) after the keys were rotated. No live charges were made.

### Bugs the new tests and walkthroughs found (all fixed)

- **Draft lost on reload:** the new-project form's first, empty render erased the saved draft. Fixed, and covered by a test.
- **Dates and times differing between server and browser:**
  - "Updated 5 seconds ago" on project cards, and the renewal date in Settings for people outside UTC, could come out differently on the server and in the browser. That caused a React error in the console.
  - Fixed: project cards now say "just now" for the first minute, and the renewal date shows in the visitor's own time zone.
  - The signed-in tests now run as a visitor in Toronto. With the old code, this test fails every time.
- **Website on small phones:**
  - With a long project name, the dashboard, the project page and the app player became wider than the screen. On the smallest phones that pushed the player's Close button off the edge.
  - Long names now shorten with "…" or wrap, and every page fits a 320px-wide screen (tested).
- **Website sign-in:**
  - A wrong password also cleared the email box. The email now stays.
  - "Sign in" is visible in the phone header (from 360px wide), not only in the menu.
- **Website accessibility:** password-reset, settings and new-project error messages weren't announced to screen readers. Fixed.
- **Phone app:**
  - Home listed the same project twice.
  - Tapping the word "Create" under the + button did nothing.
  - The "Social Media Platform" template name was cut off (now "Social Media App").
  - The Blueprint tab didn't say it was written by AI.
  - In its browser preview, built apps showed "React Native WebView does not support this platform" and exports failed. They now play in a sandboxed player and download normally. Phones are unchanged.

### QA flows

| Flow | How it was checked |
|---|---|
| Browse public pages, links, phone layout | Automated (site + browser tests) |
| Sign up: agreement required, checked on the server | Automated |
| Sign up, sign in, sign out, password reset | Automated through the real forms, on the website and the phone app, against a stand-in for Supabase sign-in. **Not tested:** real emails arriving and the confirmation link (needs the real Supabase project). |
| Create project, draft saved and restored | Automated |
| Generate a blueprint with the AI | **Not tested in this session** (no Anthropic key in the test environment). Generation code is unchanged apart from input length limits. |
| View blueprint with AI label | Automated |
| Build, preview and play an app under the new security policy | Automated (preview with a test app) |
| Automatic app checks and repairs | Automated (`npm test`) |
| Upgrade through Stripe Checkout | Automated (stripe-mock) + owner's Sandbox test |
| Webhook updates the plan | Automated + owner's Sandbox test |
| Manage, switch or cancel in the portal | Automated (portal link). The cancel screen itself is Stripe's. |
| Daily plan limits | Automated |
| Download my data | Automated (website and phone app's web build) |
| Delete account (with paid plan cancelled) | Automated |
| Install as an app (PWA), offline screen | Automated |
| Phone app screens and flows | Automated walkthrough of the app's web build at iPhone size (light mode); dark mode and long names checked by screenshot. |
| Phone app on a real device | **Not tested in this session.** The phone-only parts (native player, share sheet, notifications, haptics) need a real device or simulator. |

---

## Environment variables

Names only. Never put the values in code, chat or screenshots.

**Website (Vercel):**

| Name | Secret? | Needed for |
|---|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | No | Everything |
| `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` | No (public by design) | Everything |
| `ANTHROPIC_API_KEY` | **Yes** | AI blueprints and app builds |
| `ANTHROPIC_MODEL` | No | Which Claude model to use |
| `ANTHROPIC_MODEL_PREMIUM` | No | Optional: a more capable model for Pro+ app builds. The pricing card only mentions it when this is set. |
| `NEXT_PUBLIC_SITE_URL` | No | Links back from Stripe |
| `STRIPE_SECRET_KEY` | **Yes** | Billing (test key until you go live) |
| `STRIPE_WEBHOOK_SECRET` | **Yes** | Verifying Stripe events |
| `STRIPE_PRICE_PRO`, `STRIPE_PRICE_PRO_PLUS` | No | Plan prices (optional if you used the setup script) |
| `STRIPE_PORTAL_CONFIGURATION` | No | Optional: a specific customer portal setup |
| `SUPABASE_SECRET_KEY` (or `SUPABASE_SERVICE_ROLE_KEY`) | **Yes** | Webhook and account deletion |
| `STRIPE_MOCK_URL` | No | **Tests only.** Never set it in Vercel. |

**Phone app (Expo):** `EXPO_PUBLIC_API_BASE_URL`, `EXPO_PUBLIC_SUPABASE_URL`, `EXPO_PUBLIC_SUPABASE_PUBLISHABLE_KEY`. All are public by design; no secrets go in the phone app.

---

## Decisions for you

None of these were decided for you. Where the app needed a placeholder, the cautious option was used and is noted.

1. **Minimum age.** Currently 16, a cautious default. Change it in `lib/site.ts` (`minimumAge`) and `apps/mobile/src/lib/config.ts` (`MINIMUM_AGE`).
2. **Refund rule.** Currently "no partial-month refunds except where the law requires one; cancelling stops the next renewal". Edit `/refunds` if you want something more generous, such as a first-payment refund window.
3. **Governing law and province.** The Terms currently say "the laws of the Canadian province where Lumine StarWorks is based". Set `governingLaw` in `lib/site.ts`.
4. **Business address** (and phone, if you want one). Set `businessAddress` in `lib/site.ts`. It's left empty because none was provided.
5. **Promise to warn before removing a paid feature** (in the Terms). Keep it, or reword it.
6. **Stripe product description:** replace "The most popular plan of the app! Only $9.99." with a plain description, for example "25 blueprints and 20 app builds a day."
7. **Stripe Tax:** turn it on if you need to collect sales tax, GST/HST or VAT. Ask an accountant whether you have to register.
8. **Stripe Checkout terms box:** Stripe can require people to accept your Terms at checkout (Settings → Checkout → "Require customers to accept your terms of service"). Optional, since sign-up already records agreement.
9. **Stripe receipts:** turn on "Successful payments" emails (Settings → Customer emails), so every renewal sends a receipt. Several auto-renewal laws expect one.
10. **EU/UK withdrawal waiver:** checkout doesn't ask EU/UK customers to waive their 14-day withdrawal right, so they keep it (the refund policy says so). Decide whether to keep it that way.
11. **Supabase sign-in emails:** set your own sender name and SMTP, and check the email text.
12. **Supabase project region:** look it up (Supabase → Project Settings → General). The Privacy Policy currently says providers' data centres may be outside your province or country, including in the United States.
13. **Person in charge of personal information** (Quebec Law 25): by default the person with the highest authority at Lumine StarWorks. Their title and contact details should be published. The Privacy Policy currently names Lumine StarWorks and the support email.
14. **Stripe live activation:** finish Stripe's account onboarding when you're ready. Stripe has its own eligibility requirements for the person activating the account; check them as part of onboarding. Then create live products and prices and a live webhook, and put the live keys in Vercel. Follow `docs/BILLING.md`. Nothing in this update enables live payments.
15. **Vercel Firewall** rate limiting: optional extra protection.

---

## For legal review

- Privacy Policy, Terms, Refund Policy and Cookie Policy: whole text.
- Minimum age (16), and how age is confirmed (self-declared checkbox).
- Liability cap (3 months of payments) and the warranty disclaimers, which some provinces and countries limit for consumers.
- Governing law and dispute wording.
- Auto-renewal disclosures and the cancellation flow.
- The `libvips` (LGPL-3.0) note in `THIRD_PARTY_NOTICES.md`.
- Ownership of AI outputs, and the promise in the Terms.
- Trademark clearance for "BuildBrief" and "Lumine StarWorks".

### Canada (not verified against official sources in this session)

- **PIPEDA (federal privacy law):**
  - Consent, purpose limits, safeguards and access requests (30 days to answer) are reflected in the Privacy Policy.
  - Still needed: a short internal privacy procedure, including who handles requests.
  - Also needed: a breach plan. Serious breaches must be reported to the Privacy Commissioner and to the people affected, and a record of every breach must be kept.
- **Quebec Law 25:**
  - A person in charge of personal information, with published contact details (decision 13).
  - A privacy impact assessment before personal information is sent outside Quebec. BuildBrief's providers are mainly in the US.
  - A confidentiality-incident register, and reporting serious incidents to the Commission d'accès à l'information.
  - Parental consent for under-14s. The age-16 minimum avoids this, if it's enforced.
  - Privacy-by-default settings. BuildBrief has no optional tracking, which helps.
- **CASL (anti-spam law):** BuildBrief sends no marketing email. Sign-in and receipt emails are generally treated differently from marketing, but confirm they're fine as set up, especially Supabase's default sender.
- **Competition Act (drip pricing and misleading claims):** advertised prices must include all mandatory fees except taxes. BuildBrief has no extra fees. Marketing claims were reviewed (items 11 and 12). The Stripe "most popular" wording is the open one.
- **Provincial consumer protection** (for example Ontario, Quebec, BC, Alberta): online-agreement rules usually require the business's name and address, a clear description, the total price and currency, and cancellation terms before purchase, and often a copy of the agreement afterwards. The business address is missing (decision 4). Stripe receipts help with the copy (decision 9).
- **Accessibility:** Ontario's AODA web requirements mainly apply to larger organisations. Check whether any apply to you.

### Other markets (not verified against official sources in this session)

- **United States:**
  - COPPA (under-13s) is avoided by the age-16 minimum.
  - Several states' automatic-renewal laws, and the federal ROSCA, expect clear disclosure before purchase, express consent, a receipt or acknowledgment, and easy online cancellation. The pricing page, Stripe Checkout, Stripe receipts (decision 9) and the portal cover these in principle.
  - Some state privacy laws apply only above certain size thresholds.
- **EU and UK:**
  - GDPR/UK GDPR: the legal bases are listed in the Privacy Policy.
  - Businesses outside the EU/UK that serve people there may need to appoint a representative.
  - Transfers to US providers need appropriate safeguards (the providers' data-processing terms).
  - Consumers have a 14-day withdrawal right for digital services (decision 10).
  - The EU AI Act has transparency duties for AI-generated content. BuildBrief labels AI output clearly.
  - The European Accessibility Act exempts micro-enterprises; check whether that applies.

---

## Where things are

- **Legal pages:**
  - `app/privacy`, `app/terms`, `app/refunds`, `app/cookies`, `app/about`.
  - Shared business details in `lib/site.ts`.
- **Consent:**
  - `lib/consent.ts`, `components/legal/CookieConsent.tsx`.
  - Sign-up: `components/auth/SignUpForm.tsx`, `app/auth/actions.ts`, `apps/mobile/app/(auth)/sign-up.tsx`.
- **Your data:**
  - `app/api/account/export/route.ts`, `components/settings/YourData.tsx`.
  - Phone app: `apps/mobile/app/(tabs)/settings.tsx`.
- **Security:** `next.config.ts` (headers), `lib/rate-limit.ts`, `lib/validation.ts`.
- **Tests:**
  - `scripts/test-app-checks.mjs`.
  - `supabase/tests/`.
  - `tests/billing/` (including the new `site.e2e.mjs`).
- **Licences:** `THIRD_PARTY_NOTICES.md`.
