# BuildBrief: Samsung Galaxy Store listing

Everything to fill in on the Samsung Seller Portal (https://seller.samsungapps.com)
for the Android version of BuildBrief: the native phone app in `apps/mobile`.

Every claim below matches what the app does today. If a feature, limit or price
changes, update this listing too.

## App file

- **Package name:** `com.buildbrief.app`
- **Upload:** the signed release APK (`buildbrief-1.0.0.apk`).
- **Signing key:** keep `buildbrief-release.keystore` and its password safe and
  private. Every future update must be signed with the same key, or Samsung
  won't accept it as an update.

## App title

BuildBrief

## Short description (if asked)

Describe an app, website or game in your own words. BuildBrief's AI plans it out and builds a working prototype you can play with.

## Description

BuildBrief turns your idea into a working app.

Write what you want to make in plain words. No coding needed. BuildBrief's AI (Anthropic's Claude) writes a clear blueprint: what it is, who it's for, the main features, the screens, how people will use it, and a step-by-step build checklist. Then, with one tap, it builds a working prototype you can try right away on your phone.

What you can do:
• Get a complete blueprint for an app, website or game
• Start from ready-made templates, or from your own idea
• Build a playable prototype from your blueprint in about a minute or two
• Let BuildBrief fix it for you if something in the prototype breaks
• Track your progress with a build checklist
• Share your app as a file, or export your blueprint and developer files
• Use the same account on your phone and on the BuildBrief website: your projects sync automatically

Free plan: 5 blueprints and 5 app builds a day. Optional Pro and Pro+ plans with higher daily limits are available on the BuildBrief website.

Good to know: blueprints and apps are written by AI and can contain mistakes, so check anything important. Built apps are prototypes: a fast, working first version of your idea. You must be 16 or older to create an account.

BuildBrief is made by Lumine StarWorks.

## Category

Productivity (or Tools, if Productivity isn't offered)

## Tags (if asked)

app builder, no code, AI, prototype, ideas, planner

## Screenshots

`screenshots/` holds phone screenshots (1080 × 1920), in upload order. The
projects and the account "Alex" shown in them are examples created for the
screenshots, not real customers.

## Icon

512 × 512 PNG: `apps/mobile/assets/icon.png`, resized (`store/samsung/icon-512.png`).

## Links and contact

- Privacy policy: https://buildbrief-beta.vercel.app/privacy
- Support email: mangaartist335@gmail.com
- Website: https://buildbrief-beta.vercel.app
- Copyright: © 2026 Lumine StarWorks

## Pricing and declarations

- **Price:** Free.
- **In-app purchases:** none. The phone app doesn't sell anything. Pro and Pro+
  are bought only on the BuildBrief website.
- **Ads:** none.
- **Age rating:** answer Samsung's questionnaire for a productivity tool. People type
  their own ideas and the AI generates text and simple apps from them. People don't
  chat with each other in the app, and there's no public feed. An email account is
  required. The Terms of Service require users to be 16 or older.
- **Permissions:** internet and network status (to sync projects), vibration
  (the gentle taps when you press things) and notifications. The notifications
  permission comes with the notifications library; this version never shows a
  permission pop-up, because push notifications turn on once an Expo push
  project is set up. It doesn't use the camera, microphone, location, contacts,
  fingerprint or "draw over other apps".

## Before you submit

Install the APK on an Android phone, sign in, open a project and play a built
app. Samsung reviewers will do the same, so it's worth a quick check first.
