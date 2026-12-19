// Release types and small display helpers that are safe to ship to the
// browser. Validation (with zod) stays on the server in lib/releases.ts, so
// visitors never download the validator.

export const PLATFORM_IDS = ["windows", "macos", "web", "android", "ios"] as const;
export type PlatformId = (typeof PLATFORM_IDS)[number];

export function isPlatformId(value: unknown): value is PlatformId {
  return typeof value === "string" && (PLATFORM_IDS as readonly string[]).includes(value);
}

export interface InstallerRelease {
  platform: "windows" | "macos" | "android";
  version: string;
  /** YYYY-MM-DD */
  releaseDate: string;
  /** Always https:// */
  url: string;
  sizeBytes: number;
  /** Lower-case hex */
  sha256: string;
  signed: boolean;
  architecture: "x64" | "arm64" | "universal";
  format: "exe" | "msi" | "dmg" | "apk";
  channel: "stable" | "beta";
  minimumOs: string;
  releaseNotesUrl: string;
  /** Plain-text notes from the release record, when there are any. */
  notes?: string;
  /**
   * An unsigned early-access build the owner chose to publish before code
   * signing is ready. The download page says so and explains Windows'
   * SmartScreen prompt.
   */
  earlyAccess?: boolean;
}

/** The file name shown to people (the last part of the download URL). */
export function releaseFileName(release: Pick<InstallerRelease, "url">): string {
  const last = new URL(release.url).pathname.split("/").filter(Boolean).pop();
  return last ? decodeURIComponent(last) : "download";
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  const units = ["KB", "MB", "GB"];
  let value = bytes / 1024;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  return `${value >= 100 ? value.toFixed(0) : value.toFixed(1)} ${units[unit]}`;
}
