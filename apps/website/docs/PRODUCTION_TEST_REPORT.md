# Production test report (Phase 3)

**Date:** 12 December 2026. **Environment:** Linux cloud container plus GitHub's Windows runners (CI). **Branch:** `claude/desktop-app-1797098446` (PR #37).

## Automated (run, passing)

| Suite | Result |
| --- | --- |
| Website type check and ESLint | ✅ |
| Website unit tests: pricing sync, samples, release records, landing content, analytics allow-list | ✅ 23/23 |
| Website browser suite (`tests/e2e/run.sh`, Playwright + axe) | ✅ 15/15 site checks |
| Download flow with a test release record | ✅ 5/5: real download event, file name, SHA-256 match, thank-you steps with wizard screenshots, retry and help links, no second download on refresh, update feed matches |
| Publishing safeguards | ✅ A half-configured release fails the build. An unsigned release marked available fails the build. |
| Desktop app (Phase 2 suites, re-run for this phase) | ✅ Page tests 12/12 |
| Lighthouse | See [PERFORMANCE_REPORT.md](PERFORMANCE_REPORT.md) |

**What the browser suite covers:**
- every page, including the six landing pages: metadata, canonical URLs, sitemap, sharing image, CSP, WCAG 2.2 AA on desktop and phone, and no overflow from 320 px to 4K;
- internal links;
- the Product and Resources menus and the mobile menu with the keyboard;
- the playground;
- showcase search, filters and every sandboxed preview;
- download detection, with no fake installer or update feed;
- pricing matching the app and its checkout;
- reduced motion;
- readability without JavaScript;
- no console errors.

## Windows CI on PR #37

| Run | Result | Cause and fix |
| --- | --- | --- |
| 1 | ❌ | Node 20 can't run the TypeScript unit tests. Switched to Node 22. |
| 2 | ❌ | After the type check, page tests and **all Rust tests passed on Windows**, the page build loaded the repository root's Tailwind config. Fixed by giving the desktop pages their own (empty) PostCSS config. |
| 3 | ✅ Passed on GitHub's `windows-latest` machine (commit f846964): type check, page and Rust unit tests, MSVC build of BuildBrief and its setup wizard, silent install, check and uninstall. Signing steps skipped (no certificate yet). | Workflow run 49038775097 |

## Not done (needs a Windows PC, an account, credentials or the owner)

| Item | Blocked by |
| --- | --- |
| Customer journey on a clean Windows PC (website → download → install → sign in → create → export → update → uninstall) | No Windows machine here, and no approved signed release yet |
| Checkout and billing from the desktop app, end to end | A test account in Stripe test mode, plus owner approval |
| Real update installation | Two signed releases and the website's final domain |
| Authenticode and SmartScreen | Code-signing credentials |
| Real-visitor performance (INP) | A live deployment with Speed Insights |

The checklist for these is in `apps/desktop/docs/DESKTOP_TEST_REPORT.md`.
