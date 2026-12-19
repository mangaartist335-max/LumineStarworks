# Third-party notices

BuildBrief (the website in this folder and the mobile app in `apps/mobile`) is made by Lumine StarWorks and is built on open-source software. Every package below is used under its own licence. Each package's full licence text is installed with it (`node_modules/<package>/LICENSE`) and is available from its source repository.

This file covers BuildBrief only. The `connected/` folder in this repository is a separate project and isn't included here.

_Generated from the installed packages on December 5, 2026 (`npm ls --omit=dev`). Regenerate it whenever dependencies change._

## Website: direct dependencies

| Package | Version | Licence | Source |
|---|---|---|---|
| `@anthropic-ai/sdk` | 0.128.0 | MIT | https://github.com/anthropics/anthropic-sdk-typescript |
| `@supabase/ssr` | 0.12.7 | MIT | https://github.com/supabase/ssr |
| `@supabase/supabase-js` | 2.117.1 | MIT | https://github.com/supabase/supabase-js |
| `acorn` | 8.18.0 | MIT | https://github.com/acornjs/acorn |
| `clsx` | 2.1.1 | MIT | https://github.com/lukeed/clsx |
| `lucide-react` | 1.47.0 | ISC | https://github.com/lucide-icons/lucide |
| `next` | 16.4.6 | MIT | https://github.com/vercel/next.js |
| `react` | 19.2.8 | MIT | https://github.com/react/react |
| `react-dom` | 19.2.8 | MIT | https://github.com/react/react |
| `stripe` | 23.1.0 | MIT | https://github.com/stripe/stripe-node |
| `tailwind-merge` | 3.7.0 | MIT | https://github.com/dcastil/tailwind-merge |
| `zod` | 4.6.7 | MIT | https://github.com/colinhacks/zod |

All production packages the website uses, including indirect ones (48 packages): MIT (32), Apache-2.0 (6), ISC (3), LGPL-3.0-or-later (2), Unlicense (1), 0BSD (1), Apache-2.0 AND LGPL-3.0-or-later AND MIT (1), CC-BY-4.0 (1), BSD-3-Clause (1).

**For review:** the website's image optimisation uses `sharp`, which loads `libvips` (`@img/sharp-libvips-*`, LGPL-3.0-or-later). It runs unmodified on the server only and isn't sent to visitors' devices. LGPL software used this way is common, but please confirm it with your legal adviser before relying on this note.

## Mobile app: direct dependencies

