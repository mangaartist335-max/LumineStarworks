# MoneyBeats

<p align="center"><img src="assets/brand/moneybeats_logo.png" width="360" alt="MoneyBeats logo"></p>

A premium offline music player for Android, iOS, Windows and the web, built with Flutter.
MoneyBeats will one day reward you for the music you listen to. Right now it's
a fast, beautiful player for your own MP3s that needs no internet. Accounts
are optional: they sync your presets, playlists and listening stats across
devices, and your music files never leave your device.

- **Phase 1** built the foundation: the library, importing, the player, the queue,
  background playback and the Wallet placeholder.
- **Phase 2** adds the **Audio Studio**: live pitch, speed, a 10-band equaliser,
  bass boost, reverb, sound presets and a real waveform of every song.
- **Phase 3** adds **Listening Activity**:
  - precise listening sessions
  - an Activity dashboard with streaks and statistics
  - listening history
  - the groundwork for future rewards (nothing is paid yet)
- **Phase 4** adds **accounts and a secure cloud backend** (Supabase):
  - sign-up with email confirmation, sign-in, password recovery and secure sessions
  - guest mode that keeps everything working without an account
  - a profile dashboard, connected devices, privacy controls and account deletion
  - offline-first sync of presets, playlists and listening summaries
  - server-side checks of listening records (rewards stay off: $0.00)
- **Phase 5** adds the **Commercial Revenue Engine** and **MoneyBeats Business**:
  - a separate business web app: organisations, teams, campaign builder,
    funding, dashboard, reports and a protected MoneyBeats admin console
  - versioned pricing (50% to listener rewards), Stripe in test mode with
    verified webhooks, server-verified funding and slot reservations
  - an **Earn** tab for funded campaigns; accepted completions are recorded
    as reward commitments that can't be withdrawn yet (Wallet stays $0.00)
  - real-money campaigns stay switched off until commercial, legal and
    payment approvals exist; development uses labelled sandbox campaigns
- **On the web too:** the same app runs in the browser at **`/moneybeats`** on the
  website's Vercel deployment. Import your own MP3s and they stay in your browser.

| Phone: Home | Phone: Now Playing | Phone: Wallet and Library |
| --- | --- | --- |
| ![Home](docs/screenshots/phone_home.png) | ![Now Playing](docs/screenshots/phone_now_playing.png) | ![Wallet and Library](docs/screenshots/phone_wallet_library.png) |

**Audio Studio on a phone:** waveform, compare toggle, presets, pitch, speed,
bass, reverb and the equaliser.

![Audio Studio, phone layout](docs/screenshots/phone_studio.png)

![Audio Studio, desktop layout](docs/screenshots/desktop_studio.png)

![Desktop Now Playing with the queue](docs/screenshots/desktop_now_playing.png)

*Screenshots are from the real app running on the Linux desktop build with
imported demo MP3s. The Studio footer names the engine in use, here libmpv's
audio filters.*

