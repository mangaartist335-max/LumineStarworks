# BuildBrief website: development handoff

This is the handoff for whoever picks up the website next, whether that's OpenAI Codex, Claude Code or a person. It covers what was built in Phase 1, how it fits together, what's left, and the plan for the Windows desktop app. For commands and setup, see [`README.md`](README.md).

**Status (12 December 2026):** Phase 1 is done and every check passes (details below). The site isn't deployed yet: it needs its own Vercel project (see README → Deploy on Vercel).

---

## 1. Architecture

```
┌──────────────────────────────┐        links only        ┌─────────────────────────────────┐
│  apps/website (this project) │ ───────────────────────▶ │  BuildBrief app (repo root)      │
│  Static marketing + download │   sign up / sign in /    │  buildbrief-beta.vercel.app      │
│  No database, no auth, no    │   new project / checkout │  Next.js + Supabase + Stripe +   │
│  secrets, no server actions  │   legal pages            │  Anthropic (unchanged)           │
└──────────────────────────────┘                          └─────────────────────────────────┘
              │
              └── (later) installer file on Vercel Blob or another HTTPS host
```

- **Separate project.** It has its own `package.json` and lockfile, and `next.config.ts` pins `turbopack.root` and `outputFileTracingRoot` to this folder, so the root app's `proxy.ts` is never picked up. The root project's `tsconfig.json` and ESLint config already skip `apps/`.
- **Static pages.** All 16 routes are pre-rendered at build time. There is no runtime server logic. Release metadata comes from environment variables at build time.
- **One place for each kind of setting.** All URLs, prices, platforms, examples, FAQs and release data live in `config/` and `lib/releases.ts`. Components never hard-code them.
- **Release logic is kept apart from visuals:**
  - `lib/releases.ts` (server only, zod) validates the release.
  - `lib/release-info.ts` (safe in the browser) holds the types and formatting.
  - `config/platforms.ts` turns them into what each platform offers.
  - `components/DownloadCenter.tsx` only displays the result.

### Directory map

```
app/                 routes, metadata (sitemap.ts, robots.ts, opengraph-image.tsx), globals.css (design tokens)
components/          Navbar, HeroSection, AnimatedBackground, ProductPreview, InteractivePlayground,
                     FeatureShowcase, FixItDemo, ProjectGallery, AppPlayer, WorkflowSection,
                     DownloadCenter, PlatformAvailability, PricingTable, FAQSection, FinalCTA,
                     PageHero, Footer, Logo, Providers
components/ui/       Button / ButtonLink / SmartLink, Section / SectionHeading / Eyebrow / Container
components/motion/   Reveal and Stagger (scroll reveals that never hide server-rendered content)
config/              site, pricing, platforms, examples, faq, changelog
lib/                 releases (zod), release-info (client-safe), platform (OS detection), cn
public/samples/      8 self-contained example apps (HTML, no external requests)
public/showcase/     gallery thumbnails captured from those samples
public/screens/      real BuildBrief screenshots (desktop + phone), WebP
tests/unit/          node:test: release validation, platform detection, content and pricing sync
tests/e2e/           Playwright + axe browser suite and its runner (run.sh)
```

### Design system

The tokens are in `app/globals.css` under `@theme inline`. The palette is the BuildBrief blue and violet from the brief, which matches the app's existing brand:

| Token | Value | Use |
| --- | --- | --- |
| `midnight` | `#0B0B10` | page background |
| `navy` | `#101321` | raised surfaces |
| `electric` / `electric-strong` | `#5579EF` / `#4462DB` | accents / button fills (the strong shade passes AA contrast with white text) |
| `violet` / `violet-strong` | `#8D5CF3` / `#7444E3` | gradient partner / button fills |
| `lavender` | `#A99AF8` | eyebrows, highlights |
| `silver` | `#A0A0B8` | secondary text |
| `success` | `#35C995` | positive states |

- **Type:** Geist and Geist Mono through `next/font` (self-hosted, no outside requests). Headlines are large and tight; metadata uses mono.
- **Effects:** use these sparingly. `.glass`, `.glow-border`, `.text-brand-gradient`, `.bg-dots`.
- **Motion:**
  - `MotionConfig reducedMotion="user"` covers React animations.
  - CSS keyframes run only under `prefers-reduced-motion: no-preference`.
  - The hero entrance is pure CSS (`.hero-rise`), so it works before JavaScript loads.
  - The cursor spotlight only turns on for fine-pointer (mouse) devices.

---

## 2. What's implemented

