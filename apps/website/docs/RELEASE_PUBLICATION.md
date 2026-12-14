# Publishing a release (and taking it back)

The full build steps are in `apps/desktop/docs/RELEASE_PIPELINE.md`. Here's the publication order. Each step only starts when the previous one is verified.

1. Build on Windows (GitHub Actions → Desktop (Windows) → Run workflow).
2. The automated tests pass in the workflow.
3. Code signing is applied and checked with `signtool verify /pa`.
4. The update signature is made with the updater key, bound to the version.
5. The SHA-256 and size are measured by `release.mjs`.
6. Upload the installer to its versioned folder.
7. Check the public URL: status 200, size and checksum match.
8. `release.json` is generated (`available: false`).
9. Manual Windows checks (install, sign in, build, export, update, uninstall).
10. **Owner approval:** re-run `release.mjs --approve` and upload `release.json`.
11. Set `WINDOWS_RELEASE_MANIFEST` in the website project and redeploy.
12. Check `/download`, `/download/thank-you` and `/releases/windows/stable/latest.json` on the live site.
13. Installed copies see the update the next time they check.

The website and the updater read **the same** record, so they can't announce different versions.

## Withdrawing a release

- **Stop new downloads and updates:**
  1. Point `WINDOWS_RELEASE_MANIFEST` back at the previous approved record (or unset it to show "coming soon").
  2. Redeploy. This takes effect in about a minute.
- **Leave files in place.** Don't delete or overwrite the withdrawn installer: other records may reference it, and checksums must stay true.
- **Fix forward.** Copies that already updated keep the newer version (the updater never downgrades). Ship a fixed higher version.
- **Write it up.** Record what happened in the changelog.

## Early access (unsigned) releases

Until code signing is set up, the owner chose to publish BuildBrief for Windows as **labelled early access**:

1. Build the installer (`apps/desktop/scripts/build-windows.sh`) with `BUILDBRIEF_APP_URL`, `BUILDBRIEF_WEBSITE_URL` and `BUILDBRIEF_UPDATE_ENDPOINT` set, then run `tests/installer/run.sh` on it.
2. Create the record with `release.mjs <installer> --base-url https://<website>/releases/windows/x64/<version>/ --early-access`. `--early-access` only works for unsigned builds, and a signed build still needs `--approve`.
3. Copy the installer, its `.sig` and `release.json` into `apps/website/public/releases/windows/x64/<version>/`. Each version keeps its own folder, and files there are never changed. The site serves them with `Content-Disposition: attachment` and an immutable cache.
4. Set `WINDOWS_RELEASE_MANIFEST=public/releases/windows/x64/<version>/release.json` in the website's Vercel project and redeploy.

The download page then shows an **"Early access: not code-signed yet"** notice that explains Windows' "Windows protected your PC" prompt (More info → Run anyway). The thank-you page and the guide say the same. The in-app update feed works as usual, because update signing is separate from code signing.

**When signing is ready:** build and sign the next version (for example 1.0.1) through the GitHub Windows workflow, publish it with `--approve`, and point `WINDOWS_RELEASE_MANIFEST` at its record. Early-access users then get it as a normal update. Keep the old version's folder so existing links keep working.
