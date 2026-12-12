# BuildBrief for Windows: architecture

BuildBrief for Windows is a native Windows app built with **Tauri 2** (2.13). It runs BuildBrief's existing hosted workspace inside a locked-down WebView2 window. Around that window are bundled pages for start-up, offline, settings and updates, plus a signed update channel and a branded NSIS setup wizard.

![Startup screen](images/app-startup.png)

## 1. What was audited and what it means

| Part of BuildBrief | What the repository shows | Consequence for the desktop app |
| --- | --- | --- |
| Web app | Next.js 16 App Router, server components, **server actions** in `app/auth/actions.ts`, `app/(app)/projects/actions.ts` and `app/(app)/settings/actions.ts` | The UI can't be exported as static files. It needs its server. |
| Auth | Supabase email + password, with session cookies set by the server. The `/auth/callback` route handles email links. No OAuth providers. | Signing in inside the window is first-party, on BuildBrief's own domain. No system-browser OAuth is required today. |
| Billing | Stripe Checkout and the billing portal, opened from `components/billing/PlanCards.tsx` with `window.location.assign(<stripe url>)` | These pages must open in the person's browser (see §4). |
| AI and limits | Anthropic calls, plan limits and usage are all on the server (`lib/plans.ts`, `lib/billing.ts`, API routes) | No AI keys, Stripe keys or entitlement logic go into the desktop app. The server stays authoritative. |
| Generated app previews | Shown in `components/projects/AppBuilderModal.tsx` inside `<iframe srcdoc sandbox="allow-scripts allow-forms allow-modals allow-pointer-lock">` | Previews have an opaque origin, with no top-level navigation, pop-ups or downloads. |
| Exports | `lib/markdown.ts` → `downloadTextFile()` creates a Blob and clicks an `<a download>` | WebView2 raises a download event that the desktop app can handle natively (§5). |
| Code editing | Not a feature of BuildBrief today | Nothing to integrate. It isn't claimed anywhere. |
| Offline | The app has a service worker (`public/sw.js`) and `offline.html` | Mid-session offline behaviour carries over unchanged. |
| Phone app | `apps/mobile` uses the same backend with bearer tokens (`lib/supabase/request.ts`) | Proves a token API exists. Kept in mind for a future bundled UI (§7). |
| Website | `apps/website` (Phase 1) has a validated release config | Extended to read the desktop release record and serve the update feed. |

## 2. The decision: Tauri 2, a hosted workspace and bundled shell pages

**Framework: Tauri 2, not Electron.**
- BuildBrief is a web app, and WebView2 (Chromium) renders it exactly as Edge does.
- Electron would add about 80–100 MB of bundled Chromium and a Node.js runtime that BuildBrief doesn't need.
- Tauri's capability system can deny every native API to remote content, which is exactly the boundary we want.
- Its updater uses signed packages, and its build produces a 5.5 MB `BuildBrief.exe`. Our whole setup wizard is 2.4 MB.
- Nothing in BuildBrief needs Node in the desktop process, so Electron's main advantage doesn't apply.

**Frontend strategy.**
- The brief prefers a bundled desktop frontend talking to the backend "when practical", and says a window around a web page needs explicit justification and safeguards. Here is that justification.
- The workspace is a server-rendered app with server actions. A bundled frontend would mean a second copy of every screen (dashboard, project, blueprint, app builder, settings, billing), rebuilt against the mobile API. It would immediately start to drift from the web app, and it would contradict "don't rebuild the application unnecessarily".
- So the window shows BuildBrief's own hosted pages, plus **bundled pages for everything that's desktop-only**: the start-up screen with real initialisation, the offline screen, settings, updates and About.
- **Safeguards:**
  - the hosted pages get **zero** native capabilities;
  - navigation is allow-listed to BuildBrief's own origin;
  - everything else goes to the system browser;
  - downloads are handled natively with sanitised names;
  - updates are signed.

  The details are in [SECURITY.md](SECURITY.md).

## 3. How it fits together

```
BuildBrief.exe (Rust, Tauri 2)
├── Main window "main"
│   ├── bundled  index.html   start-up → offline   (capability: startup-page)
│   └── hosted   https://buildbrief-beta.vercel.app/…   (no capabilities at all)
│        ├─ on_navigation  → allow app origin + bundled pages; other https/mailto → system browser; else block
│        ├─ on_new_window  → always system browser (never a second web window)
│        ├─ on_download    → save into the export folder (sanitised, never overwrites)
│        └─ on_page_load   → remember the last workspace page; apply zoom
├── Settings window "settings" (bundled settings.html, capability: settings-page)
├── Menu bar: File · Edit · View · Help (Windows shortcuts)
├── Plugins: single-instance, window-state, opener, dialog, updater, autostart
└── State: settings.json, recent-exports.json (in %APPDATA%\com.luminestarworks.buildbrief)
```

### Source layout (`apps/desktop`)