| Area | Details |
| --- | --- |
| **Navigation** | <ul><li>Sticky header whose background changes as you scroll.</li><li>Animated active pill.</li><li>Resources dropdown: arrow keys, Escape and outside click.</li><li>Mobile drawer: focus trap, Escape and scroll lock.</li><li>Skip link.</li><li>Download and Open App buttons.</li></ul> |
| **Hero** | <ul><li>Brief's headline, tagline and three actions.</li><li>Animated SVG light waves, stars and glow.</li><li>Product preview cycles through the real Describe, Plan and Play screenshots. It pauses on hover or focus and stays still with reduced motion.</li><li>Lumine StarWorks attribution.</li></ul> |
| **Playground** | <ul><li>Describe → Plan → Play with 6 predefined examples: productivity, fitness, arcade, portfolio, business, creative.</li><li>An editable prompt.</li><li>The blueprint view has sequential reveals and expandable screens.</li><li>Play runs a real sample app in a sandboxed iframe, with phone and desktop views and restart.</li><li>If a visitor edits the idea, an honest note says the demo uses predefined examples and links to the real app.</li><li>No account needed.</li></ul> |
| **Features** | <ul><li>Bento and split layouts using real screenshots.</li><li>A "Good to know" note states what BuildBrief doesn't do yet (for example, no built-in code editor).</li></ul> |
| **Showcase** | <ul><li>8 illustrative example projects.</li><li>Category filters: Applications, Games, Websites, Productivity, Creative, Experiments.</li><li>Native `<dialog>` previews that return focus.</li><li>Every item is labelled as an example.</li></ul> |
| **How it works** | <ul><li>Vertical tablist with arrow, Home and End keys.</li><li>Works with touch and reduced motion.</li></ul> |
| **Download center** | <ul><li>Detects the OS (including iPadOS) and lets you pick a platform by hand.</li><li>`?platform=` deep links.</li><li>Full release details: version, date, size, OS, architecture, format, SHA-256 with a copy button, signing status, notes.</li><li>After a click: install steps, retry, help and a continue-in-browser link. It doesn't fake progress.</li><li>Browser install steps for each platform.</li><li>"Coming soon" states that offer no fake button.</li></ul> |
| **Pricing** | <ul><li>Free $0, Pro $9.99, Pro+ $20 with limits from the app. A unit test fails if they drift from `lib/plans.ts`.</li><li>Comparison table and FAQ.</li><li>Every buy button goes to the app's own pricing and checkout.</li></ul> |
| **Docs, changelog, support** | <ul><li>Getting-started guide.</li><li>Release notes from the real git history.</li><li>Help and installation FAQs.</li><li>Contact email.</li></ul> |
| **Legal** | <ul><li>`/privacy`, `/terms`, `/refunds` and `/cookies` redirect (non-permanently) to the app's reviewed pages, so there's one copy to maintain.</li></ul> |
| **SEO** | <ul><li>Titles, descriptions, canonical URLs, Open Graph and Twitter tags on every page.</li><li>Generated OG image.</li><li>Sitemap.</li><li>`robots.txt`, which hides `/samples/`.</li></ul> |
| **Security** | <ul><li>Strict CSP with no third-party sources and no `eval` in production.</li><li>Frame denial, nosniff, Referrer-Policy, Permissions-Policy, COOP, and HSTS in production.</li><li>Samples get their own locked-down CSP and run with `sandbox="allow-scripts"`, so they get an opaque origin, no network and no parent access.</li><li>The site sets no cookies and loads no analytics or trackers.</li></ul> |

---

## 3. Tests and measurements

All of these were run on the final code on 12 December 2026.

| Check | Result |
| --- | --- |
| `npm run typecheck` | ✅ no errors |
| `npm run lint` | ✅ 0 problems |
| `npm test` (unit) | ✅ 14/14 |
| `npm run build` | ✅ 16 static routes |
| `npm run test:e2e`: site suite | ✅ 15/15 |
| `npm run test:e2e`: download suite | ✅ 3/3 |
| `npm run test:e2e`: broken config | ✅ a half-configured release fails the build, as it should |

The site suite covers:
- security headers;
- metadata, canonical URLs and one h1 per page;
- sitemap, robots and OG image;
- legal redirects;
- axe WCAG 2.2 AA with no CSP violations, on desktop and phone;
- no sideways overflow at 320, 390, 768, 1280 and 3840 px;
- internal links;
- header keyboard and focus;
- playground flow;
- showcase sandbox;
- download detection with no fake installer;
- pricing sync and checkout links;
- reduced motion;
- no-JavaScript readability;
- no console errors.

The download suite serves a stand-in installer at a test URL. It checks that the details are shown, that the file really downloads and matches its SHA-256, and that the post-download panel appears.

**Lighthouse 13.6.0.** These scores were measured on a local production build (`next start`), not on the live site:

