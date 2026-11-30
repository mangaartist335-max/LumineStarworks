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

**For funded campaigns (Phase 5, only when someone joins one):**

| Data | Why | Who sees it |
| --- | --- | --- |
| Participation: campaign, status, reserved reward, consent version and time, self-confirmed age (yes/no) and country | running the campaign fairly | the listener; MoneyBeats reviewers (pseudonymous tag only) |
| The campaign's listening summary (same fields as above, sent even if history backup is off, because the listener agreed to it for that campaign) | checking the activity met the requirements | the listener; reviewers |
| Feedback answers | the sponsor's research | the sponsor sees **combined** results only; free text once 5+ people answered |
| Reward commitments | what a funded campaign owes | the listener; finance |
| Partner id (`mb_...`, random) and partner conversion status | optional partner activities (off) | the partner sees only the random id |

**For businesses (MoneyBeats Business):** account email and name, the
organisation's name, type, country, website and description, team members
and roles, campaigns, orders (payment references only; card details stay
with Stripe), and the audit log of their actions.

Sponsors never receive names, emails, listening histories or music. Consent
texts list exactly what each campaign collects, why, who gets the results and
how long they're kept (30–730 days, set per campaign).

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
7. **Campaigns and future rewards:** campaign consent wording (Phase 5 shows
   each campaign's purpose, data, recipients and retention), how long
   participation and feedback records are kept after a campaign ends, and a
   separate notice and consent when identity checks or payouts arrive
   (none exist in Phase 5).
8. **Business customers:** what MoneyBeats Business keeps about businesses
   and their teams, and how long order and audit records are kept (tax and
   accounting rules may require years).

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
- [ ] Campaign consent texts and the business terms reviewed (see
      [COMMERCIAL.md](COMMERCIAL.md#launch-readiness))
- [ ] Review of retention and backup periods with the hosting plan