**In the browser** (Chromium, MP3s imported through the browser's file picker):

![MoneyBeats in a browser: library, Studio and equaliser](docs/screenshots/web_browser.png)

---

## What Phase 1 includes

**Home**
- Time-of-day greeting, shortcuts to Liked songs, Recently played, Recently added and Import
- "Jump back in" (recently played), Recently added, Your favorites, and playlist shortcuts
- A friendly welcome card with an Import button when the library is empty

**Music library**
- Import several MP3s at once through the native file picker
- Files are copied into private, app-managed storage, so they keep working even if the
  originals are moved or deleted, and survive restarts
- Titles, artists, albums, album artists, track numbers, years, genres, durations and
  embedded cover art (JPEG/PNG) are read from the ID3 tags
- Untagged files still import nicely: `Artist - Title.mp3` file names are understood
- Duplicates are detected by content (SHA-1), even when the file name differs
- Invalid files are rejected with a clear reason, without stopping the rest of the batch
- Songs, Albums, Artists and Playlists views
- Search across titles, artists, albums, genres and years (case- and accent-insensitive, every word must match). Decades work too: "90s", "90's", "1990s" or "the 2010s". Matching genres and years open as their own pages, and Search lists your genres and decades to browse
- **Free music:** switch Search to "Free music" to find albums that artists have shared for free on the [Internet Archive](https://archive.org), under Creative Commons or in the public domain. Open an album to see its license, then download single songs or the whole album straight into your library, ready for playlists. Downloaded songs get the album cover when they have none of their own. Only openly licensed albums are shown, and each one credits its artist and source. Songs over 60 MB are skipped
- **Download playlists and albums:** every playlist, Liked songs and every album has a download button: on its page, next to each playlist in Library → Playlists, and with a long press on an album cover in Library → Albums. Albums are saved as "Artist - Album.zip". It saves one ZIP with the songs as MP3s in playlist order (numbered "01 - Artist - Title.mp3"), plus an .m3u playlist file that other music players can open. In the browser it goes to your Downloads folder; on phones and desktop you pick where to save it.
- Sort by Recently added, Title, Artist, Album or Duration (remembered between launches)
- Playlists: create, rename, delete, add songs, remove songs, drag to reorder
- Liked songs, play counts and "last played" are stored per song

**Audio player**
- Play / pause, next / previous (previous restarts the song after 3 seconds), seek
- Shuffle and repeat (off, all, one)
- A playback queue: play next, add to queue, drag to reorder, swipe to remove, tap to jump
- Volume control with mute (remembered between launches)
- Accurate duration and progress: the decoder's exact length replaces the tag estimate
- One persistent player across the whole app: music keeps playing while you browse
- A persistent mini player (swipe sideways to skip, swipe up to expand) and an
  expandable full-screen Now Playing view (drag down to close)
- Background playback with notification and lock-screen controls on Android and iOS
- Headphones unplugged? Playback pauses. Calls and other audio interruptions are handled
- The last queue, song and position are restored (paused) when you open the app again
- Desktop keyboard shortcuts: media keys, `Ctrl+Space` play/pause, `Ctrl+←/→` previous/next

**Wallet**
- A reserved tab with a $0.00 balance and a coming-soon message
- No real or simulated earnings, and no banking connections

---

## Phase 2: the Audio Studio

Open it from the **Studio** tab, or with the sliders button on Now Playing.
Everything plays live on the song you're listening to, and your imported files
are never changed.

**Track and waveform**
- Artwork, title, artist, transport controls and progress for the current song
- A waveform drawn from the song's **actual audio**, in the MoneyBeats blue
  gradient. Tap or drag it to seek
- Waveforms are analysed off the UI thread (in a background isolate or natively),
  cached on disk, and fall back to a simple progress bar if a file can't be read.
  While a waveform is being analysed you see a calm flat line, never made-up bars

**Controls**

| Control | Range | Notes |
| --- | --- | --- |
| Pitch | −12 to +12 semitones, 0.1 steps | `pitchFactor = 2^(semitones / 12)`, independent of speed; one-tap **Lowest** (−12, an octave down), **Normal** and **Highest** (+12, an octave up) |
| Speed | 0.5× to 2.0×, 0.05 steps | keeps the pitch where it is |
| Equaliser | 10 bands, 32 Hz to 16 kHz, ±12 dB | live frequency-response curve; adapts to the device's own bands on Android |
| EQ presets | Flat, Pop, Rock, Electronic, Hip-Hop, Jazz, Classical, Vocal, Acoustic, Cinematic | editing a band switches to "Custom" |
| Bass boost | 0 to 12 dB | automatic headroom plus a limiter so boosts don't clip |
| Reverb | Small Room, Large Room, Concert Hall, Ambient Space, Cathedral | wet/dry intensity, decay time and room size |

Every slider also has fine − / + buttons, and the values are validated (clamped
and snapped) before they reach the audio engine.

**Compare and restore**
- **Studio sound / Original**: hear the untouched song for a moment without
  losing your settings, then flip back
- **Restore original sound** resets pitch, speed, EQ, bass and reverb in one tap

**Sound presets**

| Built-in preset | Pitch | Speed | Bass | Reverb |
| --- | --- | --- | --- | --- |
| Original | 0 | 1.00× | 0 dB | off |
| Nightcore | +3 st | 1.25× | 0 dB | off |
| Slowed | −2 st | 0.85× | 0 dB | off |
| Slowed + Reverb | −2 st | 0.85× | +3 dB | 25% |
| Bass Boosted | 0 | 1.00× | +10 dB | off |
| Deep Atmosphere | −3 st | 0.90× | +4 dB | 60% |
| Cinematic | 0 | 0.95× | +5 dB | 35% |

Your own presets can be **saved, named, renamed, duplicated (built-ins too),
updated and deleted**. Any preset can also be:
- **Set as default**: used every time MoneyBeats starts
- **Assigned to a song**: it switches on whenever that song plays, and the
  global sound comes back for the next song
- **Applied to all songs**: one sound everywhere, clearing song-specific presets

Presets store an id, a name, every parameter, and created/modified dates in
SQLite. Your current sound is remembered between launches.

**Listening lifecycle**

The audio engine reports *started, paused, resumed, stopped, track changed,
speed changed, seeked, track completed, queue completed, interrupted* and
*output changed* events. Phase 3's Listening Intelligence Engine builds on
them (see below).

### What each platform supports

The Studio only shows a control as working when the engine underneath can
actually do it. Anything else shows a short note saying it isn't available on
that device.

| Feature | Android | Windows / Linux | Web | iOS |
| --- | --- | --- | --- | --- |
| Engine | ExoPlayer + `android.media.audiofx` | libmpv audio filters (FFmpeg) | Web Audio | AVPlayer |
| Speed | ✅ | ✅ | ✅ (pitch kept) | ✅ |
| Pitch (independent of speed) | ✅ ExoPlayer | ✅ resample + time-stretch | ✅ AudioWorklet pitch shifter | ➖ not yet |
| Equaliser | ✅ device bands (often 5), mapped from the 10-band curve | ✅ all 10 bands | ✅ all 10 bands | ➖ not yet |
| Bass boost | ✅ native BassBoost, or a low shelf on the EQ | ✅ shelf filter | ✅ shelf filter | ➖ not yet |
| Reverb | ⚠️ EnvironmentalReverb, if the device has it (see below) | ✅ multi-tap echo network | ✅ convolution reverb | ➖ not yet |
| Headroom / limiter | ✅ volume headroom | ✅ headroom + `alimiter` | ✅ headroom + compressor-limiter | n/a |
| Waveform | PCM peaks (`just_waveform`) | MP3 frame loudness, analysed in Dart | MP3 frame loudness, analysed in Dart | PCM peaks (`just_waveform`) |

- ✅ = implemented and enabled when the device reports support.
- ⚠️ = implemented, waiting for a real phone to confirm it.
- ➖ = not on this platform yet, and the Studio says so.

Android reports its capabilities at runtime: the equaliser bands appear once a
song loads, and BassBoost / EnvironmentalReverb are checked through a small
Kotlin bridge (`AudioEffectsBridge.kt`) on the player's audio session.

---

## Phase 3: Listening Activity

MoneyBeats now keeps an accurate, private record of your listening and shows
it on a new **Activity** tab. It's also the foundation a future rewards
programme would build on. Nothing is paid, and the Wallet still shows $0.00
everywhere.

![Listening Activity on a phone](docs/screenshots/phone_activity.png)

*From left to right: the Activity tab, the live session panel, Listening
history and the Now Playing readout. This is real listening on the Linux
build: the demo songs played for a few minutes, plus one listen carried over
from Phase 2 (shown as "Earlier listen").*

**The Activity tab**
- **Periods:** Today, Last 7 days, Last 30 days, This year and All time (chips or
  the calendar button).
- **The headline:** the period's listening time with a chart (days, or months
  for the year views; the current day glows) and a comparison line, such as
  "32% above your daily average" or "12% below the 7 days before".
- **Cards:** songs completed, listening streak, unique tracks and total listening.
- **Totals:** today, 7 days, 30 days and all time, always visible.
- **Highlights:** most played song, artist and album, the hours you listen most,
  and your longest streak.
- **Current listening session:** artwork, title, artist, position, how much of
  the song has really been played, real playback time, and a status (Listening
  active, Paused, Processing or Session completed). It updates live, and Now
  Playing has a one-line version that opens this tab.
- **Recently completed:** songs you listened to all the way through.
- **Wallet card:** available balance $0.00, rewards coming soon.
- **For new listeners:** a friendly empty state.

Every figure is calculated from playback actually stored on the device.

**Listening history** (the clock button):
- search by song, artist, album, genre, year or decade
- filter: All, Completed or Skipped
- dates: Any time, Today, 7 days, 30 days or This year
- sort by most recent or longest listening
- tap an entry to play it, swipe it away to delete it, or clear everything
- each entry shows when it was played, real playback time against the song's
  length, the share of the song played, its status, and the speed if it
  wasn't 1×

**Navigation**
- **Phones:** the bottom bar is Home, Library, Studio, Activity and Wallet.
  Search opens from the search button on Home and Library.
- **Wide windows:** the sidebar lists everything, Search included.

### How listening is measured

`ListeningActivityService` is attached to the app's single audio engine, so
it keeps working on every screen, with the screen off, in the background and
from lock-screen or headset controls. Each **playback attempt of a track** is
one session:

```
created → active ⇄ paused / buffering / interrupted → completed | skipped | finalized
```

A session keeps two measurements apart:

- **Real playback time.** This comes from a monotonic stopwatch, which wall-clock
  changes can't move. It counts only while the engine is actually playing.
  - Each step is credited at most the time the song actually advanced (divided by
    the speed), plus 250 ms of timing slack. So waiting for audio to start, a
    seek's loading time or a stall never counts.
  - Paused, buffering, loading and interrupted time is excluded, and so is time
    after the end and any gap over 5 s that the engine's position doesn't confirm.
- **Song content.** This is which parts of the song the engine played, kept as
  merged intervals:
  - Seeking forward never counts the part you jumped over.
  - Replaying a part adds to "content played" but not to "unique content".

At **2× speed** a 4-minute song covers 4 minutes of content in about 2 minutes
of real time, and both numbers are stored. Pitch, EQ, bass, reverb and presets
never reset a session. Whether a speed qualifies for anything is left to a
future campaign's rules.

**Outcomes** (`PlaybackValidationService`, rules in `ListeningPolicy`, version 1):

| Outcome | When |
| --- | --- |
| **Completed** | at least **90%** of the song's unique content was played (a provisional analytics default, configurable) |
| **Skipped** | another song started before that, or the song reached its end after the listener jumped ahead |
| **Finalized** | playback stopped (queue cleared, app closed), or the session was recovered after a crash |

Reaching the end, meeting the threshold, and future reward eligibility are three
different things. Sessions under 2 seconds with no content aren't stored.

**Integrity notes.** These never affect your statistics; they're there for
future reward checks.

| Code | Meaning |
| --- | --- |
| `duplicate_completion_event` | the engine reported the same ending twice |
| `repeated_finalization` | a second attempt to close the session (ignored) |
| `position_discontinuity` | the position jumped without a seek being announced |
| `seek_to_end` | the song ended after the listener jumped near the end |
| `elapsed_mismatch` | more content than real time and speed allow |
| `clock_adjusted` | the wall clock jumped by more than a minute |
| `invalid_duration` | the song's length was missing or zero |
| `observation_gap` | a quiet spell the engine's position didn't confirm |
| `interrupted` | a call or another app took the audio |
| `recovered` | closed from its last checkpoint after the app was stopped |

**Duplicates, crashes and restarts**
- Sessions and events have unique ids.
- A finished session can't be finished again.
- Each day's totals are rebuilt from that day's sessions, so a repeated event or
  a deleted history entry never skews them.
- Open sessions are saved at the start of playback, every 15 s of playing and on
  pause.
- After a crash or forced stop, the next launch closes any open session from its
  last checkpoint, marks it `recovered`, and credits no unobserved time.

**Background.** Tracking needs no extra background work of its own.
- **Android and iOS:** `just_audio_background` keeps the player, and the app with
  it, running during playback.
- **Desktop:** the window keeps running.
- In every case tracking listens to the same engine, so system media controls,
  Bluetooth headsets and locked screens all count. MoneyBeats adds no wake locks
  or timers.
- Interruptions (calls) and output changes (headphones in or out, where the
  platform reports them) are recorded as events.

### Database (schema v3)

| Table | What it holds |
| --- | --- |
| `listening_sessions` | **Identity and times:** `session_id`, `track_id` (+ title, artist and album copied in, so history survives removing a song), `started_at_utc`, `ended_at_utc`, `local_day`, `local_hour`.<br>**Measurements:** `elapsed_playback_ms`, `media_duration_ms`, `media_content_played_ms`, `unique_content_played_ms`, `completion_percentage`.<br>**Outcome:** `session_status`, `completion_reason`.<br>**Details:** `playback_speed_summary` (min/max/weighted average), `coverage_intervals`, `integrity_flags`, `last_position_ms`, `reached_end`, `created_at`, `updated_at`, `policy_version` |
| `listening_events` | `event_id`, `session_id`, `event_type`, `timestamp_utc`, `elapsed_session_ms`, `media_position_ms`, `playback_speed`, `processing_state`, `optional_metadata`. Meaningful moments only; kept for 30 days, at most 20,000 |
| `listening_daily_stats` | `date`, `total_playback_ms`, `tracks_started`, `tracks_completed`, `unique_tracks_played`, `session_count` |

The tables have indexes on day, track, start time and status, and writes use
transactions. The upgrade from v2 carries existing sessions over (marked
`legacy`) and builds their daily totals; your music, playlists, settings and
presets aren't touched. The SQL avoids `UPSERT`, because Android 7's SQLite
doesn't have it.

**Statistics rules**
- **Streaks:** a day counts when it has at least 1 minute of listening. Today's
  streak still counts before you've listened today.
- **Favourite hours:** grouped by the hour each session started.
- **"Today":** compared with the average of your listening days in the previous
  30 days.
- **7 and 30 days:** compared with the period before.

### Privacy

- Everything stays on the device. No MP3s, recordings, file paths, history or
  identifiers are uploaded, and there are no ad or tracking SDKs.
- **Activity › ⋮** explains what's measured, switches **Save listening history**
  on or off, and **clears** all history and statistics. With history off, the
  live session still shows, but nothing is stored; "Recently played" on Home
  still updates.
- It measures **playback, not attention**. It never uses the microphone, the
  camera or biometrics.

### Reward groundwork (inactive)

- `Money` stores amounts as whole cents (no floating point).
- `RewardCampaignReference` describes a future funded campaign:
  - the reward, the budget and the eligible tracks
  - required listening and completion
  - speed limits and whether replays count
  - daily limits, expiry and feedback requirements
- `RewardEligibilityResult` carries the reason codes.
- `LocalRewardEligibilityPolicy` can preview a campaign's rules, but it always
  requires server authorisation and credits **$0.00**.
- The Wallet shows **available**, **pending** and **lifetime paid**, all $0.00.
- There are no bank connections, payouts or ledgers.
- Real rewards need a trusted backend with confirmed funding, server-side
  validation and payment infrastructure.

## Phase 4: accounts and the cloud backend

Accounts are optional. Everything from Phases 1 to 3 works for guests, offline,
exactly as before. With an account, MoneyBeats syncs your Studio presets,
playlists (as song references) and listening summaries across your devices.
Your music files never leave the device they were imported on.

| Sign-up | Profile, devices and privacy |
| --- | --- |
| ![Welcome, create account, check your inbox](docs/screenshots/phase4_sign_up.png) | ![Profile, connected devices, privacy and data](docs/screenshots/phase4_profile.png) |

![Guest profile and a friendly sign-in error](docs/screenshots/phase4_guest_and_sign_in.png)

*Screenshots from the web build signed in to a local Supabase stack, taken by
`tool/web_account_e2e.js`.*

**What's included**

- **Sign-in flow:** welcome, create account (a username is suggested from
  your name), check your inbox, sign in, forgot password, and choose a new
  password from the reset link. Friendly validation, progress on every
  button, and repeat taps are ignored.
- **Email confirmation** is required, and email links come back to the app
  (`moneybeats://auth-callback`) or the web page securely (PKCE).
- **Secure sessions** in the platform's secure storage (Keystore, Keychain,
  Credential Manager, the Linux secret service). Sessions refresh by
  themselves; sign-out ends them on the server.