| Page | Performance (mobile / desktop) | Accessibility | Best practices | SEO |
| --- | --- | --- | --- | --- |
| `/` | 100 / 100 | 100 | 100 | 100 |
| `/playground` | 100 / 100 | 100 | 100 | 100 |
| `/download` | 99 / 100 | 100 | 100 | 100 |
| `/pricing` | 100 / 100 | 100 | 100 | 100 |
| `/features` | 99 / 100 | 100 | 100 | 100 |
| `/showcase` | 92 / 100 | 100 | 100 | 100 |
| `/docs`, `/support`, `/changelog` | 100 / 100 | 100 | 100 | 100 |

- CLS was 0 on every page.
- Mobile LCP was 0.8–0.9 s everywhere except `/showcase`, where it was 3.3 s. That page shows eight thumbnails, so the simulated slow-4G throttling weighs on it more.
- About 240–280 KB of JavaScript was transferred per page.

Re-measure on the deployed site once it's live. Vercel's Speed Insights is the easiest way to see real-visitor numbers.

---

## 4. Outstanding work

### Needs the owner (configuration and decisions)

1. **Create the Vercel project.** Use Root Directory `apps/website` (see README).
2. **Choose a domain and set `NEXT_PUBLIC_SITE_URL`.** Until then, canonical URLs use the Vercel production domain.
3. **Legal review.** `/privacy` and `/terms` point to the app's documents, which describe the app.
   - A lawyer or the owner should confirm they also cover the marketing site. The site sets no cookies and has no forms or analytics, but Vercel, as host, processes visitor IP addresses in its logs.
   - Jurisdiction-specific wording stays in the app's documents and should be reviewed there.
4. **AI provider wording.** The site mentions "Anthropic's Claude" in plain text, matching the app's existing AI disclosures. No Anthropic or Claude logo or "Powered by" badge is used. Add one only after checking Anthropic's current brand guidelines.
5. **Showcase content.** All eight showcase projects are illustrative examples made for this site, and they're labelled that way. Replace or add real projects built with BuildBrief only with the creator's permission. Don't add testimonials, user counts or endorsements unless they're real and documented.
6. **Phone apps.** Android and iPhone show browser access and "coming soon".
   - When the Galaxy Store or Microsoft Store listing goes live, update `config/platforms.ts`: the store link and the availability status.
   - Also update the "once it's released" wording in `config/faq.ts`, `config/pricing.ts` and `components/FeatureShowcase.tsx`.

### Engineering follow-ups

- **Showcase mobile LCP (92).** Options:
  - serve smaller first-row thumbnails (`sizes` tuning);
  - render one row on mobile before the rest load.
- **JavaScript size.** Motion and Lucide are the biggest client dependencies after React and Next.
  - Check with `@next/bundle-analyzer`.
  - Consider `LazyMotion` with `domAnimation`, and dynamic imports for the playground and showcase dialog.
- **Release data at scale.** Environment variables are fine for one Windows build. Once there are several platforms or channels, move to a `releases.json` file published next to the installers and validated with the same zod schema at build time.
- **E2E in CI.** `tests/e2e/run.sh` runs locally. A GitHub Actions job on `ubuntu-latest` with Playwright installed could run it on every PR that touches `apps/website/`.

---

## 5. Windows desktop app: packaging plan

> **Update (Phase 2):** the desktop app now exists in [`apps/desktop`](../desktop/README.md), built with Tauri 2 and a custom NSIS wizard. The website reads its release record (`WINDOWS_RELEASE_MANIFEST`), has `/download/thank-you`, and serves the update feed. The plan below is kept for history; the desktop docs describe what was actually built.

### Recommendation: Tauri 2, loading the hosted app

The BuildBrief app can't be exported as static files, because it depends on a server:
- server actions in `app/auth/actions.ts`, `app/(app)/projects/actions.ts` and `app/(app)/settings/actions.ts`;
- Supabase session cookies;
- Stripe Checkout redirects and webhooks;
- server-side Anthropic calls with secret keys that must never ship to a desktop.

So the desktop app should be a **native window that loads `https://buildbrief-beta.vercel.app`** (or the production domain). It should not be a bundled copy of the app.

| | Tauri 2 (recommended) | Electron |
| --- | --- | --- |
| Installer size | small (a few MB). Uses Windows' built-in WebView2 | large (~80–100 MB). Ships its own Chromium |
| Security for remote content | IPC is off for remote URLs unless a capability grants it. Keep it that way | needs careful `contextIsolation`, `sandbox` and no `nodeIntegration` set-up |
| Installer | built-in NSIS (`.exe`) and WiX (`.msi`) with branding hooks | electron-builder (NSIS) |
| Auto-update | official updater plugin (signed update manifests) | electron-updater |

Either works. Tauri fits a thin, branded window around a web app better.