| Path | What it is |
| --- | --- |
| `src-tauri/src/lib.rs` | App set-up, windows, navigation, download and window-event handling |
| `src-tauri/src/policy.rs` | Pure rules for where the window may go (unit tested) |
| `src-tauri/src/downloads.rs` | File-name sanitising, unique paths, recent-exports list (unit tested) |
| `src-tauri/src/prefs.rs` | Typed preferences, atomic JSON saves (unit tested) |
| `src-tauri/src/connectivity.rs` | The real start-up connection check |
| `src-tauri/src/updates.rs` | Signed updates: checking and the start-up prompt |
| `src-tauri/src/commands.rs` | Commands for the bundled pages; each re-checks it was called locally |
| `src-tauri/src/menu.rs` | Menu bar and zoom steps |
| `src-tauri/src/config.rs` | Build-time URLs (app, website, update feed), fixed links |
| `src-tauri/capabilities/` | Which bundled page may call which command |
| `src/` | The bundled pages (TypeScript + CSS, about 15 KB of JavaScript) |
| `installer/` | NSIS setup wizard, artwork, licence text |
| `scripts/` | Build, sign, release, notices, artwork and licence generators |
| `tests/` | Page tests (browser), helper unit tests, installer tests (Wine) |

## 4. Integration with the existing product

**Sign-in, sign-up, sign-out and password reset**
- All of these run on BuildBrief's own pages, exactly as in a browser.
- The session cookie lives in the app's own WebView2 profile, `%LOCALAPPDATA%\com.luminestarworks.buildbrief\EBWebView`.
- WebView2 is Chromium, and Chromium encrypts its cookie store with a key protected by Windows DPAPI for the signed-in user.
- Password-reset emails open in the default browser, where the reset completes. The person then signs in on the desktop.
- If OAuth providers are added later, use the system browser with PKCE and a `buildbrief://` deep link (tauri-plugin-deep-link plus single-instance). See [SECURITY.md](SECURITY.md) §6.

**Account sync**
- The desktop uses the same accounts, projects and plans as the web and phone apps.
- Browser and desktop sessions are separate sign-ins to the same account, as with any desktop app.

**Subscriptions**
- Checkout (`checkout.stripe.com`) and the billing portal (`billing.stripe.com`) open in the person's browser. Payment pages run where the person's password manager, wallets and 3-D Secure flows work best.
- When the BuildBrief window regains focus within an hour, the workspace refreshes once so the plan shown is the server's current one.
- Plan, usage and limits are only ever read from the server.

**Settings integration**
- Desktop settings are in their own window (File → Settings…, Ctrl+,). This window only holds desktop behaviour.
- Its Account tab opens BuildBrief's own Settings, Billing and Pricing pages in the main window. Those pages stay the single source for account data.

## 5. Desktop features

| Feature | How |
| --- | --- |
| Start-up screen | Real steps: load preferences → contact BuildBrief (`/manifest.webmanifest`, 10 s timeout) → open the workspace. No artificial delay. Shows the version and Lumine StarWorks attribution. Respects reduced motion (Windows setting or app setting). |
| Offline | Separates "no internet" from "server trouble". Offers Try again, the exports folder and Settings. Retries automatically after 10, 20, 30 then 60 s, and immediately when Windows reports it's back online. |
| Window | Native title bar, chosen for Snap layouts, accessibility and familiar controls. Minimum 960×640. Size, position, maximised and full-screen state are restored, and positions on a missing monitor are corrected (window-state plugin). Full screen is F11. Per-monitor DPI aware. |
| Single instance | A second launch brings the open window forward. |
| Menu | File (New project, Dashboard, Open exports folder, Settings, Exit) · Edit (undo, redo, cut, copy, paste, select all) · View (Reload, zoom in, zoom out, actual size, full screen) · Help (Getting started, Help and support, Release notes, Check for updates, About). |
| Exports | Downloads from the workspace go to the export folder (default `Downloads\BuildBrief`, changeable with the native folder picker). Names are cleaned. Nothing is ever overwritten (`name (2).html`). Settings lists recent exports with "Show in folder". Optionally, each file can be revealed in File Explorer. |
| Drag and drop | Tauri's native drop handler is off, so the web page receives drops exactly as in a browser. |
| Clipboard | WebView2's native clipboard, and Edit menu items that send the standard shortcuts. |
| Launch at sign-in | Optional, via the autostart plugin (`HKCU\…\Run\BuildBrief`). Removed on uninstall. |
| Resume | Optionally reopens the last workspace page. Only dashboard, settings, new-project and project pages are remembered, and each one is checked again before use. |
| Updates | See [UPDATE_SYSTEM.md](UPDATE_SYSTEM.md). |

**Recent projects** aren't implemented. The hosted pages all share one document title, and the desktop deliberately can't read page content. A per-project `<title>` in the web app would make a "Recent projects" menu possible later, with no new privileges.

## 6. Configuration (build time)

| Variable | Default | Purpose |
| --- | --- | --- |
| `BUILDBRIEF_APP_URL` | `https://buildbrief-beta.vercel.app` | The hosted workspace (must be https) |
| `BUILDBRIEF_WEBSITE_URL` | not set | Website, docs and release-notes links. Hidden when not set. |
| `BUILDBRIEF_UPDATE_ENDPOINT` | not set | Update feed, for example `https://<website>/releases/windows/stable/latest.json`. Updates are off when not set. |
| `BUILDBRIEF_CHANNEL` | `stable` | `stable` or `beta` |

`build.rs` rejects any non-https value, so a typo fails the build rather than shipping.

## 7. Future options

- **Bundled workspace UI.** If offline project viewing or deep native integration is ever needed, build a bundled frontend against the existing bearer-token API (`lib/supabase/request.ts`), as the phone app does. Grant capabilities only to that local UI.
- **Microsoft Store.** Tauri can also produce an MSIX. That would sit alongside this installer and doesn't replace it.
- **ARM64.** Add the `aarch64-pc-windows-msvc` target to CI. The release record already supports `arm64`.
