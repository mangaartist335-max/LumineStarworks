# Download integration

## Data flow

```
apps/desktop/scripts/release.mjs → release.json (next to the installer, versioned URL)
        │  WINDOWS_RELEASE_MANIFEST = https://<host>/releases/windows/x64/<version>/release.json
        ▼
lib/releases.ts  loadWindowsRelease()  →  zod validation (build fails on anything wrong)
        ├── /download                       version, date, size, file, architecture, signing, SHA-256, notes
        ├── /download/thank-you             starts the download, install steps, requirements
        └── /releases/windows/stable/latest.json   in-app update feed (same file, same signature)
```

## Rules enforced in code

- The download URL must be HTTPS, contain `/<version>/` and end with the file name, so every installer has a fixed, version-specific address that never changes.
- Nothing is offered unless the record says `"available": true` (owner approved).
- A record marked available that isn't code-signed **fails the build**.
- If a record and the older `WINDOWS_INSTALLER_*` variables are both set, the build fails, so there's never any doubt which one is live.
- The website never handles the installer file itself. The download goes straight from the file host (Vercel Blob gives `Content-Disposition: attachment` with `?download=1`, and any HTTPS host works). The website only links to it.

## Hosting choice

**Vercel Blob (public store) is recommended.** It's on the same account as the website, serves over HTTPS, and keeps each version in its own folder. GitHub Releases on this private repository wouldn't be publicly downloadable. Cloudflare R2 would add a new vendor. Uploading a file and creating a Blob store are owner actions (they're free within Vercel's included limits).

## Before turning a download on (owner checklist)

1. The installer and `release.json` are uploaded to `/releases/windows/x64/<version>/`.
2. `curl -I <downloadUrl>` returns 200. Download the file and check that its size and SHA-256 match the record.
3. `signtool verify /pa` passes (Authenticode).
4. The version and architecture in the record match the file name.
5. You've installed, launched, updated and uninstalled it on a clean Windows PC ([DESKTOP_TEST_REPORT.md](../../desktop/docs/DESKTOP_TEST_REPORT.md)).
6. The owner approved it: `release.mjs --approve`.
7. Set `WINDOWS_RELEASE_MANIFEST` in Vercel and redeploy the website.

## Platform recommendations

`lib/platform.ts` guesses the platform from the browser (including iPadOS). It's only a recommendation: the person can pick another tab, and `?platform=` links work. Windows ARM64 and the Mac are listed as "not available" until real builds exist.