- **Guest mode:** import, play, playlists, the Studio, presets and stats all
  work without an account. After signing in, MoneyBeats asks once whether to
  link this device's guest data to the account. Nothing is ever moved
  between different accounts, and linked guest history is marked so it can
  never count towards rewards.
- **Profile dashboard** (from the mockup): picture, name, @username, Email
  verified, real stats (songs completed, listening time, streak), cloud sync
  status, account settings, Wallet and the $0.00 balance.
- **Personal information:** picture (private, PNG/JPEG/WebP up to 2 MB),
  display name, username (checked on the server), email change.
- **Password and security:** change your password (asks for the current one).
  Google and Apple sign-in are prepared but not switched on yet.
- **Connected devices:** every install you're signed in on, "This device",
  first connection and last activity. Removing a device stops its sync at
  once and ends its server session.
- **Privacy and data:** what's kept and why, sync switches (enforced on the
  server too), local history recording, optional research participation,
  download my data, remove my cloud listening history, remove my picture,
  and delete my account (password confirmation, keep-or-remove-music choice).
- **Offline-first sync:** SQLite stays the source of truth. Changes sync in
  the background with retries and backoff, idempotent uploads, version-based
  conflict detection (newest change wins) and deletion markers so old devices
  can't bring deleted things back. Playlists on another device show the songs
  that aren't there yet.
- **Server-side checks:** listening summaries are treated as untrusted. The
  server stores them as sent and records its own assessment (accepted,
  flagged or rejected, with reason codes). Nothing is financially eligible in
  Phase 4; a database constraint guarantees it.
