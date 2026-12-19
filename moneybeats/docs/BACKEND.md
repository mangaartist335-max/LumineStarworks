# MoneyBeats cloud backend (Phase 4)

> **Phase 5:** the commercial backend (organisations, campaigns, pricing,
> payments, funding, participation, partners and the sandbox) is described in
> [COMMERCIAL.md](COMMERCIAL.md). It adds five migrations, seven Edge Functions
> (`business-checkout`, `stripe-webhook`, `finance-refund`, `campaign-asset`,
> `campaign-submit`, `bitlabs-callback`, `commercial-maintenance`), TOTP MFA for
> staff, and `supabase/seed.sql` (marks local databases as development).
> `ingest_listening_batch` now shares its storage step with campaign
> submissions; its behaviour is unchanged.

Accounts, profiles, devices and sync run on [Supabase](https://supabase.com):
Supabase Auth for sign-in, Postgres with Row Level Security for data,
Storage for profile pictures, and Edge Functions for anything that needs
server-side checks. The app stays offline-first: SQLite on the device is
the source of truth, and music never depends on the network.

Everything here was built and tested against a **local** Supabase stack
(`supabase start`). **No hosted project has been created or connected**: the
project owner needs to do that (steps below). Until then, builds without
cloud settings run exactly as before, with accounts switched off.

- [Setting it up](#setting-it-up)
- [Environments](#environments-development-staging-production)
- [Authentication](#authentication)
- [Database](#database)
- [Row Level Security and grants](#row-level-security-and-grants)
- [Edge Functions](#edge-functions)
- [Listening records and server-side assessment](#listening-records-and-server-side-assessment)
- [Offline-first sync](#offline-first-sync)
- [Devices](#devices)
- [Privacy, export and account deletion](#privacy-export-and-account-deletion)
- [Future rewards](#future-rewards-not-active)
- [Security notes and limitations](#security-notes-and-limitations)
- [Tests](#tests)

---

## Setting it up

### Tools (versions used)

| Tool | Version |
| --- | --- |
| Supabase CLI | 3.4.0 (`npm i -g supabase`, or the platform package) |
| Local stack | Postgres 17.12, Auth v2.198.0, PostgREST v16.6, Storage v1.98.8, Edge Runtime v1.79.5 (Deno 2) |
| supabase_flutter | 2.18.3 (pinned in `pubspec.lock`) |
| flutter_secure_storage | 11.2.0 |
| Deno (tests) | 2.x |

The CLI's configuration is `supabase/config.jsonc` (the current format;
older guides mention `config.toml`).

### Run it locally

```bash
cd moneybeats
supabase start                 # needs Docker; prints the local URL and keys
supabase functions serve       # serves supabase/functions (keep it running)
./tool/backend_test.sh         # database, function and end-to-end tests
./tool/cloud_app_test.sh       # the app's own cloud code against the stack
```

Then run the app against it:

```bash
cp config/env/development.example.json config/env/development.json
# Put the PUBLISHABLE_KEY from `supabase status` into the file.
flutter run --dart-define-from-file=config/env/development.json
```

Emails (confirmation, password reset) land in the local inbox at
http://127.0.0.1:54324 (Mailpit). On an Android emulator use
`http://10.0.2.2:54321` as the URL.

### Connect a hosted project (project owner)

1. Create **two** Supabase projects: `moneybeats-staging` and
   `moneybeats-production`. Never test against production.
2. For each project:
   ```bash
   supabase link --project-ref <ref>
   supabase db push                         # applies supabase/migrations
   supabase functions deploy sync-listening register-device revoke-device \
     delete-account export-data assess-listening
   ```
   (Deploying to production needs an explicit decision by the owner.)
3. Auth settings (Dashboard → Authentication), matching `config.jsonc`:
   - email confirmations **on**, secure password change **on**
   - minimum password length 8, letters and digits
   - Site URL: the web app (for example `https://<domain>/moneybeats/`)
   - Redirect URLs: `moneybeats://auth-callback`, `moneybeats://auth-callback/**`
     and `https://<domain>/moneybeats/**`
   - a real SMTP provider (the built-in sender is only for testing)
   - optional: CAPTCHA (hCaptcha or Turnstile) for sign-up and sign-in
4. Put each project's **publishable** key (`sb_publishable_...`) and URL in
   `config/env/staging.json` / `production.json` (ignored by Git), and build
   with `--dart-define-from-file`. For the Vercel web build, run
   `tool/publish_web.sh` with the same defines added.
5. If the project uses the new secret keys rather than the legacy
   service-role key, set `MONEYBEATS_SECRET_KEY` for the functions:
   `supabase secrets set MONEYBEATS_SECRET_KEY=<sb_secret_...>`.

**Never** put a secret key, service-role key, database password or access
token in the app, in `config/env`, or in Git. The app refuses to start its
cloud layer with a key that looks privileged (`lib/core/config/cloud_config.dart`).

---

## Environments (development, staging, production)

| | Development | Staging | Production |
| --- | --- | --- | --- |
| Backend | local stack (`supabase start`) | its own Supabase project | its own Supabase project |
| App config | `config/env/development.json` | `config/env/staging.json` | `config/env/production.json` |
| HTTP allowed | yes (localhost only) | no, HTTPS only | no, HTTPS only |
| Test data | anything | test accounts only | real people only |

`MONEYBEATS_ENV` is passed with the other values; the app uses it to allow
plain HTTP only for a local development stack. Builds with no values at all
keep accounts off.

---

## Authentication

- **Email and password** through Supabase Auth, with **email confirmation**
  required before the first sign-in.
- **PKCE** for email links: confirmation and reset links come back to
  `moneybeats://auth-callback` on Android/iOS (registered in
  `AndroidManifest.xml` and `Info.plist`) or to the page itself on the web.
  `supabase_flutter` exchanges the code automatically.
- **Password recovery:** "Forgot password?" sends a link; opening it signs
  in with a recovery session and the app shows *Choose a new password*.
- **Sessions** are stored with `flutter_secure_storage` (Android Keystore,
  Apple Keychain, Windows Credential Manager, the Linux secret service,
  encrypted storage on the web). If a desktop has no secret service, the
  session lives in memory only, never in plain text. Tokens refresh
  automatically; refresh tokens rotate.
- **Sign-out** ends the session on the server and clears it locally.
- **Sensitive actions** (changing the password, deleting the account) ask
  for the password again right before running.
- **Rate limiting:** Supabase Auth's own limits (configured in
  `config.jsonc` under `auth.rate_limit`) plus per-user limits in every
  Edge Function. Duplicate taps are ignored while a request is running.
- **Google and Apple sign-in** are prepared (the screens mention them as
  coming) but **not enabled**: they need OAuth client credentials, redirect
  configuration and store review first. Turn them on in `config.jsonc`
  (`auth.external`) and the dashboard once those exist.

App side: `AuthRepository` (interface), `SupabaseAuthRepository`, and
`AccountController` (Riverpod), which turns everything into plain messages.

---

## Database

Migrations live in `supabase/migrations/` and are applied in order:

1. `20261129120000_accounts_and_profiles.sql`: profiles, preferences,
   consents, and the sign-up trigger
2. `20261129120100_devices_and_listening.sql`: devices, listening
   submissions and assessments, assessment policy, rate limits, server-only
   functions
3. `20261129120200_sync_presets_playlists_avatars.sql`: synced presets and
   playlists, tombstones, sync functions, the avatars bucket

| Table | What it holds | Notes |
| --- | --- | --- |
| `profiles` | username, display name, picture path, currency, language | primary key is the Auth user id; email stays in Auth |
| `user_preferences` | sync switches, theme, notification/audio preferences | `version` bumps on every change (conflict detection) |
| `user_consents` | optional consents (research participation) | can be withdrawn, never quietly restored |
| `registered_devices` | app installs: random id, name, platform, first/last seen, revoked | keyed by (user, device) |
| `listening_session_submissions` | listening summaries as the device sent them | untrusted claims; one per (user, device, local id) |
| `listening_session_assessments` | the server's assessment of each | written only by the server; never financially eligible in Phase 4 |
| `synced_audio_presets` | Studio presets | versioned |
| `synced_playlists` | playlists as song references (fingerprint, title, artist, length) | versioned; no audio |
| `sync_tombstones` | deletions (presets, playlists, cleared history) | stops old devices from bringing things back |
| `private.assessment_policies` | versioned assessment rules | not exposed |
| `private.rate_limits` | per-user request counts | not exposed |

Every table has primary keys, foreign keys to `auth.users` with
`on delete cascade`, check constraints that mirror the app's validation
(lengths, formats, ranges, JSON sizes) and indexes for the queries used.

Migration procedure: write a new file with `supabase migration new <name>`,
test it locally with `supabase db reset` and `supabase test db`, then
`supabase db push` to staging, and only then to production.

---

## Row Level Security and grants

- **RLS is on for every table in `public`.** A test checks this.
- **Grants are explicit.** Each migration revokes the defaults, then grants
  only what's needed. `anon` (signed-out) has **no** table privileges.
  `authenticated` gets column-level grants: for example it can update a
  profile's `display_name` but not its `id` or `created_at`.
- **Ownership comes from `auth.uid()`**, the verified token, never from
  user-editable metadata or request bodies. Update policies check both the
  existing row and the new one.
- **Server-only data stays server-only:** devices, listening submissions and
  assessments can't be written by users at all; server functions
  (`ingest_listening_batch`, `register_device`, `revoke_device`,
  `consume_rate_limit`, `reassess_listening_submissions`) are executable only
  by the service role.
- **Triggers protect invariants** whatever the path: records can't change
  owner or id, versions and timestamps are set by the server, consents can
  only be withdrawn, and deleted records can't be re-inserted.
- **Storage:** the `avatars` bucket is private; each person can only read or
  write `avatars/<their user id>/...`. PNG, JPEG or WebP, up to 2 MB.

`supabase db advisors` (security and performance checks) reports no issues.

---

## Edge Functions

Dependency-free Deno code in `supabase/functions/`. Each function verifies
the caller with the Auth server (works with the new asymmetric signing
keys, checks expiry, and that the user and session still exist), so the
gateway's legacy JWT check is off (`verify_jwt: false` in `config.jsonc`).

| Function | Who | What |
| --- | --- | --- |
| `sync-listening` | signed-in user | stores up to 50 listening summaries for one of their devices; returns `stored` (with the assessment), `duplicate` or `cleared` per session |
| `register-device` | signed-in user | registers or refreshes this install; refuses a removed device; max 20 active |
| `revoke-device` | signed-in user | removes one of *their* devices and ends its Auth session |
| `delete-account` | signed-in user, signed in within 10 minutes | removes their pictures, then the Auth user (all cloud data cascades) |
| `export-data` | signed-in user | everything the cloud holds for them, read *as them* under RLS |
| `assess-listening` | server only (service key) | re-assesses records under a newer policy version |

Shared code (`_shared/`): CORS, structured errors
(`{"error": {"code", "message", "details"}}`), request size limits, input
validation that rebuilds clean objects (unknown fields are dropped),
per-user rate limits stored in Postgres, constant-time key comparison for
the admin function, and log lines with only the function, status, duration
and a short one-way tag instead of user ids. Tokens, emails and request
bodies are never logged.

Rate limits: sync 60/min, register and revoke 30/hour, export 10/hour,
delete 5/hour (in `_shared/limits.ts`).

---

## Listening records and server-side assessment

The app uploads **summaries of finished sessions** (never every position
update): local id, the song's SHA-256 fingerprint (no file names or
paths), start/end, real playback time, song length, unique content
played, completion, status, speed range, the app's own integrity notes,
origin and policy version.

The server treats them as **untrusted**. Structure and ranges are checked
by the function; each stored record then gets an assessment from
`private.assess_submission` under the active, versioned policy:

| Code | Kind | Meaning |
| --- | --- | --- |
| `invalid_duration` | rejected | song length or session span impossible |
| `inconsistent_timestamps` | rejected | ends before it starts, in the future, or more playback than wall time |
| `impossible_progression` | rejected | more content than real time and the fastest speed allow, or completion that doesn't add up |
| `unexpected_speed` | rejected | speed outside the app's range |
| `repeated_session_id` | flagged | the same local id from another device |
| `conflicting_session` | flagged | overlaps another session on the same device |
| `guest_history` | flagged | recorded as a guest and linked later |
| `recorded_before_registration` | flagged | older than the device's registration |
| `client_integrity_flags` | flagged | the app noted something (seeks, gaps...) |
| `legacy_record` | flagged | from before Phase 3's measurements |

Duplicates of the same (user, device, local id) are acknowledged, never
stored twice. Four separate states are kept apart: **recorded locally**,
**synced to the cloud**, **assessed by the server**, and **financially
authorised**. The last is impossible in Phase 4: a check constraint keeps
`financially_eligible` false for every assessment.

Observable playback can't establish attention, and nothing here claims to.
There is no microphone, camera or biometric monitoring.

---

## Offline-first sync

`CloudSyncService` (`lib/services/sync/`) runs one sync at a time:

1. register this device (once per app run)
2. send queued deletions (`sync_queue`)
3. send presets and playlists changed since they last synced, with the
   version they were based on (`sync_save_record`)
4. fetch what changed in the cloud since the last cursor, and apply it
5. upload finished listening sessions, 50 per request

- **When:** after sign-in, a few seconds after local changes (batched),
  when the app returns to the foreground, every 15 minutes while open, and
  on "Sync now".
- **Failures:** offline or server errors back off exponentially (5 s,
  10 s, 20 s... up to 30 minutes, with jitter). Music never waits.
- **Idempotent:** listening uploads can be retried safely; acknowledged
  sessions are marked locally and never sent again.
- **Conflicts:** a save based on an old version is refused by the server;
  `SyncConflictResolver` keeps the most recent change (ties go to the cloud
  copy). Deleted-here-vs-edited-elsewhere: the later action wins.
- **Deletions** leave tombstones; a device that was offline can't bring a
  deleted preset or playlist back, and cleared listening history is never
  uploaded again.
- **Playlists** sync as song references. On another device, songs found in
  its library (matched by fingerprint) play; the rest are kept in the
  playlist as "not on this device", so nothing is lost from the cloud copy.
- **Bounded:** at most 1,000 sessions per sync, 50 per request, one queue
  entry per record and operation.
- **Privacy switches:** "Sync with my account" and "Back up listening
  history" are stored locally and in `user_preferences`; the server refuses
  listening uploads when they're off.

### Ownership and guest data

Every local record knows its owner (`owner_user_id`; empty means guest).
Records made while signed in belong to that account and are never synced
into another one. After signing in, if the device has guest records, the
profile asks once: **Link to my account** or **Keep on this device**.
Linked listening history is marked `guest_linked` and assessed as guest
history, so it can never count as having been recorded while signed in.

---

## Devices

Each install makes a random id once (no hardware identifiers). The
Connected devices screen lists name, platform, first connection, last
activity and "This device". Removing a device:

- marks it revoked (its uploads are refused at once)
- deletes its Auth session, so its **refresh token stops working**
- the server's functions also refuse it straight away, because they check
  the session with the Auth server

An **access token it already holds stays valid for direct reads of the
user's own data until it expires** (up to an hour, the configured
`jwt_expiry`). That's the documented limit of revocation in Phase 4.
Signing in again on a removed device connects it as a new device; a
restored old session can't.

---

## Privacy, export and account deletion

- **Stored locally only** until someone signs in and leaves sync on.
- **Switches:** cloud sync, listening history backup, local history
  recording, optional research participation (a versioned consent).
- **Download my data:** `export-data` returns every cloud record for the
  account as JSON, saved through the system's save dialog.
- **Remove my cloud listening history:** deletes the synced records and
  leaves a marker so devices can't upload that history again.
- **Remove my profile picture.**
- **Delete my account:** asks for the password, then `delete-account`
  removes the pictures and the Auth user; every table cascades. The person
  chooses whether to keep their music on this device (it becomes guest data
  that can never be uploaded to another account) or remove it too.
- **Outside the app:** the web version (`/moneybeats`) has the same delete
  flow, which can serve as the external deletion pathway Google Play asks
  for once the site has real cloud settings. Add a short public page that
  explains it, and an email contact for people who can't sign in.

See [PRIVACY_AND_RETENTION.md](PRIVACY_AND_RETENTION.md) for what must be
finalised before a public release.

---

## Future rewards (not active)

`lib/services/rewards/future_rewards.dart` defines
`CommercialCampaignService`, `RewardEligibilityService`,
`RewardAuthorizationService`, `WalletRepository` and `PayoutService`, plus
`RewardProgramConfig` (the configurable $5–$10 target in integer cents,
`fundingVerified: false`). Every implementation is inactive: no campaigns,
no authorisation, $0.00 balances, payouts unavailable. There is no ledger,
no bank connection and no payment provider. The real versions must be
server-authorised, idempotent and auditable, keep pending and available
balances separate, and never trust the device.

---

## Security notes and limitations

- Only the publishable key ships in the app; secret keys are refused.
- Access tokens of a removed device stay valid for reads until they expire
  (see Devices).
- Linux desktops without a secret service keep the session in memory only.
- On the web, "secure storage" is encrypted browser storage; anyone with
  access to the browser profile can still use an open session. Signing out
  clears it.
- Rate limits are per user; per-IP protection for sign-up and sign-in
  comes from Supabase Auth, and CAPTCHA can be added in the dashboard.
- Backups: Supabase keeps database backups for a period after deletion
  (depends on the plan). The retention policy must say so.
- Google and Apple sign-in are not enabled yet.

---

## Tests

| Suite | Where | Result |
| --- | --- | --- |
| Database (pgTAP), two accounts | `supabase/tests/database/` | 78 passing |
| Edge Function unit tests | `supabase/functions/tests/` | 10 passing |
| End-to-end, functions + Auth + Mailpit | `supabase/tests/functions/` | 12 passing |
| App cloud code against the stack (two accounts, two devices) | `test/cloud/` | 6 passing |
| Sync engine on a rule-following fake cloud | `test/unit/cloud_sync_test.dart` | 17 passing |
| Account screens in the real app | `test/widget/account_test.dart` | 7 passing |
| Accounts in a real browser against the stack | `tool/web_account_e2e.js` | 21 checks passing |

What they cover: cross-account isolation (read, update, delete, ownership
changes), anon access, server-only functions and tables, username and input
validation, version conflicts, tombstones and resurrection attempts,
assessment rules, duplicate submissions, rate limits, device revocation
ending sessions, email confirmation, wrong passwords, password reset email,
session refresh and sign-out, export contents, account deletion cascades,
guest linking, offline retries, money isolation (editing local records
can't create a balance), and the full sign-up flow in a browser.

**Not yet verified** (needs real hardware or a hosted project): Android
and iOS deep links from a real email app, Keychain/Keystore behaviour on
devices, Windows Credential Manager, a hosted project's SMTP and redirects,
and Google Play's deletion form.