| Package | Version | Licence | Source |
|---|---|---|---|
| `@expo/vector-icons` | 15.1.1 | MIT | https://github.com/expo/vector-icons |
| `@react-native-async-storage/async-storage` | 2.2.0 | MIT | https://github.com/react-native-async-storage/async-storage |
| `@react-native-community/netinfo` | 12.0.1 | MIT | https://github.com/react-native-netinfo/react-native-netinfo |
| `@react-native-community/slider` | 5.2.1 | MIT | https://github.com/callstack/react-native-slider |
| `@supabase/supabase-js` | 2.119.2 | MIT | https://github.com/supabase/supabase-js |
| `expo` | 58.0.26 | MIT | https://github.com/expo/expo |
| `expo-audio` | 58.0.12 | MIT | https://github.com/expo/expo |
| `expo-clipboard` | 58.0.4 | MIT | https://github.com/expo/expo |
| `expo-constants` | 58.0.16 | MIT | https://github.com/expo/expo |
| `expo-device` | 58.0.5 | MIT | https://github.com/expo/expo |
| `expo-file-system` | 58.0.14 | MIT | https://github.com/expo/expo |
| `expo-haptics` | 58.0.8 | MIT | https://github.com/expo/expo |
| `expo-linear-gradient` | 58.0.4 | MIT | https://github.com/expo/expo |
| `expo-linking` | 58.0.17 | MIT | https://github.com/expo/expo |
| `expo-notifications` | 58.1.9 | MIT | https://github.com/expo/expo |
| `expo-router` | 58.0.32 | MIT | https://github.com/expo/expo |
| `expo-secure-store` | 58.0.3 | MIT | https://github.com/expo/expo |
| `expo-sharing` | 58.0.23 | MIT | https://github.com/expo/expo |
| `expo-splash-screen` | 58.0.14 | MIT | https://github.com/expo/expo |
| `expo-status-bar` | 58.0.5 | MIT | https://github.com/expo/expo |
| `expo-system-ui` | 58.0.7 | MIT | https://github.com/expo/expo |
| `expo-web-browser` | 58.1.0 | MIT | https://github.com/expo/expo |
| `react` | 19.3.0 | MIT | https://github.com/react/react |
| `react-dom` | 19.3.0 | MIT | https://github.com/react/react |
| `react-native` | 0.88.1 | MIT | https://github.com/react/react-native |
| `react-native-gesture-handler` | 3.3.0 | MIT | https://github.com/software-mansion/react-native-gesture-handler |
| `react-native-reanimated` | 4.7.1 | MIT | https://github.com/software-mansion/react-native-reanimated |
| `react-native-safe-area-context` | 5.11.1 | MIT | https://github.com/appandflow/react-native-safe-area-context |
| `react-native-screens` | 4.30.1 | MIT | https://github.com/software-mansion/react-native-screens |
| `react-native-url-polyfill` | 4.0.0 | MIT | https://github.com/charpeni/react-native-url-polyfill |
| `react-native-web` | 0.21.4 | MIT | https://github.com/necolas/react-native-web |
| `react-native-webview` | 14.0.1 | MIT | https://github.com/react-native-webview/react-native-webview |
| `react-native-worklets` | 0.13.0 | MIT | https://github.com/software-mansion/react-native-reanimated |

All production packages the mobile app uses, including indirect ones (115 packages listed by npm): MIT (112, including two nested Expo Router packages whose licence files say MIT), 0BSD (1), ISC (1), Apache-2.0 (1).

React Native and Expo also include native code for iOS and Android under their own open-source licences. Those notices ship with the native builds that Expo produces.

## Fonts

- **Geist** and **Geist Mono** by Vercel, under the SIL Open Font License 1.1. The website loads them with `next/font`, which downloads them at build time and serves them from BuildBrief's own domain (visitors' browsers don't contact Google Fonts).
- The mobile app uses the phone's system fonts.

## Icons

- **Lucide** (`lucide-react`), ISC licence: the website's icons.
- **Ionicons** through `@expo/vector-icons`, MIT licence: the mobile app's icons.

## Sounds

- Website: interface sounds are synthesised live in the browser with the Web Audio API (`lib/sfx.ts`). No audio files are used.
- Mobile app: the sound files are generated in-house by `apps/mobile/scripts/generate-sounds.mjs` from the same notes. No third-party audio is used.

## Images

- The BuildBrief logo, app icons and illustrations were made for BuildBrief.
- The screenshots on the homepage (`public/screenshots/`) are BuildBrief's own app screens, made from the store screenshots in `apps/mobile/store/screenshots`.
- The sample blueprint (`/sample`) and the homepage example ("Bubble Pop") were written by the BuildBrief team as illustrations. They aren't real customer projects.

## Services (not software that ships)

BuildBrief uses these services under their own commercial terms, not open-source licences: Supabase (accounts and database), Vercel (hosting), Anthropic (the Claude AI models), Stripe (payments), and Expo/Apple/Google (mobile builds and notifications). See the Privacy Policy for what each one receives.

## AI-generated content

Blueprints and built apps are created by Anthropic's Claude models from each user's own description. Under Anthropic's Commercial Terms, the customer owns those outputs, and BuildBrief's Terms of Service pass that ownership on to the user. Similar ideas can lead to similar results, and the Terms say a result may not be unique and should be reviewed before people rely on it.
