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
