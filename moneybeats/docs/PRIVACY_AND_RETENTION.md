# Privacy and data retention: what to finalise before release

This is a checklist for the project owner (and legal review), not a
privacy policy. It lists what MoneyBeats actually collects in Phase 4 and
the decisions a published policy must cover.

## What is collected

**On the device (always, nothing leaves it unless the person syncs):**
imported songs and artwork, the library, playlists, Studio presets,
listening sessions and statistics, settings. A random install id once
the person signs in.

**In the cloud (only with an account, and only while sync is on):**

| Data | Why | Can the person remove it? |
| --- | --- | --- |
| Email, password hash (Supabase Auth) | signing in | delete account |
| Profile: username, display name, optional picture | the profile | edit, remove picture, delete account |
| Preferences (sync switches, theme) | respecting choices on every device | delete account |
| Connected devices: random id, name like "Android phone", platform, dates | managing devices | remove a device, delete account |
| Listening summaries: time, duration, completion, song fingerprint | stats across devices, future funded campaigns | turn backup off, remove cloud history, delete account |
| The server's assessment of each summary | integrity of future campaigns | removed with the history |
| Synced presets and playlists (song names and fingerprints only) | sync | delete them, delete account |
| Optional research consent | recording the choice | withdraw any time |

**Never collected:** music files, file paths, microphone, camera,
location, contacts, advertising identifiers, biometric data, government ID,
bank or payment details. There are no advertising or third-party tracking
SDKs.

## Decisions the policy must make

1. **Controller and contact:** who operates MoneyBeats, and a contact for
   privacy requests.
2. **Legal bases** per purpose (contract for the account and sync; consent
   for research participation).
3. **Hosting region** of the Supabase projects and any transfers.
4. **Retention:**
   - active accounts: kept while the account exists
   - deleted accounts: removed immediately from the live database; say how
     long provider backups keep them (depends on the Supabase plan)
   - server logs: Supabase keeps platform logs for a limited time; the
     functions log no personal data
   - rate-limit counters: cleared after two days
5. **Research use:** what "anonymous, combined listening trends" means in
   practice, before any research uses data.
6. **Children:** minimum age, and what happens if a younger person signs up.
7. **Future rewards:** a separate notice and consent when funded campaigns,
   identity checks or payouts arrive (none exist in Phase 4).

## Account deletion pathways

- **In the app:** Profile → Privacy and data → Delete my account (password
  confirmation, choice to keep music on the device).
- **On the web:** the same flow at `/moneybeats` once the site has real
  cloud settings. For Google Play's "delete account" URL, publish a short
  page that links there and explains what is deleted, plus an email
  address for people who can no longer sign in.
- **Manual requests:** the operator can delete a user from the Supabase
  dashboard (Authentication → Users); all their tables cascade.

## Before going live

- [ ] Hosted staging and production projects, with SMTP and redirect URLs
- [ ] Published privacy policy and terms (versioned; consents record the version)
- [ ] Public account-deletion page for Google Play
- [ ] Data safety form (Play) and privacy labels (App Store)
- [ ] CAPTCHA on sign-up if abuse appears
- [ ] Review of retention and backup periods with the hosting plan
