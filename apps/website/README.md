# BuildBrief official website

The public website and download center for **BuildBrief** by **Lumine StarWorks**.

It's a separate Next.js project that you can deploy on its own. It doesn't share code, a database or sign-in with the BuildBrief app. It links to the app at `https://buildbrief-beta.vercel.app` for signing up, signing in, checkout and the legal pages. Nothing in the app needs to change for this site to work.

| Route | What it is |
| --- | --- |
| `/` | Homepage: hero, playground, features, showcase, how it works, platforms, pricing, FAQ |
| `/playground` | The Describe → Plan → Play demo, using predefined examples |
| `/features` | What BuildBrief does, with real screenshots |
| `/showcase` | Gallery of illustrative example projects you can play in a sandbox |
| `/download` | Download center: detects your platform, shows release details, has browser install steps |
| `/download/thank-you` | "Welcome to BuildBrief": starts the download and walks through installing (not indexed) |
| `/create-apps`, `/create-websites`, `/create-games`, `/for-developers`, `/for-creators`, `/for-businesses` | Audience landing pages from `config/landing.ts` |
| `/releases/windows/stable/latest.json` | The desktop app's update feed (404 until a release is approved) |
| `/pricing` | Free, Pro and Pro+, with the same numbers as the app; checkout happens in the app |
| `/docs` | Getting-started guide |
| `/changelog` | Release notes, taken from the real project history |
| `/support` | Help, installation help and contact |
| `/privacy`, `/terms` | Redirect to the reviewed copies in the BuildBrief app (also `/refunds`, `/cookies`) |

## Run it locally

You need Node.js 20 or newer.

```bash
cd apps/website
npm install
npm run dev          # http://localhost:3100
```

Other commands:

```bash
npm run typecheck    # TypeScript
npm run lint         # ESLint
npm test             # unit tests (release config, platform detection, content checks)
npm run build        # production build
npm start            # serve the production build on :3100
npm run test:e2e     # builds and runs the full browser test suite (needs Playwright + Chromium)
```

`test:e2e` uses ports 3300 and 3301. It builds the site twice: once as it is, and once with a fake test release, so it can test a real installer download end to end. It also checks that a half-filled release config fails the build.

## Configuration

Copy `.env.example` to `.env.local` for local work. None of these values are secret. **Never put API keys, payment keys or signing passwords in this project.**

| Variable | What it does | Default |
| --- | --- | --- |
| `NEXT_PUBLIC_SITE_URL` | The site's own address, used for canonical links, the sitemap and sharing images | Vercel's production domain, or `http://localhost:3100` |
| `NEXT_PUBLIC_APP_URL` | The BuildBrief web app | `https://buildbrief-beta.vercel.app` |
| `NEXT_PUBLIC_ANALYTICS` | `vercel` turns on privacy-conscious Web Analytics (see `docs/ANALYTICS_CONFIGURATION.md`) | off |
| `WINDOWS_RELEASE_MANIFEST` | The desktop release record (see below) | not set, so the page says "coming soon" |
| `WINDOWS_INSTALLER_*` | Alternative: individual installer details, download page only | not set |

All the other settings are typed files in `config/`, so you change them there and nowhere else:

| File | Holds |
| --- | --- |
| `config/site.ts` | Company name, tagline, support email, and every link into the app |
| `config/pricing.ts` | Plans, prices, limits and the pricing FAQ. A unit test checks these against the app's own `lib/plans.ts` |
| `config/platforms.ts` | What each platform offers today (installer, browser, coming soon) |
| `config/examples.ts` | Playground and showcase examples, with their blueprints |
| `config/faq.ts` | Homepage and support FAQs |
| `config/changelog.ts` | Release notes |
| `lib/releases.ts` | Release schema and validation |

## Publishing a Windows installer