**Key settings for a Tauri 2 shell:**
- One window whose URL is the app. Title "BuildBrief"; minimum size about 1024×700.
- **Grant no Tauri capabilities to the remote origin.** The website and app must not be able to call native APIs.
- Open external links (Stripe, mail, docs) in the default browser using a navigation handler that allows only the app's own origin inside the window.
- Test file downloads ("Download app" and "Download blueprint" in BuildBrief) inside WebView2, and add a download handler if needed.
- Offline: the app already has a service worker and an `offline.html` page. Check that they behave well inside WebView2.
- Use the existing BuildBrief icon set from the repo root's `public/` and `app/` icons.

The installer should be named **`BuildBrief-Setup.exe`**, which is what the download center expects.

### Installer wizard design spec

The wizard should use the same tokens as the website. NSIS MUI2 sizes are in brackets.

- **Header image** (150 × 57 px BMP): the BuildBrief "B" mark and wordmark on Deep Navy `#101321`.
- **Sidebar image** (164 × 314 px BMP), for Welcome and Finish: a Midnight `#0B0B10` to Navy gradient, with a soft blue-and-violet glow, the "B" mark and "by Lumine StarWorks" at the bottom in Silver `#A0A0B8`.
- **Icon:** the existing BuildBrief app icon (`.ico` with 16, 32, 48 and 256 px).
- **Text:** short, friendly sentences in sentence case. NSIS uses the system font. Keep the Geist look for the images only.

| # | Stage | Content |
| --- | --- | --- |
| 1 | **Welcome to BuildBrief** | "Welcome to BuildBrief. This will install BuildBrief on your computer. BuildBrief turns your ideas into blueprints and playable apps." Buttons: Next, Cancel. |
| 2 | **License agreement** | The BuildBrief Terms of Service, with a link to the full online version. "I accept" must be ticked to continue. *The owner must supply and approve the final text.* |
| 3 | **Installation location** | Default: per-user, `%LOCALAPPDATA%\Programs\BuildBrief`, so no admin prompt. Show the space needed. Offer "Install for all users" only if per-machine support is added. |
| 4 | **Shortcut preferences** | ☑ Start menu shortcut (default on). ☐ Desktop shortcut (default off). |
| 5 | **Installation progress** | The standard progress bar showing real file operations only. No fake progress. |
| 6 | **Installation complete** | "BuildBrief is ready." ☑ Launch BuildBrief now. A link to the website's Support page. |
| 7 | **Launch BuildBrief** | Opens the app window. On first run it shows the BuildBrief sign-in or home page from the hosted app. |

Uninstall should be listed in **Settings → Apps** as "BuildBrief" with publisher "Lumine StarWorks". It removes the app files and shortcuts. The user's projects live in their BuildBrief account, not on the PC, so uninstalling never deletes their work. Say so on the uninstall page.

**Tauri 2 config pointers** (`src-tauri/tauri.conf.json`). Check them against the current Tauri docs before use:
- `bundle.targets: ["nsis"]`
- `bundle.publisher: "Lumine StarWorks"`
- `bundle.windows.nsis.installMode: "currentUser"`
- `bundle.windows.nsis.headerImage`, `sidebarImage` and `installerIcon` (the images above)
- `bundle.licenseFile` (owner-approved license text)
- `bundle.windows.nsis.template`, only if a step above needs custom pages

### Code signing

Unsigned installers trigger Microsoft Defender SmartScreen warnings. Plan for Authenticode signing:
- **Options:**
  - Microsoft's cloud signing service (Azure Trusted Signing / Artifact Signing). Check current eligibility for individual developers in your country.
  - An OV code-signing certificate from a public CA. Since 2023 these come on a hardware token or a cloud HSM.
- **Rules:**
  - Sign in CI with secrets held by the CI provider.
  - Never commit certificates, keys, passwords or the Tauri updater private key to this repository.
  - Set `WINDOWS_INSTALLER_SIGNED=true` only for a build that really is signed. The download center shows the signing status as given.
- **Reputation:** SmartScreen trust builds over time, even for signed files. Expect warnings on early releases.

### Release pipeline (suggested)

1. A GitHub Actions job on `windows-latest` builds the Tauri app (`tauri-apps/tauri-action`) and signs it.
2. Install-test it on a clean Windows 10 and Windows 11 machine or VM: install, launch, sign in, build an app, download a file, uninstall.
3. Upload `BuildBrief-Setup.exe` to Vercel Blob (or another HTTPS host) at a versioned path, for example `/releases/1.0.0/BuildBrief-Setup.exe`.
4. Compute the SHA-256 and size, then set the `WINDOWS_INSTALLER_*` variables in the website's Vercel project and redeploy (README → Publishing a Windows installer).
5. Add a `config/changelog.ts` entry for the release.

Native packaging, installer compilation and code signing are **Phase 2**. Nothing in this repository builds a Windows binary yet, and the website correctly says the native app is coming soon.
