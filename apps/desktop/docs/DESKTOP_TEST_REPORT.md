# BuildBrief for Windows: test report (Phase 2)

**Date:** 12 December 2026.

**Environment:** a Linux (Ubuntu 24.04) cloud container. There's **no Windows machine** here, so everything below that needs real Windows is listed separately, not claimed.

**Build tested:** `BuildBrief-Setup-1.0.0-x64-unsigned.exe`, 2,401,412 bytes, SHA-256 `f42b97a7ccfb128c9e3996e23cf01b73fbfea71be27f9a0eb80669da88ca266b`. This is an unsigned test build.

## Results

| # | Test | How | Result |
| --- | --- | --- | --- |
| 1 | Rust unit tests: navigation policy, file-name safety, preferences, connectivity, config, zoom | `cargo test` | ✅ 31/31 |
| 2 | Update-signature verification with the real key: valid accepted; tampered, wrong-key and unsigned-version rejected | `cargo test --test update_signature` | ✅ 4/4 |
| 3 | Page helper unit tests | `npm test` | ✅ 5/5 |
| 4 | Page type check, and dependency audit | `npm run typecheck`, `npm audit` | ✅ no errors, 0 vulnerabilities |
| 5 | Bundled pages in a browser, with the app's exact CSP, a stand-in for the app core, and axe WCAG 2.2 AA on every state | `npm run test:ui` | ✅ 12/12 (one real contrast issue found and fixed) |
| 6 | Windows build: `BuildBrief.exe` x64 | `scripts/build-windows.sh` (MinGW) | ✅ PE32+ GUI x86-64, 5.5 MB, BuildBrief icon (16–256 px), version info "BuildBrief 1.0.0 / Lumine StarWorks". Imports only Windows system DLLs plus Microsoft's signed `WebView2Loader.dll` (signature verified). |
| 7 | Setup wizard compiles with no warnings | `makensis -V3` | ✅ |
| 8 | Install, update, launch and uninstall on a Windows-compatible system | `tests/installer/run.sh` under Wine 9.0 | ✅ 23/23 (see below) |
| 9 | Wizard screens, walked through by hand | Wine + virtual display, keyboard and mouse | ✅ All seven screens. Next stays disabled until the terms are accepted. Real space figures. Install button. Finish only after a complete install. Launch checkbox readable on dark. |
| 10 | App start-up when WebView2 is missing | Wine (has no WebView2) | ✅ A clear message with a link to Microsoft's page. No crash. |
| 11 | The real app, end to end, against the live BuildBrief site | Linux build of the same code, on a virtual display with a window manager | ✅ See below |
| 12 | Website: unit tests | `npm test` (apps/website) | ✅ 20/20 |
| 13 | Website: browser suite | `tests/e2e/run.sh` | ✅ 15/15 site checks, plus 5/5 download checks, plus 2 "must refuse to publish" checks |
| 14 | Release script dry run with the real update key | `scripts/release.mjs` | ✅ The signature is bound to 1.0.0 and made with the app's key. `--approve` is refused for an unsigned build. |

**Installer checks (#8):**
- silent install: files, both shortcuts, Installed Apps name, version, publisher and uninstall commands;
- nothing written for all users;
- `/P /UPDATE` replaces the app and keeps shortcut choices, without bringing back a removed desktop shortcut;
- the installed app starts;
- silent uninstall removes files, shortcuts and registry entries, and keeps settings.

This test caught a real build-script bug (the WebView2 loader was left out of one build), which is fixed.

**Real app, end to end (#11):**
- **Start-up:** real steps shown, then the live BuildBrief sign-in page opened inside the app.
- **Menu bar:** works with its shortcuts shown. Ctrl+, opens Settings.
- **Settings:** real values loaded. A toggle saved to `settings.json` and survived a restart.
- **Account → Compare plans:** opened the live pricing page in the main window.
- **Site links:** the site's own links (Sample blueprint) stay inside the app.
- **No connection:** the app showed the offline screen with the real reason, a countdown and the actions.

## Real Windows (GitHub Actions, `windows-latest`)

The `desktop-windows` workflow passed on commit f846964 (run 49038775097): type check, page tests, Rust tests, the MSVC build of `BuildBrief.exe` and its NSIS setup wizard, then a silent install, check and uninstall on a real Windows Server machine. The unsigned build is kept as the run's `buildbrief-windows` artifact for testing only. Signing steps were skipped because no certificate is configured yet.

## Not tested yet (needs Windows, credentials or an account)

| Area | Why not | How to test |
| --- | --- | --- |
| Running on Windows 11 and Windows 10 with real WebView2 | No Windows machine here | Use the CI workflow's install, launch and uninstall step, then a manual run on a clean PC |
| Standard (non-admin) Windows user | As above | Install as a standard user. No UAC prompt should appear. |
| WebView2 missing on real Windows (bootstrapper download and signature check) | Wine has no PowerShell or WebView2 | A Windows 10 VM without WebView2 |
| High-DPI (125–200%), multiple monitors, window restore after unplugging a monitor | As above | Manual |
| Windows high-contrast themes, Narrator | As above | Manual |
| Downloads from the signed-in workspace into `Downloads\BuildBrief` | Downloads need a signed-in account; no test account was used on the live site | Sign in, build or open a project, select Download. Check the file and Settings → Workspace. |
| Checkout and billing opening in the browser, and the plan refreshing on return | Needs a signed-in account (use Stripe test mode) | Manual |
| Launch at sign-in on real Windows | As above | Toggle it, sign out and back in |
| A real in-app update (download, verify, install, relaunch) | Needs two signed releases and a feed | Install 1.0.0, publish 1.0.1 to a test feed, update |
| Authenticode signing and SmartScreen | No signing credentials yet | After set-up: `signtool verify /pa`, then download from the website |
| The GitHub Actions workflow | Not run yet (it runs on a PR or by hand) | Open a PR or run it from the Actions tab |

## Windows checklist (before approving a release)

- [ ] Download from the website; the SHA-256 on the thank-you page matches the file.
- [ ] File → Properties → Digital Signatures shows the publisher.
- [ ] All seven wizard screens look right at 100% and 150% scaling.
- [ ] No administrator prompt.
- [ ] Shortcuts work, and BuildBrief opens to sign-in. Signing in works.
- [ ] Create a project, build an app, download the HTML. It lands in `Downloads\BuildBrief` and is listed in Settings.
- [ ] Upgrade opens the browser and the plan updates afterwards.
- [ ] Offline: turn Wi-Fi off and open BuildBrief. The offline screen appears, then the workspace opens when you reconnect.
- [ ] Settings → Updates checks the feed.
- [ ] Uninstall from Installed Apps. Files and shortcuts are gone, and settings stay unless the box was ticked.
- [ ] Reinstall: settings are remembered and you're still signed in (if the data wasn't removed).
