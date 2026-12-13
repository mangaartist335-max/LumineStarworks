# BuildBrief setup wizard

The installer is a branded **NSIS 3** wizard (`installer/buildbrief.nsi`) built with stock NSIS only (MUI2, nsDialogs, LogicLib, FileFunc). It needs no third-party plugins, so it builds identically on Windows and Linux.

- **File name:** `BuildBrief-Setup-<version>-x64.exe`, or `…-x64-unsigned.exe` for test builds. The website shows it as "BuildBrief-Setup.exe".
- **Install type:** per-user, no administrator rights.
- **Default folder:** `%LOCALAPPDATA%\Programs\BuildBrief`.
- **Size:** about 2.3 MB to download, about 6 MB installed.

## Design

| Element | Choice |
| --- | --- |
| Welcome and finish pages | Deep navy `#101321` background, white text, and a 164×314 sidebar (rendered at 2× for high-DPI) with the official "B" mark, the brand gradient, light waves, the tagline and "Lumine StarWorks" |
| Step pages | Navy header band with white title and subtitle, and the "B" mark on the right (150×57 at 2×). Page bodies keep Windows' own colours so text stays readable everywhere. |
| Icon | The official BuildBrief icon (16–256 px `.ico`) for the setup file, the uninstaller and the app |
| Footer | "BuildBrief 1.0.0 · Lumine StarWorks" |
| High contrast | If Windows high contrast is on, the custom navy and white are replaced with the theme's colours at runtime |
| High DPI | Per-monitor DPI aware (`ManifestDPIAwareness PerMonitorV2,System`) |
| Accessibility | Native Windows controls throughout, so Narrator, keyboard navigation and focus work as in any Windows wizard. Accelerator keys: Alt+S (Start menu), Alt+D (desktop), Alt+L (launch). |

Native dialogs limit how far the look can go. For example, the Welcome page can't use Geist or animations. We chose reliability and accessibility over decoration, as the brief asks.

The artwork is generated from the official mark by `scripts/make-installer-art.mjs`, and the licence page by `scripts/make-license.mjs`.

## The screens

The screenshots below are from the real installer running under Wine on Linux. On Windows 10 and 11, buttons and checkboxes use the modern Windows style.

| # | Screen | What happens |
| --- | --- | --- |
| 1 | **Welcome to BuildBrief** | "Your ideas. Your creations. Your workspace." The real version number. Next or Cancel. |
| 2 | **Terms of Service** | Scrollable BuildBrief Terms of Service (see *Licence text* below). Next stays disabled until "I accept…" is ticked. |
| 3 | **Choose where to install** | The folder (Browse to change), with real space required and available. The installer refuses folders it can't write to (such as Program Files) and asks for one in the person's own profile. |
| 4 | **Choose your shortcuts** | Start menu (on), Desktop (on), "Launch BuildBrief when setup finishes" (on). Choices from the last install are remembered. |
| 5 | **Ready to install** | Version, folder, "Just you (no administrator rights needed)", shortcuts, launch choice, space needed and free, and a WebView2 note. Test builds show "This is an unsigned test build". The button reads **Install**. |
| 6 | **Installing BuildBrief** | Real progress and a detail log. Waits for a running BuildBrief to close, copies the files, checks for or installs WebView2, creates shortcuts, registers the uninstaller. |
| 7 | **BuildBrief is ready.** | Shown only after a complete install: if setup was cancelled or failed, it stops with "Installation didn't finish". "Launch BuildBrief" (follows screen 4) and a link to the website, or to help if no website is set. Finish. |

| | |
| --- | --- |
| ![Welcome](images/installer-1-welcome.png) | ![Terms](images/installer-2-terms.png) |
| ![Location](images/installer-3-location.png) | ![Shortcuts](images/installer-4-shortcuts.png) |
| ![Ready](images/installer-5-ready.png) | ![Finished](images/installer-7-finish.png) |

## What it changes on the PC

| Item | Where |
| --- | --- |
| App files | `%LOCALAPPDATA%\Programs\BuildBrief\`: `BuildBrief.exe`, `WebView2Loader.dll` (MinGW builds only), `THIRD_PARTY_NOTICES.txt`, `LICENSE.txt`, `uninstall.exe` |
| Shortcuts | `%APPDATA%\Microsoft\Windows\Start Menu\Programs\BuildBrief.lnk`, `%USERPROFILE%\Desktop\BuildBrief.lnk` (as chosen) |
| Installed Apps entry | `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\com.luminestarworks.buildbrief`: name, version, publisher "Lumine StarWorks", icon, size, help link, uninstall commands |
| Remembered choices | `HKCU\Software\Lumine StarWorks\BuildBrief`: install folder, version, shortcut choices |
| WebView2 Runtime | Only if missing (see below) |

Nothing is written for all users, so nothing needs administrator rights.

## WebView2 Runtime

1. **Check.** Setup checks Microsoft's documented registry keys (HKLM WOW6432Node, HKLM, HKCU `…\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}\pv`).
2. **Install if missing.** If the runtime is missing, setup downloads Microsoft's **Evergreen Bootstrapper** over HTTPS from `go.microsoft.com/fwlink/p/?LinkId=2124703`.
3. **Verify.** It runs the bootstrapper only if Windows reports a valid Authenticode signature from Microsoft Corporation, using `/silent /install`. That is Microsoft's documented method.
4. **Fallback.** If that can't happen (for example offline), setup still finishes and says so. BuildBrief then explains on start-up how to get the runtime, with a button to Microsoft's download page.

![Missing WebView2 message](images/app-webview2-missing.png)

## Command-line options

| Option | Meaning |
| --- | --- |
| `/S` | Silent install or uninstall (NSIS standard). Uses saved or default choices and never launches the app. |
| `/P` | Passive: progress only, no questions (used by the in-app updater) |
| `/UPDATE` | Keeps the installed folder and the person's shortcut choices, and skips the terms, folder and shortcut screens |
| `/R` | Reopen BuildBrief afterwards (with `/P` or `/S`) |
| `/D=<folder>` | Install folder (NSIS standard; must be last) |

## Uninstalling

- Uninstall from **Settings → Apps → Installed apps → BuildBrief → Uninstall**, or run `uninstall.exe`.
- The first screen explains that projects and the account stay online and exports stay in the exports folder.
- An unticked option, "Also remove my BuildBrief settings and sign-in from this PC", deletes `%APPDATA%\com.luminestarworks.buildbrief` and `%LOCALAPPDATA%\com.luminestarworks.buildbrief` (the WebView2 profile).
- It removes:
  - BuildBrief's own files, one by one (never the whole folder, in case it contains anything else);
  - the shortcuts;
  - both registry keys;
  - the "launch at sign-in" entry.
- Exported files are never deleted.

## Licence text (owner review needed)

- The Terms page shows BuildBrief's published **Terms of Service**, copied word for word from `/terms` by `scripts/make-license.mjs`. A header says the online version applies if they ever differ.
- No new legal text was written.
- **Before a public release, the owner should confirm:**
  - that these Terms are the right licence for the desktop software. They currently cover "BuildBrief on the web and in our apps".
  - whether a specific software licence (EULA) is wanted. That needs owner and legal input.

## Integration with Tauri

- We don't use Tauri's built-in NSIS bundler (`bundle.active` is false). Its template needs a downloaded plugin and doesn't have the Ready or Shortcuts screens this design calls for.
- `tauri build --no-bundle` produces `BuildBrief.exe`, and our script wraps it.
- The in-app updater runs this same installer with `/P /UPDATE /R`, which the script supports.
