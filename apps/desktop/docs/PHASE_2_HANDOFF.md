# Phase 2 handoff: BuildBrief for Windows

This is for whoever continues the work: OpenAI Codex, Claude Code or a person. Start with [DESKTOP_ARCHITECTURE.md](DESKTOP_ARCHITECTURE.md).

## Where things stand

| Area | State |
| --- | --- |
| Desktop app (`apps/desktop`, Tauri 2) | Built and working. Start-up, offline, workspace, menus, settings, exports, window memory, single instance, launch at sign-in, signed updates. |
| Windows build | `BuildBrief.exe` cross-compiled for x64 (MinGW) and checked: PE32+ GUI, version info "BuildBrief / Lumine StarWorks", BuildBrief icon. CI builds it natively with MSVC (not yet run). |
| Setup wizard | Built (2.4 MB). Seven branded screens, per-user install, WebView2 handling, uninstaller, update mode. Tested under Wine. |
| Code signing | Ready, waiting on credentials. Every build so far is an **unsigned test build**. |
| Update signing | Key pair created. Public key in the app, private key given to the owner. Verification tested. |
| Website | Reads the release record, `/download/thank-you` added, update feed at `/releases/windows/stable/latest.json`. Refuses unsigned public releases. |
| Real-Windows testing | **Not done.** No Windows machine in this environment. See the [test report](DESKTOP_TEST_REPORT.md). |

## Owner actions before the first public release

1. **Code-signing identity.** Set up Microsoft Artifact Signing or buy an OV certificate in the publisher's verified legal name ([CODE_SIGNING_GUIDE.md](CODE_SIGNING_GUIDE.md)). If the legal name isn't "Lumine StarWorks", tell the next developer so the publisher strings can match.
2. **Keep the update key safe.** Store `buildbrief-updater.key` and its password (delivered separately) in a password manager. Add them as GitHub secrets `TAURI_SIGNING_PRIVATE_KEY` (the key file's contents) and `TAURI_SIGNING_PRIVATE_KEY_PASSWORD`.
3. **Approve the licence text.** The installer shows the current Terms of Service word for word (`installer/license.txt`). Confirm they're right for the desktop app, or provide approved terms.
4. **Website domain.** Deploy the website (Phase 1 README) on its final domain, then set `BUILDBRIEF_WEBSITE_URL` and `BUILDBRIEF_UPDATE_ENDPOINT` as GitHub variables.
5. **File hosting.** Create a Vercel Blob store (or other HTTPS host) for installers, and set `RELEASE_BASE_URL`.
6. **Test on Windows** with the checklist in the test report, signed in with a real account.
7. **Approve the release** (`--approve`) and publish it ([RELEASE_PIPELINE.md](RELEASE_PIPELINE.md)).

## Engineering follow-ups

- **Run the CI workflow** (`.github/workflows/desktop-windows.yml`) on a PR or by hand. It's written but has never run. Expect small fixes on first run (paths, the NuGet package layout for the signing client, NSIS on PATH).
- **Real update test.** Build 1.0.0 and 1.0.1, install 1.0.0, publish 1.0.1 to a test feed, and confirm the in-app update installs and relaunches.
- **Download flow with an account.** Confirm the web app's Download buttons save into `Downloads\BuildBrief` on WebView2 and appear in Settings → Workspace.
- **Recent projects** (optional). Give project pages a per-project `<title>` in the web app, then add a File → Recent projects menu from page titles. This needs no new privileges.
- **`cargo audit`** in CI. ARM64 builds if wanted.
- **Beta channel feed** (only stable is served today).
- If Microsoft Store distribution is wanted later, Tauri can produce an MSIX alongside this installer.

## Guidance for refining the visuals (Claude Code)

Safe to change freely:
- `src/styles/*.css` (tokens in `base.css`, start-up screen, settings);
- `index.html` and `settings.html` markup (keep element ids, roles and `aria-*` used by `src/*.ts` and `tests/ui/run.mjs`);
- `installer/assets/*.bmp` (regenerate with `scripts/make-installer-art.mjs`; keep 328×628 and 300×114, 24-bit BMP);
- installer wording in `installer/buildbrief.nsi` (strings only).

Change with care:
- `src/lib/ipc.ts` command names and shapes must match `src-tauri/src/commands.rs`.
- The CSP in `tauri.conf.json`: no inline `<script>` or `style=""` attributes. Use CSSOM (`el.style.setProperty`).
- Keep `prefers-reduced-motion`, the `data-motion="reduce"` override and `forced-colors` styles.

Don't change without a security review:
- `capabilities/*.json`, `policy.rs`, `downloads.rs`, `build.rs` (the command list);
- `plugins.updater` in `tauri.conf.json`, and `updater-public.key`;
- `identifier` (`com.luminestarworks.buildbrief`). Changing it breaks updates, settings and uninstall for existing users.

After any change, run:

```bash
npm run typecheck && npm test && npm run build && npm run test:ui && npm run test:rust
npm run build:windows && npm run test:installer -- release-out/BuildBrief-Setup-*-x64-unsigned.exe   # Linux with Wine
```

## Files delivered outside the repository

- `buildbrief-updater.key` and its password: the update-signing private key. It's needed for every future release.
- The unsigned test installer, for trying the app on a Windows PC: `BuildBrief-Setup-1.0.0-x64-unsigned.exe`.