**Recommended: the release record.** The desktop app's release pipeline (`apps/desktop/docs/RELEASE_PIPELINE.md`) produces `release.json` next to each signed installer.
1. Upload both files.
2. Set `WINDOWS_RELEASE_MANIFEST` to the `release.json` address.
3. Redeploy.

The download page, the thank-you page and the in-app update feed then all offer that release. Two rules protect this:
- A record is offered only when it's marked `"available": true` (owner approved).
- A record marked available that isn't code-signed **fails the build**, so test builds can't go live.

**Alternative (download page only).** The download button stays off until a real, tested installer exists. When you have one:

1. **Upload it.** In Vercel, open **Storage → Create → Blob**, then upload `BuildBrief-Setup.exe` to the store. Any HTTPS file host works too. Copy the file's public `https://` address.
2. **Get its checksum and size.**
   - Windows PowerShell: `Get-FileHash .\BuildBrief-Setup.exe -Algorithm SHA256` and `(Get-Item .\BuildBrief-Setup.exe).Length`
   - macOS or Linux: `shasum -a 256 BuildBrief-Setup.exe` and `stat -c %s BuildBrief-Setup.exe` (on macOS, `stat -f %z`)
3. **Add the details in Vercel** under **Project → Settings → Environment Variables**:
   - `WINDOWS_INSTALLER_URL`: the file's https address
   - `WINDOWS_INSTALLER_SHA256`: the 64-character checksum
   - `WINDOWS_INSTALLER_SIZE_BYTES`: the size in bytes
   - `WINDOWS_INSTALLER_VERSION`: for example `1.0.0`
   - `WINDOWS_INSTALLER_RELEASE_DATE`: for example `2027-01-15`
   - `WINDOWS_INSTALLER_SIGNED`: `true` only if the installer really is code-signed (optional)
4. **Redeploy.** The download center then shows the version, date, size, format, signing status and checksum, and the download button goes live.

If you set only some of the required values, or one is invalid (for example a plain `http://` link or a 63-character checksum), **the build fails on purpose**, so a broken download can never go live.

## Deploy on Vercel

This site deploys as its **own Vercel project**. The BuildBrief app's project stays exactly as it is.

1. Go to **vercel.com/new** and import this GitHub repository again. Vercel lets one repository power several projects.
2. Set **Root Directory** to `apps/website`. Vercel detects the framework as **Next.js**, and the default build settings are fine.
3. Add the environment variables you need. `NEXT_PUBLIC_SITE_URL` is worth setting once you have a domain.
4. Click **Deploy**.
5. Optional: under **Settings → Domains**, add the website's domain, then set `NEXT_PUBLIC_SITE_URL` to it and redeploy.

Pushes to `main` then deploy both projects. To have only the website project rebuild when this folder changes, open the website project's **Settings → Git → Ignored Build Step** and use: `git diff HEAD^ HEAD --quiet -- .`

## How it's built

- **Stack:** Next.js 16 App Router, React 19, TypeScript, Tailwind CSS v4, Motion for React, Lucide icons, Geist font.
- **Rendering:** every page is static.
- **Motion:** animation respects `prefers-reduced-motion`. Content is visible without JavaScript, and nothing hijacks scrolling.
- **Sandboxing:** example apps live in `public/samples/` as self-contained HTML files. They play inside `<iframe sandbox="allow-scripts">` with their own strict security policy (no network, no parent access).
- **Security headers** (set in `next.config.ts`): a strict Content Security Policy with no third-party sources, `X-Frame-Options`, `nosniff`, `Referrer-Policy`, `Permissions-Policy`, COOP, and HSTS in production.
- **Server-only release validation:** release metadata is checked with zod on the server. The browser only gets plain, already-checked values (`lib/release-info.ts`).

For the full architecture, what's done, what's left, and the desktop-packaging plan, see [`HANDOFF.md`](HANDOFF.md).

Phase 3 documents (deployment, downloads, releases, analytics, test reports and the Phase 4 handoff) are in [`docs/`](docs/).
