# Phase 4 handoff: official public launch and marketing

Read first: [PHASE_3_IMPLEMENTATION.md](PHASE_3_IMPLEMENTATION.md), then `apps/desktop/docs/PHASE_2_HANDOFF.md`.

## Launch blockers (owner)

| # | Needed | Why | Doc |
| --- | --- | --- | --- |
| 1 | Create the website's Vercel project and pick a domain | The site isn't live yet. The domain is also baked into Windows updates. | [PRODUCTION_DEPLOYMENT.md](PRODUCTION_DEPLOYMENT.md) |
| 2 | A code-signing identity (Microsoft Artifact Signing or an OV certificate) | The website refuses to publish unsigned installers | `apps/desktop/docs/CODE_SIGNING_GUIDE.md` |
| 3 | Add the update-signing key to GitHub secrets | Signed in-app updates | `apps/desktop/docs/UPDATE_SYSTEM.md` |
| 4 | Test on a clean Windows PC with a real account | No Windows machine was available in Phases 2 and 3 | `apps/desktop/docs/DESKTOP_TEST_REPORT.md` |
| 5 | Approve the installer licence text (the current Terms of Service) | Only approved legal text can ship | `apps/desktop/docs/INSTALLER_DESIGN.md` |
| 6 | Decide on analytics, and update the privacy policy to mention it | Analytics stays off until you approve it | [ANALYTICS_CONFIGURATION.md](ANALYTICS_CONFIGURATION.md) |
| 7 | Subscription flow test in Stripe test mode, end to end, from the desktop app | Checkout opens in the browser from the app; you approve live charges | The web app's `docs/BILLING.md` |
| 8 | Merge PR #37 (website and desktop app) when CI is green | Ships the code to `main` | — |

## Suggested Phase 4 work

- **Launch:** publish the first signed Windows release ([RELEASE_PUBLICATION.md](RELEASE_PUBLICATION.md)), add a changelog entry, and turn on the download.
- **Marketing:**
  - match ads to the six landing pages;
  - use UTM-tagged links;
  - make per-page sharing images;
  - build each campaign's landing copy from `config/landing.ts`.
- **Real showcase:** replace or extend the illustrative examples with real projects people made, with their permission.
- **Roadmap page.** Publish only items the owner approves. The page would be a simple config-driven list (In development, Planned, Released).
- **Status page.** Only with real monitoring (for example Vercel's or a third-party uptime checker the owner chooses).
- **Server-side funnel events.** Export sign-ups, first projects and subscriptions from the app server or Stripe to the same analytics.
- **In-app onboarding.** A skippable first-project walkthrough in the web app ([CUSTOMER_ONBOARDING.md](CUSTOMER_ONBOARDING.md)).
- **Performance.** Keep the mobile showcase under 2.5 s LCP; see [PERFORMANCE_REPORT.md](PERFORMANCE_REPORT.md).

## Working agreements for Claude Code and Codex

- **Shared truth:**
  - `config/*.ts` for content, pricing and examples;
  - `lib/releases.ts` for release rules;
  - `apps/desktop/docs` for the Windows app.
- **One branch per agent and task.** Don't edit `lib/releases.ts`, `config/pricing.ts`, `next.config.ts` or the desktop `capabilities/` and `policy.rs` in two branches at once.
- **Before pushing:**
  - Website: `npm run typecheck && npm run lint && npm test && npm run build && npm run test:e2e`.
  - Desktop: see `apps/desktop/docs/PHASE_2_HANDOFF.md`.
- **Never** invent testimonials, numbers, ratings or features, and never show a download button without an approved, signed release.
