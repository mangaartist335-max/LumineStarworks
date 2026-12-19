# Phase 3: what was built

Phase 3 joins the website (Phase 1) and the Windows app and release pipeline (Phase 2) into one customer journey: discover → try → download or open the web app → install → create.

## Audit: what's complete, partial or waiting

| Area | State | Notes |
| --- | --- | --- |
| Web app (sign-in, projects, blueprints, builds, Fix it, exports, billing) | ✅ Live | Unchanged in Phase 3 |
| Website pages, playground, showcase, pricing, docs, support | ✅ Built | Refined in Phase 3 (below) |
| Landing pages | ✅ New | `/create-apps`, `/create-websites`, `/create-games`, `/for-developers`, `/for-creators`, `/for-businesses` |
| Download center and thank-you page | ✅ Built | Waits for an approved release record (`WINDOWS_RELEASE_MANIFEST`) |
| Windows app and setup wizard | 🟡 Test builds only | Needs code signing, a real Windows test and owner approval |
| In-app updates | 🟡 Ready | Needs the website's final domain baked into a release build |
| Analytics | 🟡 Ready, off | Turn on with `NEXT_PUBLIC_ANALYTICS=vercel` plus Web Analytics in Vercel |
| Website deployment | 🟡 Ready | Needs its own Vercel project and a domain (owner) |
| Roadmap page | ⛔ Not published | No owner-approved roadmap items yet |
| Status page | ⛔ Not published | No monitoring service; nothing invented |
| First-run onboarding inside the app | ⛔ Unchanged | The web app already opens new accounts on the dashboard with "New Project"; a guided tour would be an app change (Phase 4 candidate) |

## Changes in Phase 3

**Navigation and footer**
- New **Product** menu: Features and the six landing pages. It uses the same accessible dropdown as Resources (arrow keys, Escape, focus return).
- The footer is now grouped as Product · Resources · Support · Company & legal.

**Homepage**
- The hero has the brief's message, checked against what the app does.
- The buttons are "Download BuildBrief", "Open Web App" and "Experience BuildBrief".
- Floating "Your idea → Blueprint → Playable app" cards sit beside the real product screens. They appear on large screens only, and stay still with reduced motion.
- Organization and SoftwareApplication structured data, with real prices and no ratings.

**Playground and showcase**
- New example: **Pebble & Pine**, an online shop with filters, a cart drawer, quantities, a free-shipping nudge and a clearly labelled demo checkout.
- New categories: Dashboards and Ecommerce.
- Showcase search and an empty state.

**Download**
- Release notes from the release record appear on `/download`.
- The section on installing shows the real setup wizard screens.
- `/download/thank-you` is now titled "Welcome to BuildBrief." with "Your next creation starts here." It has:
  - Open → Install → Create steps, each with a real wizard screenshot;
  - release details and system requirements;
  - retry, help, docs and browser links;
  - the checksum.
- It still never claims a download or install finished.

**Commercial**
- Six landing pages built from one template (`config/landing.ts`). Each has:
  - a live, playable example;
  - its own use cases and benefits;
  - real pricing;
  - an FAQ.
- Banned words (testimonials, ratings…) are checked in unit tests.

**Analytics**
- Privacy-conscious analytics: off by default, and an allow-list of events and properties. See [ANALYTICS_CONFIGURATION.md](ANALYTICS_CONFIGURATION.md).

**Docs and support**
- The guide is searchable, and has a new "BuildBrief for Windows" section that is honest that the app is in testing.
- The Support page has a search box that opens the guide.

**CI**
- The Windows workflow now uses Node 22. The first run on PR #37 failed because Node 20 can't run the TypeScript unit tests.

## Decisions
- **Release record.** We kept Phase 2's per-platform record (`release.json`) rather than the brief's multi-platform shape. It already carries every field the brief lists, and adding a platform means adding a second record and a second website variable. See [DOWNLOAD_INTEGRATION.md](DOWNLOAD_INTEGRATION.md).
- **Analytics.** Vercel Web Analytics is cookieless and lives on the existing Vercel account, so there's no new vendor. It's still off until the owner enables it.
- **Roadmap and status.** No `/roadmap` or status page until there's approved content or real monitoring.
