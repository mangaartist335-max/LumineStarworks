// Release notes, written from BuildBrief's actual merged changes (see the
// repository history). Add new entries at the top. Dates are when the change
// reached the main branch.

export interface ChangelogEntry {
  date: string;
  title: string;
  tag: "New" | "Improved" | "Fixed" | "Security";
  items: string[];
}

export const CHANGELOG: ChangelogEntry[] = [
  {
    date: "2026-12-14",
    title: "BuildBrief for Windows: early access",
    tag: "New",
    items: [
      "A Windows 10 and 11 desktop app with its own setup wizard, Start menu shortcut and Settings window.",
      "Early access: the installer isn't code-signed yet, so Windows may ask you to confirm before opening it. A signed version will arrive as an update.",
      "BuildBrief checks for updates when it starts and asks before installing them.",
    ],
  },
  {
    date: "2026-12-12",
    title: "Clearer allowances and a tidier phone app",
    tag: "Improved",
    items: [
      "Daily limits now say “blueprints” everywhere, so it's clear what each allowance counts.",
      "The phone app only asks for the permissions it actually uses.",
    ],
  },
  {
    date: "2026-12-06",
    title: "Launch readiness: privacy, accessibility and security",
    tag: "New",
    items: [
      "Privacy Policy, Terms of Service, Refund Policy, Cookies and About pages.",
      "Download my data and Delete account in Settings, on the web and in the phone app.",
      "Cookie preferences and a clear agreement step at sign-up.",
      "Accessibility improvements: contrast, focus, labelled controls and screen-reader announcements.",
      "Stricter security headers, rate limits and dependency checks.",
      "Fixes: drafts survive a reload, dates show in your own time zone, and long project names no longer stretch the page.",
    ],
  },
  {
    date: "2026-12-04",
    title: "Easier to reach us",
    tag: "Improved",
    items: ["The support email now appears on the Support, Privacy and Terms pages."],
  },
  {
    date: "2026-12-01",
    title: "Plans, and apps that fix themselves",
    tag: "New",
    items: [
      "Free, Pro and Pro+ plans with secure checkout and a self-serve billing portal.",
      "Build App now runs automatic checks that catch and fix common errors, plus Fix it for me when something still breaks.",
    ],
  },
  {
    date: "2026-11-25",
    title: "Ready for app stores",
    tag: "Improved",
    items: ["Support and privacy pages written for app store listings, with real screenshots."],
  },
  {
    date: "2026-11-24",
    title: "One-click Build App, sound and the phone app",
    tag: "New",
    items: [
      "Build App turns a blueprint into a working prototype in one click.",
      "Sound effects in BuildBrief and in built apps, with a mute button.",
      "BuildBrief can be installed as an app from your browser.",
      "The BuildBrief phone app (being prepared for app stores), sharing your account and projects with the website.",
    ],
  },
  {
    date: "2026-11-23",
    title: "More reliable blueprints",
    tag: "Improved",
    items: ["Generation status is saved with each project, and long blueprints get more time to finish."],
  },
];
