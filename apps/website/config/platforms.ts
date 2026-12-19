// What BuildBrief offers on each platform, honestly. A platform only shows a
// native download when a real, validated release exists (see lib/releases.ts);
// everything else points to the web app, which works today.
import type { InstallerRelease, PlatformId } from "@/lib/release-info";
import { loadWindowsRelease } from "@/lib/releases";

export type NativeStatus = "available" | "coming-soon" | "not-available";

export interface PlatformEntry {
  id: PlatformId;
  label: string;
  /** Headline for the platform's panel. */
  title: string;
  summary: string;
  nativeStatus: NativeStatus;
  /** Plain-language note about the native app. */
  nativeNote: string;
  release: InstallerRelease | null;
  /** How to use (and optionally install) the web app on this platform. */
  webSteps: string[];
}

/** Read once per build; every page shows the same release. */
export async function getPlatforms(env: Record<string, string | undefined> = process.env): Promise<PlatformEntry[]> {
  const { release: windows } = await loadWindowsRelease(env);
  return [
    {
      id: "windows",
      label: "Windows",
      title: "BuildBrief for Windows",
      summary: windows
        ? "Install the BuildBrief desktop app, or keep using it in your browser."
        : "Use the full BuildBrief app in Microsoft Edge or Google Chrome today, and install it as an app with its own window.",
      nativeStatus: windows ? "available" : "coming-soon",
      nativeNote: windows
        ? "The setup wizard adds BuildBrief to your Start menu, and BuildBrief keeps itself up to date. Your projects stay in sync with the web."
        : "A downloadable Windows installer (BuildBrief-Setup.exe) isn't released yet. When it is, it will appear right here with its version, size and checksum.",
      release: windows,
      webSteps: [
        "Open BuildBrief in Microsoft Edge or Google Chrome.",
        "Select Install app in BuildBrief, or the install icon in the address bar.",
        "BuildBrief opens in its own window, with a Start menu shortcut.",
      ],
    },
    {
      id: "macos",
      label: "macOS",
      title: "BuildBrief on a Mac",
      summary: "BuildBrief runs in Safari, Chrome and Edge on your Mac. No download needed.",
      nativeStatus: "not-available",
      nativeNote: "There isn't a separate Mac app. The web app is the complete BuildBrief experience.",
      release: null,
      webSteps: [
        "Open BuildBrief in Safari, Chrome or Edge.",
        "In Safari, choose File → Add to Dock to give it its own window (Chrome and Edge: Install app).",
        "Sign in, and your projects are ready on every device.",
      ],
    },
    {
      id: "web",
      label: "Web",
      title: "BuildBrief in your browser",
      summary: "The complete BuildBrief app: describe ideas, get blueprints, build and play apps, and manage your plan.",
      nativeStatus: "available",
      nativeNote: "Nothing to install. It works in current versions of Chrome, Edge, Safari and Firefox.",
      release: null,
      webSteps: [
        "Open BuildBrief and create a free account.",
        "Describe your first idea in your own words.",
        "Get your blueprint, then select Build App to play it.",
      ],
    },
    {
      id: "android",
      label: "Android",
      title: "BuildBrief on Android",
      summary: "Use BuildBrief in Chrome on your Android phone or tablet, and add it to your home screen.",
      nativeStatus: "coming-soon",
      nativeNote: "A native BuildBrief app for Android is being prepared for release. Until then, the web app works great on your phone.",
      release: null,
      webSteps: [
        "Open BuildBrief in Chrome.",
        "Tap the ⋮ menu, then Add to Home screen (or Install app).",
        "Open BuildBrief from your home screen like any other app.",
      ],
    },
    {
      id: "ios",
      label: "iPhone & iPad",
      title: "BuildBrief on iPhone and iPad",
      summary: "Use BuildBrief in Safari, and add it to your Home Screen for one-tap access.",
      nativeStatus: "not-available",
      nativeNote: "A BuildBrief app isn't on the App Store yet. The web app works in Safari on iPhone and iPad.",
      release: null,
      webSteps: [
        "Open BuildBrief in Safari.",
        "Tap the Share button, then Add to Home Screen.",
        "Open BuildBrief from your Home Screen.",
      ],
    },
  ];
}
