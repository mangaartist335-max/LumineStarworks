# In-app updates

BuildBrief updates itself with **tauri-plugin-updater** (2.14). Every update is checked against BuildBrief's update-signing key before anything is installed, and the person decides when to install.

## How it works

1. **Check.**
   - On start-up, if "Check for updates when BuildBrief starts" is on and the build has an update address, the app fetches the feed over HTTPS. The person can also select Help → Check for updates, or Settings → Updates.
   - The feed is `https://<website>/releases/windows/stable/latest.json`, served by the website from the approved release record:
   ```json
   { "version": "1.1.0", "notes": "…", "pub_date": "2027-02-01T00:00:00Z",
     "platforms": { "windows-x86_64": { "url": "https://…/1.1.0/BuildBrief-Setup-1.1.0-x64.exe", "signature": "…" } } }
   ```
2. **Compare.** Semantic versioning: only a newer version is offered, never a downgrade.
3. **Ask.** At start-up, a small dialog says "BuildBrief 1.1.0 is available. You have 1.0.0", with **View update** and **Not now**. Settings → Updates shows the notes and **Download and install**. Nothing downloads until the person chooses.
4. **Download and verify.**
   - The progress bar shows real bytes.
   - The app verifies the downloaded file's **minisign signature** against the public key compiled into the app (`src-tauri/updater-public.key`).
   - With `requireSignedVersion: true`, the version written inside the signature must match the version the feed announced. This stops anyone replaying an older signed release as "new".
   - Any mismatch rejects the update with a clear message.
5. **Install.**
   - The app starts the verified setup wizard with `/P /UPDATE /R`: progress only, keep the person's folder and shortcuts, then reopen BuildBrief. The app then exits so its files can be replaced.
   - Settings, sign-in and exports are untouched.

## Keys

- **Public key:** `src-tauri/updater-public.key`, also in `tauri.conf.json` → `plugins.updater.pubkey`. A unit test checks they match.
- **Private key and password:** never in the repository. They were created in Phase 2 and handed to the owner to keep safe. Store them as the `TAURI_SIGNING_PRIVATE_KEY` and `TAURI_SIGNING_PRIVATE_KEY_PASSWORD` GitHub secrets.
- **Signing a file:** `node scripts/release.mjs` runs `tauri signer sign --app-version <version>` and checks the signature uses the app's key.
- **If the private key is lost**, existing installs can't receive automatic updates. People would need to download the new version from the website once (a build with a new public key). Keep a backup in a password manager.

This key is separate from Windows code signing ([CODE_SIGNING_GUIDE.md](CODE_SIGNING_GUIDE.md)). Both are required for public releases.

## Turning updates on

Updates are off in a build unless it was built with `BUILDBRIEF_UPDATE_ENDPOINT` (Settings → Updates then says so). To turn them on:

1. Deploy the website and give it its final domain. The update address is built into every copy, so use a domain you'll keep.
2. Set the GitHub variable `BUILDBRIEF_UPDATE_ENDPOINT=https://<website domain>/releases/windows/stable/latest.json`.
3. Publish releases as in [RELEASE_PIPELINE.md](RELEASE_PIPELINE.md).

## Tests

- `src-tauri/tests/update_signature.rs` uses the real public key and a fixture signed with the real private key. It checks that:
  - a correct signature is accepted;
  - a single changed byte is rejected;
  - a signature from another key is rejected;
  - the signed version is recorded.
- The website's end-to-end test checks the feed matches the download page.
- The website's unit tests check that unapproved and unsigned releases produce no feed.
- **Not yet tested:** a full install of a real update on Windows. It needs two signed releases (see the test report).