- **Future rewards interfaces** (`CommercialCampaignService`,
  `RewardEligibilityService`, `RewardAuthorizationService`, `WalletRepository`,
  `PayoutService`), all inactive. The $5–$10 target is configurable, in
  integer cents, and depends on verified funding.

**The full backend guide** (setup, environments, schema, Row Level Security,
Edge Functions, sync design, privacy, deletion, limitations and test results)
is in [docs/BACKEND.md](docs/BACKEND.md). What must be decided before a public
release is in [docs/PRIVACY_AND_RETENTION.md](docs/PRIVACY_AND_RETENTION.md).

**Connecting a real backend:** no hosted Supabase project exists yet, so the
published builds run with accounts switched off (the profile says so). The
project owner creates staging and production projects, applies the
migrations and functions, and builds with the publishable key:
`flutter build ... --dart-define-from-file=config/env/production.json`. The
steps are in [docs/BACKEND.md](docs/BACKEND.md#connect-a-hosted-project-project-owner).
Secret keys never go into the app; it refuses them.

## Phase 5: the Commercial Revenue Engine and MoneyBeats Business

Phase 5 builds what will fund listener rewards. Businesses (independent
musicians, labels, sponsors, audio companies, research organisations) buy
reviewed campaigns in **MoneyBeats Business**; each campaign's payment funds
its listener reward budget; listeners take part from the new **Earn** tab.

| MoneyBeats Business | Earn in the app |
| --- | --- |
| ![Business dashboard](docs/screenshots/phase5_business_dashboard.png) | ![Earn tab](docs/screenshots/phase5_earn_list.png) |

| Campaign builder with server quotes | Joining and completing a test campaign | Wallet stays at $0.00 |
| --- | --- | --- |
| ![Campaign builder](docs/screenshots/phase5_business_builder.png) | ![Completed](docs/screenshots/phase5_earn_completed.png) | ![Wallet](docs/screenshots/phase5_earn_wallet.png) |

*Screenshots from real browser runs against the local Supabase stack
(`business/scripts/e2e.cjs` and `tool/web_earn_e2e.js`), using sandbox test
campaigns.*

**What's included**

- **MoneyBeats Business** (`business/`, Next.js + TypeScript): business
  registration with email confirmation, organisations (reviewed by
  MoneyBeats before going live), team invitations with owner, manager and
  analyst roles, business terms, a campaign builder with live server quotes,
  sandbox or Stripe checkout, go live and pause, artist track upload, a
  dashboard and reports from recorded data only (daily, weekly, monthly, per
  campaign, CSV), transactions and receipts, two-step sign-in, and a pricing
  page with an illustrative economics simulator.
- **MoneyBeats admin console** (staff only, two-step sign-in required):
  business and campaign review, funding verification, reconciliation and
  refunds, participation review, pricing policies, partners, launch
  switches, the audit log and staff roles.
- **Campaign types:** sponsored personal listening (your own music, nothing
  uploaded), artist discovery (authorised tracks, fingerprinted by the
  server), audio evaluation (two Audio Studio settings), and research
  questions. Partner activities are prepared but off.
- **Pricing:** versioned policies, integer cents, 50% listener allocation by
  default ($10 × 100 participants = $2,000 campaign), suggested rewards of
  $5.00, $7.50 and $10.00, every fee disclosed. Prices are always computed
  on the server.
- **Payments:** Stripe in test mode. Checkout amounts come from the server;
  webhooks are verified against Stripe's signature scheme and re-checked
  with Stripe's API; events are processed once and in any order; refunds
  and disputes are handled; funds only fund rewards after finance confirms
  they've settled.
- **Funding and reservations:** joining reserves one funded slot in a locked
  transaction, so campaigns can never be oversubscribed or overspent (the
  database itself enforces it). Reservations expire and are released
  automatically.
- **Earn tab:** only campaigns that are open, funded and have a place left;
  filters for Personal Music, Artist Discovery, Audio Research, Sponsored
  Sessions and Optional Activities; plain consent before joining; the
  listen recorded by Listening Activity is submitted for the server's
  decision. Playback data can't prove attention, and the app says so.
- **Reward commitments, not money:** accepted completions are recorded as
  commitments from the sponsor's funded budget. They can't be withdrawn, the
  Wallet balance stays $0.00, and Phase 6 interfaces (`RewardLedgerService`,
  `WalletBalanceService`, `RewardSettlementService`) are in place but off.
- **Safety switches:** real-money campaigns, live payments and partners are
  off. The real-money switch only works in production, with final business
  terms, for a MoneyBeats administrator, and is audited.
- **Sandbox:** development and staging can create clearly labelled sandbox
  organisations and campaigns with test funding. They never count as revenue
  and can't exist in production.

**The full guide** (architecture, roles, campaign lifecycle, pricing, Stripe
and webhook setup, funding, partners, migrations, security, reporting,
sandbox, tests and the launch-readiness checklist) is in
[docs/COMMERCIAL.md](docs/COMMERCIAL.md).

## The web version

The whole app also runs in the browser, published with the website on Vercel at
**`/moneybeats`**. It's handy for trying MoneyBeats on any computer without
installing anything.

- **Your music stays in your browser.** Imported MP3s, artwork, waveforms and the
  library database are kept in the browser's own storage (IndexedDB) on your
  device. Nothing is uploaded, and there's still no account or server involved.
  MoneyBeats asks the browser to keep that storage, so the library survives
  restarts. Clearing the site's data in the browser removes it.
- **Same app, same code.** The library, import (several files at once, tags,
  artwork, duplicate and fake-file checks), player, queue, playlists, Studio
  presets and Wallet are the regular Flutter app. Only the storage, database and
  audio layers have web versions:
  - songs play from blob URLs
  - the database is SQLite compiled to WebAssembly ([sql.js](https://sql.js.org),
    MIT licence), saved in IndexedDB
  - Studio effects run in a Web Audio graph, and pitch runs in a small
    AudioWorklet of our own (`web/audio/pitch-shifter.js`), the full −12 to +12
    semitones
- **What's different on the web:**
  - There are no lock-screen controls.
  - The first visit needs the internet to load the app.

**Publishing a new web build** (after changing the app):

```bash
cd moneybeats
./tool/publish_web.sh      # builds for /moneybeats and copies it into ../public/moneybeats
```

Commit `public/moneybeats` and push. Vercel serves it with the website. Two
small settings in the website make that work: a rewrite in `next.config.ts`
(`/moneybeats` → `/moneybeats/index.html`) and an exclusion in `proxy.ts`, so the
website's sign-in check doesn't run for MoneyBeats files.

**Testing it in a real browser:**

```bash
npm install playwright                                  # once
node moneybeats/tool/web_e2e.js http://localhost:3000/moneybeats
```

The script runs 43 checks:
- **Import:** imports seven files through the browser's file picker; a fake MP3 is
  rejected and a renamed copy is spotted as a duplicate. The library shows tags
  and artwork.
- **Playback:** songs play from browser storage.
- **Studio, measured on the real audio output:**
  - Bass Boosted lifts bass against treble
  - Nightcore's 1.25× speed and +3 semitones combine (440 Hz → 523 Hz)
  - Lowest and Highest move the 440 Hz tone a full octave down and up
    (220 Hz and 880 Hz), with the original note gone, and Normal brings it back
  - reverb fills the gaps between beeps
  - Mute and Unmute reach the speakers
- **Reload:** the page is reloaded to check the library, the Studio sound and
  playback all come back.
- **Listening Activity:** a song played to its end counts as completed on the
  Activity tab and appears in Listening history.

**Testing accounts in a browser** (against the local Supabase stack):

```bash
cd moneybeats
supabase start && supabase functions serve        # in another terminal
flutter build web --release --base-href /moneybeats/ --no-web-resources-cdn \
  --dart-define-from-file=config/env/development.json -o /tmp/mb-web/moneybeats
(cd /tmp/mb-web && python3 -m http.server 8090 --bind 127.0.0.1) &
node tool/web_account_e2e.js http://127.0.0.1:8090/moneybeats/ http://127.0.0.1:54324
```

It signs up, confirms the email from the local inbox, checks the profile,
edits it, opens Connected devices and Privacy and data, reloads, signs out
and signs back in (21 checks). The published `/moneybeats` build has no
cloud settings, so accounts stay off there until a real project exists.

---

## Tech stack

| Area | Package | Version |
| --- | --- | --- |
| Framework | Flutter / Dart | 3.50.1 stable / 3.14 |
| UI | `material_ui`, `cupertino_ui` (Material and Cupertino now ship as packages) | 1.11 / 1.1 |
| State | `flutter_riverpod` | 3.5 |
| Playback | `just_audio` | 0.10.6 |
| Background + lock screen | `just_audio_background` (audio_service) | 0.0.1-beta.17 |
| Audio focus / interruptions | `audio_session` | 0.2.4 |
| Desktop playback backend | `just_audio_media_kit` (libmpv), vendored in `packages/` | 2.1 |
| Android equaliser | `AndroidEqualizer` (just_audio's `AudioPipeline`) | – |
| Android bass boost / reverb | `android.media.audiofx` via a MethodChannel | – |
| Waveforms (mobile) | `just_waveform` | 0.0.7 |
| File import | `file_picker` | 13.4 |
| Tags and artwork | `audio_metadata_reader` (pure Dart) | 1.8 |
| Storage | `sqflite` (mobile), `sqflite_common_ffi` (desktop) | 2.4 |
| Web storage and database | IndexedDB (`package:web`) and sql.js (SQLite in WebAssembly) through sqflite's own interface | 1.1 / 1.13 |
| Accounts and cloud | `supabase_flutter` (Auth, Postgres, Storage, Edge Functions) | 2.18.3 |
| Session storage | `flutter_secure_storage` | 11.2 |
| Backend | Supabase (Postgres 17, Auth, Storage, Deno Edge Functions), CLI 3.4 | – |

No Spotify or SoundCloud APIs and no advertising or tracking SDKs. Without
cloud settings in the build, there are no network calls at all.

**About the vendored desktop backend:** the audio engine is still the same
`just_audio` player from Phase 1, nothing was replaced. On Windows and Linux,
`just_audio_media_kit` is copied into `packages/just_audio_media_kit` (it's
public domain, under the Unlicense) with one small addition, `setAudioFilters`,
so MoneyBeats can own libmpv's `af` filter chain. The package's built-in pitch
option also writes to `af`, so it's switched off (`JustAudioMediaKit.pitch = false`)
and the Studio's chain handles pitch itself. Every Phase 1 playback test still
passes on the real engine.

---

## Setup

### Prerequisites

- Flutter **3.50.1 stable** (`flutter --version`)
- **Android:** Android Studio or the command-line tools, Android SDK Platform 36, JDK 17+
- **iOS:** a Mac with Xcode 16+ and CocoaPods
- **Windows:** Visual Studio 2022 with the "Desktop development with C++" workload
- **Linux (development only):** `sudo apt install libgtk-3-dev libmpv-dev`

### Run it

```bash
cd moneybeats
flutter pub get
flutter devices                 # find your phone, emulator or desktop
flutter run -d <device-id>      # e.g. an Android phone or emulator
```

Then tap **Import music**, pick some MP3s, play one and open the **Studio** tab.

### Build

```bash
flutter build apk --release --split-per-abi   # Android APKs (arm64-v8a for most phones)
flutter build appbundle                       # Android App Bundle for Google Play
flutter build ios                             # on a Mac
flutter build windows                         # on Windows
```

### Development helper: seed a library

Importing through the picker on an emulator or desktop can be fiddly, so a debug
flag imports every MP3 in a folder on first launch, through the normal import
pipeline:

```bash
flutter run -d linux --dart-define=MONEYBEATS_SEED_DIR=/path/to/mp3s
```

### Tests

```bash
flutter analyze
flutter test test/unit test/widget   # 183 unit and widget tests (7 more run against a local Supabase stack)

# Backend (needs Docker): see docs/BACKEND.md and docs/COMMERCIAL.md
supabase start
./tool/backend_test.sh           # 242 database + 22 function + 13 end-to-end tests (serves the functions itself)
./tool/cloud_app_test.sh         # the app's cloud and campaign code against the stack (7 tests; functions served)
node tool/web_earn_e2e.js        # the Earn tab in a browser (web build with local settings, 14 checks)

# MoneyBeats Business
cd business && npm install && npm test          # 8 unit tests
npm run build && node scripts/e2e.cjs           # 28 browser checks against the local stack
```

The unit tests use real MP3 fixtures (`test/fixtures`) with ID3 tags and embedded
artwork, plus an in-memory SQLite database. The widget tests drive the real app
UI with a fake audio engine. The Phase 2 tests cover:

- **Maths and validation:** semitone conversion, clamping, step snapping and NaN guards.
- **Presets:** JSON serialisation, every built-in preset's values, and the ten EQ presets.
- **Effect maths:** EQ interpolation, mapping to 5-band devices, the bass shelf,
  headroom, Android BassBoost and reverb parameters, and the desktop filter chain.
- **Database:** the preset repository (create, rename, duplicate, update, delete,
  default and per-song assignments), and the **v1 → v2 database upgrade keeping an
  existing Phase 1 library**.
- **AudioEffectsService:**
  - settings reach the engine, and rapid slider moves coalesce
  - compare and restore original
  - effects a device can't do are never sent
  - live capability changes
  - settings survive a restart, and the default profile is used at startup
  - song presets switch in and out, and apply-to-all clears them
- **Android capability detection** over a mocked MethodChannel, including honest notes
  when a device has no effects.
- **Waveforms:** MP3 frame loudness follows the real audio (bursts vs a steady tone),
  percentile normalisation, and extracting once, caching and reloading.
- **Listening:** media time vs real time.
- **Studio screen:** presets, compare, restore, the fine buttons, and the notes for
  unsupported effects.
- **Listening (Phase 3):**
  - **Basics:** coverage merging, progress vs seek vs loop vs gap, and clock-change
    detection.
  - **Sessions with a controlled clock:** full listens, pauses excluded, seeking
    forward, replayed sections, 2× speed, repeat-one loops, automatic queue
    moves, duplicate completion events, double finalization, unverified gaps,
    wall-clock changes, interruptions, crash recovery from the last checkpoint,
    brief skips, history off, clearing history and deleting one entry.
  - **Statistics:** totals, top lists, hours, streaks, comparisons and the year
    chart.
  - **Rewards:** campaign rules, and that a local preview never credits money.
  - **Database:** the **v1 → v3 upgrade** carrying a Phase 1 listen over.
- **Activity screens:** the empty state, real statistics, period switching,
  history search, filters, play, swipe-delete, the live session panel and the
  privacy switch.
- **The web storage path:** importing into browser-style storage, run on the VM with an
  in-memory store. Tags read from memory match the disk version, temporary copies are
  cleaned up, and waveforms and deletions go through the same store.

**On-device integration tests** run the real audio engine with real imported files.

`integration_test/playback_test.dart`:
- Every playback control: play, pause, seek, next, previous, jump, shuffle, repeat
  all/one/off, volume, auto-advance, play next, add to queue, reorder, remove, and
  end of queue followed by a restart.
- Every lifecycle event.
- A full app flow from the Library to Now Playing.

`integration_test/listening_test.dart` measures listening on the real engine with
a real stopwatch: a full listen, 2× speed, seeking forward, a pause, and repeat
one.

`integration_test/studio_audio_test.dart` records what the app **actually plays**
and measures it with a Goertzel filter (Linux, through a PulseAudio null sink and
`parec`).

```bash
# Desktop (fixtures are read from test/fixtures)
flutter test integration_test -d linux      # or -d windows (playback_test only)

# Android: copy the fixtures into the app's own folder first
adb shell mkdir -p /sdcard/Android/data/com.moneybeats.moneybeats/files/fixtures
adb push test/fixtures/. /sdcard/Android/data/com.moneybeats.moneybeats/files/fixtures/
flutter test integration_test/playback_test.dart -d <android-device-id> \
  --dart-define=MB_FIXTURES=/sdcard/Android/data/com.moneybeats.moneybeats/files/fixtures
```

For the Studio audio test on Linux, start PulseAudio with a null sink first:

```bash
pulseaudio -D --exit-idle-time=-1
pactl load-module module-null-sink sink_name=moneybeats_null
pactl set-default-sink moneybeats_null
flutter test integration_test/studio_audio_test.dart -d linux
```

---

## Architecture

```
moneybeats/
├── android/ ios/ windows/       Platform projects (linux/ is a development target)
├── assets/                      Fonts and the in-app logo
├── lib/
│   ├── main.dart                Start-up (audio, effects, storage, database, providers)
│   ├── core/
│   │   ├── theme/               Colour tokens and ThemeData
│   │   ├── constants/           App constants, spacing, radii and breakpoints
│   │   ├── utilities/           Formatters, PlatformCapabilities
│   │   ├── navigation.dart      Tabs, per-tab navigators, navigation helpers
│   │   └── providers.dart       Root providers: database, storage, audio, effects, repositories
│   ├── platform/                Where bytes live: files on phones and desktops, IndexedDB in
│   │                            browsers (MediaStore), the web database (sql.js) and Web Audio
│   ├── models/                  Track, Playlist, Album, Artist, playback state and lifecycle,
│   │                            LibraryQuery, audio_effects.dart (settings, presets, capabilities)
│   ├── repositories/            SQLite (AppDatabase) and the track, playlist, settings,
│   │                            listening session and audio preset repositories
│   ├── services/
│   │   ├── audio_service.dart            The single audio engine (interface + just_audio implementation)
│   │   ├── audio_effects_service.dart    The Studio's source of truth: settings, presets, A/B, engine sync
│   │   ├── platform_audio_processor.dart Processor interface, speed-only fallback, effect maths
│   │   ├── android_audio_processor.dart  Android EQ, BassBoost and EnvironmentalReverb
│   │   ├── mpv_audio_processor.dart      Desktop libmpv filter chain
│   │   ├── waveform_service.dart         Real waveforms (PCM or MP3 frame loudness), cached
│   │   ├── import_service.dart           File picker, tag/artwork extraction, importing
│   │   ├── free_music/                   Internet Archive search, license checks and downloads
│   │   ├── storage_service.dart          App-managed music, artwork, waveform and database folders
│   │   ├── listening/                    ListeningActivityService (the engine), validation,
│   │   │                                 coverage map, statistics
│   │   ├── rewards/                      Reward eligibility (a preview that never pays)
│   │   └── playback_session_keeper.dart  Saves and restores the queue and settings
│   ├── features/
│   │   ├── home/                Home screen
│   │   ├── search/              Search screen and search state
│   │   ├── library/             Library, album/artist/playlist pages, playlists, importing
│   │   ├── player/              Now Playing, mini player, desktop player bar, controls,
│   │   │                        queue, playback state and coordinator
│   │   ├── studio/              Audio Studio screen, controls, presets and providers
│   │   ├── activity/            Listening Activity dashboard, history, privacy sheet
│   │   └── wallet/              Wallet screen
│   └── widgets/                 Shared widgets: app shell, artwork, track rows, waveform, logo
├── packages/just_audio_media_kit/  Vendored desktop backend (adds setAudioFilters)
├── web/                         The web shell (index.html, icons, sql.js)
├── tool/                        publish_web.sh (build for Vercel) and web_e2e.js (browser test)
├── test/                        Unit and widget tests (+ MP3 fixtures)
├── integration_test/            On-device tests with the real audio engine
├── branding/                    Logo source and icon generator
├── pubspec.yaml
└── README.md
```

### Layers

```
 Features and widgets (screens, feature state)
   │  watch / call
   ▼
 Services (AudioPlayerService, AudioEffectsService, WaveformService,
           MusicImportService, ListeningTracker, SessionKeeper)
   │  use                                   │  drives
   ▼                                        ▼
 Repositories (AppDatabase / SQLite)    PlatformAudioProcessor
 StorageService (files) · Models        (Android / libmpv / speed-only)
```

- **One audio engine.** `audioPlayerServiceProvider` holds a single
  `JustAudioPlayerService` (one `just_audio` `AudioPlayer`) for the whole app.
  UI code only sees the `AudioPlayerService` interface, so the engine can be
  replaced or faked in tests. State flows out as streams: status, queue, position,
  volume, lifecycle events, errors and exact durations.
- **One source of truth for effects.** `AudioEffectsService` owns the Studio's
  state. The UI reads it and calls its methods, and only the service talks to the
  engine:
  - speed goes to the player; pitch goes to the player on Android and to the
    Studio's own audio chain on desktop and web
  - EQ, bass and reverb go to the platform's `PlatformAudioProcessor`
  - headroom goes to the player's effects gain, kept separate from your volume
  - rapid slider moves coalesce into the latest value, so nothing queues up
- **Non-destructive.** Effects are applied while the audio plays. Imported files
  are never re-encoded or modified.
- **Capability detection.** Each processor publishes `AudioEffectsCapabilities`
  (and updates them live, e.g. when Android's equaliser bands become known). The
  service strips anything unsupported before it reaches the engine, and the
  Studio shows a note instead of a control.
- **Platform audio.** `AudioBootstrap` sets up `just_audio_background` on Android
  and iOS (notification, lock screen, headset buttons), `just_audio_media_kit` on
  Windows and Linux, and an `audio_session` configured for music. Android's
  `AndroidEqualizer` sits in the player's `AudioPipeline`.
- **Storage.** Imported files live in the app's private support folder
  (`%LOCALAPPDATA%\MoneyBeats` on Windows). The database stores file names
  *relative* to that folder because iOS moves app containers between installs.
  Waveforms are cached as small JSON files in `waveforms/`.
- **Database (schema v2).**
  - Tables: `tracks`, `playlists`, `playlist_tracks` (ordered, with cascading
    deletes), `listening_sessions` (now with `media_ms`), `settings`,
    `audio_presets` and `track_audio_presets`.
  - Upgrading from Phase 1 only adds things, so existing libraries are kept.
  - Repositories broadcast changes, and providers reload automatically.
- **Coordinator.** `PlaybackCoordinator` (features/player) restores the last session once the library
  loads, keeps queued songs in sync with library edits, stores exact durations
  from the decoder, and runs the listening tracker and session keeper.
- **Navigation.** Each tab has its own navigator, so album, artist and playlist
  pages open inside the tab while the mini player and navigation stay visible.
  Now Playing opens above everything with a slide-up route and a Hero artwork
  transition. The Studio is its own tab, and Now Playing's sliders button opens it.

### How each engine applies effects

- **Android:**
  - Pitch and speed use ExoPlayer (`setPitch` / `setSpeed`).
  - The 10-band curve is sampled at the device's own equaliser bands and clamped
    to its range.
  - Bass uses the native BassBoost when the device has one (strength 0 to 1000);
    otherwise it becomes a low shelf on the equaliser.
  - Reverb uses EnvironmentalReverb on the player's audio session.
- **Windows / Linux:** a single FFmpeg filter graph in libmpv's `af` property:
  - pitch: `aresample`, `asetrate`, `aresample`, `atempo`
  - headroom: `volume`
  - EQ: ten `equalizer` stages
  - bass: a `bass` shelf at 160 Hz
  - reverb: two power-normalised `aecho` stages
  - limiter: `alimiter`

  When nothing is changed, the chain is empty.
- **Web:** one Web Audio graph behind the player's `<audio>` element:
  - speed: the browser's own `playbackRate`, with pitch kept
  - pitch: an AudioWorklet (`web/audio/pitch-shifter.js`). A phase-locked
    phase vocoder stretches the song in time by the pitch factor (each note's
    spectral peak carries its phase on smoothly, with the bins around it
    locked to it, so held notes stay steady), then a windowed-sinc resampler
    plays it back at the matching speed, which restores the length and moves
    the pitch. Drum hits take their phases straight from the song so they
    stay punchy, and anything that would land above the audible range is
    filtered out first. At 0 semitones it gives back the untouched song (about
    85 ms later), so moving the slider through 0 never skips or clicks. If a
    browser can't load it, the Studio says pitch isn't available there and
    everything else keeps working.
  - EQ: ten peaking filters; bass: a low shelf at 160 Hz
  - reverb: a convolution with a generated room
    (`lib/services/reverb_impulse.dart`): early reflections sized to the room,
    then a tail that builds up smoothly and loses its highs faster than its
    lows. The room carries the same energy as the dry sound, so the mix
    slider sets how much space you hear.
  - limiter: a fast compressor
  - the audio context asks for playback-sized buffers, which keeps the sound
    smooth on slower phones
- **iOS:** AVPlayer handles speed (with pitch kept). Pitch, EQ, bass and reverb
  need an AVAudioEngine-based player, see the roadmap.

---

## Verification status

**Checked in the development environment:**

- `flutter analyze`: no issues
- `flutter test`: **168** unit and widget tests passing (Phase 4 added 17 sync
  tests and 7 account-screen tests)
- Phase 4 backend, all against a local Supabase stack:
  - 78 database tests (pgTAP) with two accounts: Row Level Security, grants,
    assessment rules, versions, tombstones, rate limits, account deletion
  - 10 Edge Function unit tests and 12 end-to-end tests (real email
    confirmation through Mailpit, cross-account checks, device removal
    ending sessions, export, deletion)
  - 6 tests of the app's own Supabase code and sync engine (two accounts,
    two devices)
  - 21 browser checks of the account screens (`tool/web_account_e2e.js`):
    sign-up, email link, profile, edits, devices, privacy, reload, sign-out
    and sign-in
- Phase 4 builds: the Android release APK and the Linux desktop build both
  build (on this restricted build machine with `MONEYBEATS_OFFLINE_BUILD=1`,
  see `android/build.gradle.kts`).
- Re-run after Phase 4 on Linux with the real engine: `playback_test` and
  `studio_audio_test` pass. `listening_test`'s real-time checks currently fail
  on this machine because its virtual audio sink plays slow (a 6.0 s clip takes
  7.9 s even with `paplay`). The Phase 3 checkpoint fails the same way on it,
  so this is the machine, not Phase 4; those checks passed five runs in a row
  during Phase 3, and the listening rules stay covered by the
  controlled-clock unit tests.
- Phase 4 still needs real devices and a hosted project: email links opening
  the Android and iOS apps, Keystore and Keychain on devices, a hosted
  project's email delivery and redirects
- `integration_test/listening_test.dart`: passing on Linux with the real engine
  (libmpv) and a real stopwatch, five runs in a row:

| Real-engine listening check | Real playback time | Unique song content | Result |
| --- | --- | --- | --- |
| Full listen, 6.05 s tone | 6.00 s | 6.05 s (100%) | completed |
| 2× speed | 2.99–3.05 s | 6.05 s (100%) | completed |
| 1 s, then seek to 5 s | 2.01–2.11 s | 2.01–2.12 s | skipped (ended below threshold) |
| 1.5 s, pause 2 s, 1.5 s | 2.92–3.05 s | about 3 s | skipped; the pause isn't counted |
| Repeat one for 8 s | — | — | two sessions: 100% completed, then about 33% |

  This test found and fixed four real-engine issues:
  - startup time counted as listening
  - position jitter treated as seeks
  - the song's last moment not credited
  - loops that libmpv reports late

- `integration_test/playback_test.dart`: passing on the **Linux desktop** with the real
  engine and real imported MP3s, five runs in a row. It covers every Phase 1
  control and every lifecycle event.
- `integration_test/studio_audio_test.dart`: passing on Linux, measured from the real
  audio output:

| Check | Measured | Expected |
| --- | --- | --- |
| Pitch +2 st on a 440 Hz tone | 494.0 Hz | 493.9 Hz |
| Pitch −12 st | 220.0 Hz | 220 Hz |
| Speed 1.5× keeps the pitch | 440.0 Hz | 440 Hz |
| Speed 1.5×, beep spacing | 670 ms | 667 ms |
| Slowed preset (−2 st, 0.85×) | 392.0 Hz | 392 Hz |
| EQ: treble up, bass down | +24.0 dB treble vs bass | strong tilt |
| Bass boost +12 dB | +10.8 dB bass vs treble | ≈ +12 dB shelf |
| Reverb fills the gaps between beeps | −17 dB wet vs −111 dB dry | audible tail |
| Compare original with pitch +5 kept | 440.0 Hz | 440 Hz |
| Big EQ boost, peak level | under full scale (test requires < 99%) | no clipping |

- **Web:** `tool/web_e2e.js` passes all 46 checks in Chromium against the
  published build (`public/moneybeats`, served locally):

| Check | Measured |
| --- | --- |
| Import | 7 files picked: 6 added, the renamed copy spotted as a duplicate, the fake MP3 rejected |
| Playback | from browser storage (blob URL) |
| Bass Boosted | +20.3 dB bass vs treble, peak well under full scale |
| Nightcore speed | 1.25×, still 441 Hz |
| Highest / Lowest pitch | 877.5 Hz / 220.7 Hz, the original note gone |
| Held note while pitch-shifted | level steady to 0.02 dB (880 Hz) and 0.06 dB (220 Hz) |
| Reverb in the gaps between beeps | −120 dB dry, −24 dB wet (tail 10 dB under the beeps) |
| Mute from Now Playing | −8.8 dB → silence, back again on Unmute |
| After a reload | library, Studio sound and playback all restored |
| Listening Activity | a song played to the end counted as completed and listed in history |

- **Android:** release APKs build with the Kotlin effects bridge and the
  `MODIFY_AUDIO_SETTINGS` permission.
- **Linux:** the release build runs, and the app was exercised by hand (Studio,
  presets, compare, waveform seeking, phone and desktop layouts).

**Needs testing on real hardware** (no phone, emulator, Mac or Windows machine
was available in this environment):

- **Android at runtime:**
  - pitch, the equaliser's device bands, BassBoost and EnvironmentalReverb on a real phone
  - the PCM waveform
  - the Studio's capability notes on different devices
- **Android reverb in particular:** EnvironmentalReverb is created on the player's
  audio session. Some phones only offer it as an *auxiliary* effect, where it may
  stay quiet. If that happens, attach it through ExoPlayer's `setAuxEffectInfo`
  (listed under next steps).
- **Windows:** the same libmpv filter chain as Linux, so it should behave the same,
  but it hasn't been run yet.
- **iOS:** build and run, speed control, and the "not available yet" notes.

## Platform notes and remaining requirements

**Android**
- `res/raw/keep.xml` stops release builds from stripping resources that are looked
  up by name at runtime (the notification icon and audio_service's notification
  buttons). Keep it if you add more by-name resources.
- `minSdk` 24, `targetSdk` 36. Background playback uses a `mediaPlayback`
  foreground service (`AudioService`) and `MainActivity` extends
  `AudioServiceActivity`. It also registers the `moneybeats/audio_effects` channel.
- `MODIFY_AUDIO_SETTINGS` is declared for the audio effects (no prompt needed).
- Audio effects vary by phone maker. The Studio adapts to the bands and effects
  each phone reports.
- Media notifications don't need the notification permission prompt.
- Release builds are currently signed with the debug key (Flutter's default). Add
  a real keystore before publishing to Google Play.
- The application ID is `com.moneybeats.moneybeats`; change it before the first
  store release if you'd like a different one.

**iOS**
- `UIBackgroundModes: audio` is set in `Info.plist`, and the deployment target is
  iOS 15 (file_picker needs 14+).
- On a Mac: `cd ios && pod install`, open `Runner.xcworkspace`, pick your signing
  team, then `flutter run`.
- MP3s are picked through the Files app document picker, so no media-library
  permission is needed.
- The Studio offers speed today; pitch, EQ, bass and reverb show a friendly
  "not available on iOS yet" note.

**Windows**
- Playback uses libmpv via `media_kit_libs_windows_audio`, which downloads libmpv
  during the first build (internet needed for that build only). Its FFmpeg
  includes the filters the Studio uses. If a build ever doesn't, the Studio
  notices and switches those controls off.
- SQLite is bundled automatically by the `sqlite3` package's build hook.
- Windows media overlay controls (SMTC) are not wired up yet; playback continues
  while the window is minimised, and media keys work while it is focused.

**Web**
- Tested in Chromium. Firefox and Safari support everything the app uses
  (IndexedDB, WebAssembly, Web Audio) but haven't been run yet.
- Browsers keep the library per site and per browser profile. A private window
  starts empty and forgets everything when it closes.
- Large libraries are fine: browsers give a site a big share of free disk space,
  and MoneyBeats asks for its storage to be kept.

**Listening tracking**
- Tested on the real engine on Linux (libmpv) and in unit and widget tests.
- Still needs real-device testing:
  - Android background playback with the screen off and locked
  - Bluetooth and headset controls, and phone calls (interruptions)
  - iOS background audio
  - Windows
- **Web:** the same engine runs in the browser, with history in IndexedDB.
  Browsers may pause audio in background tabs on some phones.
- Audio output changes are recorded where `audio_session` reports them (Android
  and iOS).

**Linux (development target)**
- Needs `libgtk-3-dev` and `libmpv-dev`.
- For fully offline builds, set `MONEYBEATS_OFFLINE_BUILD=1` to skip media_kit's
  mimalloc download.
- On virtual displays with software OpenGL, Impeller can draw gradients with a hard
  edge. Run with `FLUTTER_ENGINE_SWITCHES=1 FLUTTER_ENGINE_SWITCH_1=enable-impeller=false`
  there (debug and profile builds). Real GPUs are fine.

**Desktop shuffle**
- The desktop backend can't take a custom shuffle order, so on Windows and Linux
  MoneyBeats shuffles by reordering the queue itself (the current song keeps
  playing from the same spot after a brief reload) and restores the original order
  when shuffle is turned off. Android and iOS use the engine's native shuffle.

---

## Branding

The logo source lives in `branding/moneybeats_logo_source.webp`. Every icon and
splash image is generated from it:

```bash
python3 branding/generate_icons.py    # needs Pillow: pip install pillow
```

| Output | Where |
| --- | --- |
| In-app logo | `assets/brand/moneybeats_logo.png` (`AppLogoMark` widget) |
| Android launcher icon | adaptive icon (dark background + logo), legacy PNGs, and a monochrome layer for Android 13+ themed icons |
| Android notification icon | `drawable-*/ic_stat_moneybeats.png` (white silhouette) |
| Android splash | logo on `#0C0E14`, plus the Android 12+ system splash colour |
| iOS app icon and launch screen | `AppIcon.appiconset`, `LaunchImage.imageset`, dark `LaunchScreen.storyboard` |
| Windows icon | `windows/runner/resources/app_icon.ico` |

Swap in a new source file and re-run the script to rebrand everything at once.

**Colours (Phase 2 blue design system)**

| Token (`AppColors`) | Value | Used for |
| --- | --- | --- |
| `primary` | `#3478F6` | buttons, selected states, sliders |
| `electric` | `#2563EB` | the deep end of the brand gradient |
| `ice` | `#67C8FF` | highlights and the bright end of the gradient |
| `background` | `#0C0E14` | app background, icons and splash |
| `backgroundSecondary` | `#121722` | panels and gradients |
| `surfaceRaised` | `#1B2230` | cards, preset tiles, chips |
| `textPrimary` | `#F5F7FA` | main text |
| `textSecondary` | `#929BAA` | secondary text |

---

## Roadmap

- **Next for the Studio:**
  - Try the APK on a few Android phones and confirm pitch, the equaliser, bass and
    reverb on each.
  - If reverb is quiet on a phone, attach EnvironmentalReverb as an auxiliary effect
    through ExoPlayer.
  - Run the desktop build on Windows.
  - Bring pitch, EQ, bass and reverb to iOS with an AVAudioEngine-based player
    (for example `flutter_soloud`, or a small native AVAudioUnitTimePitch / EQ / reverb chain).
- **Next for Listening Activity:**
  - Confirm background tracking on Android and iOS devices: screen off, lock
    screen, Bluetooth, calls.
- **Next for accounts:**
  - Create the staging and production Supabase projects, set up email
    delivery and redirect URLs, and deploy the migrations and functions.
  - Try sign-up links and password reset on real Android and iOS phones.
  - Switch on Google and Apple sign-in once their credentials exist.
  - Publish the privacy policy and a public account-deletion page.
- **Next for the commercial side** (see the launch checklist in
  [docs/COMMERCIAL.md](docs/COMMERCIAL.md#launch-readiness)):
  - deploy MoneyBeats Business as its own Vercel project and set up Stripe
    in test mode on a staging project
  - final business terms, payment provider approval, partner agreements and
    validated pricing before any real-money campaign
- **Phase 6 (wallet):** a reward ledger that settles campaign commitments,
  wallet balances and payouts, with their own legal and provider review.
