# Building BuildBrief for Windows

There are three ways to build. They all produce `release-out/BuildBrief-Setup-<version>-x64[-unsigned].exe`.

| Where | Toolchain | Use it for |
| --- | --- | --- |
| **GitHub Actions** (`.github/workflows/desktop-windows.yml`) | Windows Server, MSVC | **Releases.** It can sign, and it tests install, launch and uninstall on real Windows. |
| A Windows PC | MSVC + NSIS | Local builds and debugging on Windows |
| Linux (CI or a container) | MinGW-w64 + NSIS | Quick test builds. This is how the Phase 2 builds were made. |

MSVC builds link Microsoft's WebView2 loader into the exe. MinGW builds also ship Microsoft's signed `WebView2Loader.dll` next to it. The installer handles both automatically.

## Everyday development

```bash
cd apps/desktop
npm install
npm run dev:app        # see below: tauri dev, hot-reloads the bundled pages
npm run typecheck
npm test               # page helper unit tests
npm run build && npm run test:ui   # page tests in a browser (needs Playwright's Chromium)
npm run test:rust      # Rust unit tests + update-signature tests
```

`npx tauri dev` opens the real app with the bundled pages served by Vite on port 1420. The workspace is still the live BuildBrief app, unless you set `BUILDBRIEF_APP_URL`. On Linux, Tauri needs `libwebkit2gtk-4.1-dev`, `libgtk-3-dev`, `librsvg2-dev`, `libssl-dev` and `libxdo-dev`.

## On Windows (MSVC)

**Prerequisites:**
- Node.js 22+;
- Rust (stable, from rustup.rs);
- Visual Studio 2022 Build Tools with "Desktop development with C++";
- NSIS 3.08+ (`winget install NSIS.NSIS`), with `makensis` on your PATH;
- the WebView2 Runtime (already in Windows 11).

```powershell
cd apps\desktop
npm ci
powershell -ExecutionPolicy Bypass -File scripts\build-windows.ps1
```

To sign the build at the same time, set `SIGN_CMD` first. Use an absolute path, because NSIS runs it from the `installer` folder:

```powershell
$env:SIGN_CMD = "powershell -NoProfile -ExecutionPolicy Bypass -File $PWD\scripts\sign-windows.ps1"
```

See [CODE_SIGNING_GUIDE.md](CODE_SIGNING_GUIDE.md) for the variables that script needs.

## On Linux (cross-build)

**Prerequisites (Ubuntu 24.04):**

```bash
sudo apt-get install nsis gcc-mingw-w64-x86-64 binutils-mingw-w64-x86-64
rustup target add x86_64-pc-windows-gnu
cd apps/desktop && npm ci
npm run build:windows          # = bash scripts/build-windows.sh
```

The script does four things:
1. Checks that `package.json` and `Cargo.toml` versions match.
2. Builds the pages and `BuildBrief.exe`.
3. Collects licence notices (`THIRD_PARTY_NOTICES.txt`).
4. Compiles the setup wizard.

It prints the installer's size and SHA-256. Without `SIGN_CMD`, the file is named `…-unsigned.exe` and must not be published.

You can smoke-test the installer under Wine:

```bash
sudo apt-get install wine64 wine32:i386 xvfb xdotool   # wine32 needs: dpkg --add-architecture i386
bash tests/installer/run.sh release-out/BuildBrief-Setup-1.0.0-x64-unsigned.exe
```

## Build-time settings

| Variable | Default | Effect |
| --- | --- | --- |
| `BUILDBRIEF_APP_URL` | `https://buildbrief-beta.vercel.app` | Workspace address |
| `BUILDBRIEF_WEBSITE_URL` | not set | Website, docs and release-notes links. Also the installer's finish-page link. |
| `BUILDBRIEF_UPDATE_ENDPOINT` | not set | Update feed address. Leave it unset for test builds. |
| `BUILDBRIEF_CHANNEL` | `stable` | `stable` or `beta` |
| `SIGN_CMD` | not set | Authenticode signing command (the file path is appended) |

## Versions

- The version lives in `apps/desktop/package.json`, and `src-tauri/Cargo.toml` must match it.
- A unit test and both build scripts check this.
- Use semantic versioning (`1.0.0`, `1.0.1`, `1.1.0`, `2.0.0`). Never reuse a version number: the updater and the release record treat each version's files as permanent.

## Regenerating assets

| What | Command |
| --- | --- |
| App icons (from the official `public/icon-512.png`) | `npm run icons` |
| Installer artwork (`installer/assets/*.bmp`) | `node scripts/make-installer-art.mjs` |
| Installer licence text (from the live Terms page) | `node scripts/make-license.mjs`, then review it |
