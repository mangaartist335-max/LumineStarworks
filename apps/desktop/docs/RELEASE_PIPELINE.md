# Releasing BuildBrief for Windows

The download page and the in-app updater use **one release record** (`release.json`). Each installer file has its own version-specific address, and a file at that address never changes. Nothing becomes public until the owner approves it.

```
build (CI, signed) ──▶ BuildBrief-Setup-1.0.0-x64.exe ──▶ release.mjs ──▶ release.json + .sig
                                                                     │
        upload both to   https://<files host>/releases/windows/x64/1.0.0/
                                                                     │
        website env  WINDOWS_RELEASE_MANIFEST=<…>/1.0.0/release.json  ──▶ redeploy website
                                                                     │
        /download shows it  ·  /releases/windows/stable/latest.json feeds the updater
```

## The release record

`scripts/release.mjs` writes this file. `apps/website/lib/releases.ts` validates it with the same rules.

```json
{
  "schemaVersion": 1,
  "product": "BuildBrief",
  "version": "1.0.0",
  "channel": "stable",
  "platform": "windows",
  "architecture": "x64",
  "installerType": "exe",
  "fileName": "BuildBrief-Setup-1.0.0-x64.exe",
  "downloadUrl": "https://<host>/releases/windows/x64/1.0.0/BuildBrief-Setup-1.0.0-x64.exe",
  "fileSizeBytes": 2335481,
  "sha256": "<64 hex>",
  "releaseDate": "2027-01-15",
  "codeSigned": true,
  "available": false,
  "minimumOs": "Windows 10 or 11 (64-bit)",
  "releaseNotesUrl": "/changelog",
  "notes": "What's new, shown in the app's Updates screen",
  "updaterSignature": "<minisign signature, base64>"
}
```

Each value comes from the real file:
- size and SHA-256 are measured;
- `codeSigned` is the file's actual Authenticode state, checked with osslsigncode or Windows;
- the update signature is made from the real file.

**Safety rules, enforced by both the script and the website:**
- `downloadUrl` must be https, must contain `/<version>/` and must end with `fileName`.
- An installer that isn't code-signed is named `…-unsigned.exe` and **can never be `available: true`**. The website build fails if it is.
- `available` is false unless `--approve` is passed.

## Step by step

1. **Bump the version** in `apps/desktop/package.json` and `src-tauri/Cargo.toml`. Add a `config/changelog.ts` entry to the website.
2. **Build on real Windows.** In GitHub, go to Actions → **Desktop (Windows)** → Run workflow, and pick the channel. The workflow does all of this:
   1. Installs dependencies.
   2. Type-checks and runs the page unit tests and the Rust tests.
   3. Builds the pages and the app.
   4. Signs `BuildBrief.exe`, the setup wizard and its uninstaller, when code-signing secrets exist.
   5. Installs, launches and uninstalls the build silently.
   6. Verifies the signatures with `signtool verify /pa`.
   7. Makes the update signature and `release.json`, when the updater key and `RELEASE_BASE_URL` exist.
   8. Uploads everything as a build artifact.
3. **Test it** on a clean Windows 11 PC (and Windows 10 if you support it) using [DESKTOP_TEST_REPORT.md](DESKTOP_TEST_REPORT.md)'s checklist.
4. **Approve it.** Re-run `release.mjs` with `--approve` (locally or in CI) so `release.json` says `"available": true`.
   ```bash
   node scripts/release.mjs release-out/BuildBrief-Setup-1.0.0-x64.exe \
     --base-url https://<host>/releases/windows/x64/1.0.0/ --notes notes.txt --approve
   ```
5. **Upload** the installer and `release.json` to `https://<host>/releases/windows/x64/1.0.0/`. You can use Vercel Blob (Storage → Blob → upload, keeping the folder path) or any HTTPS file host. Never overwrite an existing version's files.
6. **Point the website at it:**
   - In Vercel, open the website project → Settings → Environment Variables and set `WINDOWS_RELEASE_MANIFEST` = `https://<host>/releases/windows/x64/1.0.0/release.json`.
   - Redeploy.
   - The download page and `/download/thank-you` now offer the file, and `/releases/windows/stable/latest.json` starts offering the update to installed copies.
7. **Check the live site.** The download works and its SHA-256 matches, and the update feed shows the new version.

**To roll back:** point `WINDOWS_RELEASE_MANIFEST` at the previous version's `release.json` and redeploy. Apps that already updated keep the newer version: the updater never downgrades.

## Channels

- **`stable`** is the website download and the `/releases/windows/stable/latest.json` feed.
- **`beta`** builds are marked as beta in the app and the record. They need their own feed (for example a separate website route or file) before you publish them. Only stable is wired up today.

## CI secrets and variables

| Name | Kind | Purpose |
| --- | --- | --- |
| `TAURI_SIGNING_PRIVATE_KEY`, `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` | secret | Update signing ([UPDATE_SYSTEM.md](UPDATE_SYSTEM.md)) |
| `AZURE_TENANT_ID`, `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET` | secret | Code signing with Microsoft Artifact Signing |
| `ARTIFACT_SIGNING_ENDPOINT`, `ARTIFACT_SIGNING_ACCOUNT`, `ARTIFACT_SIGNING_PROFILE` | variable | Code-signing account details |
| `BUILDBRIEF_APP_URL`, `BUILDBRIEF_WEBSITE_URL`, `BUILDBRIEF_UPDATE_ENDPOINT` | variable | Baked into the app |
| `RELEASE_BASE_URL` | variable | `https://<host>/releases/windows/x64` (the version is added) |

The workflow skips signing steps when their secrets are missing. The result is then an unsigned test build, named so.
