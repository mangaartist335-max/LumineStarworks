// Best guess at the visitor's operating system, used only to pre-select a tab
// on the download page. People can always pick another platform.
// Kept free of path aliases so the unit tests can import it directly.
import type { PlatformId } from "./release-info.ts";

export interface PlatformHints {
  userAgent: string;
  /** navigator.userAgentData?.platform, where the browser provides it. */
  uaDataPlatform?: string;
  /** navigator.maxTouchPoints (iPads report a Mac user agent). */
  maxTouchPoints?: number;
}

export function detectPlatform({ userAgent, uaDataPlatform = "", maxTouchPoints = 0 }: PlatformHints): PlatformId {
  const ua = userAgent || "";
  const hint = uaDataPlatform.toLowerCase();
  if (hint === "android" || /android/i.test(ua)) return "android";
  if (hint === "ios" || /iphone|ipad|ipod/i.test(ua)) return "ios";
  if (hint === "macos" || /macintosh|mac os x/i.test(ua)) {
    // iPadOS asks for desktop sites with a Mac user agent; touch gives it away.
    return maxTouchPoints > 1 ? "ios" : "macos";
  }
  if (hint === "windows" || /windows nt|win64|win32/i.test(ua)) return "windows";
  return "web";
}
