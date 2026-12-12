// Release metadata for downloadable BuildBrief builds.
//
// An installer is offered only when its metadata is complete and valid:
// HTTPS download URL, SHA-256 checksum, size, version and date. Partial or
// invalid metadata throws (and so fails the build) rather than shipping a
// broken or unverifiable download button.
//
// Server-only (it uses zod). Kept free of path aliases so the unit tests can
// import it directly.
import { z } from "zod";

export { PLATFORM_IDS, formatBytes, isPlatformId, releaseFileName } from "./release-info.ts";
export type { InstallerRelease, PlatformId } from "./release-info.ts";
import type { InstallerRelease } from "./release-info.ts";

const isRealDate = (value: string) => {
  const date = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().startsWith(value);
};

export const installerReleaseSchema = z.object({
  platform: z.enum(["windows", "macos", "android"]),
  version: z.string().regex(/^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$/, "version must look like 1.2.3"),
  releaseDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "releaseDate must be YYYY-MM-DD").refine(isRealDate, "releaseDate is not a real date"),
  url: z
    .string()
    .url("url must be a full address")
    .refine((value) => value.startsWith("https://"), "url must use https://"),
  sizeBytes: z.number().int("sizeBytes must be a whole number").positive("sizeBytes must be more than 0"),
  sha256: z
    .string()
    .regex(/^[a-fA-F0-9]{64}$/, "sha256 must be 64 hex characters")
    .transform((value) => value.toLowerCase()),
  signed: z.boolean(),
  architecture: z.enum(["x64", "arm64", "universal"]),
  format: z.enum(["exe", "msi", "dmg", "apk"]),
  channel: z.enum(["stable", "beta"]),
  minimumOs: z.string().min(1),
  releaseNotesUrl: z.string().min(1),
});

// The schema must produce exactly the browser-safe InstallerRelease shape.
type _SchemaMatches = z.infer<typeof installerReleaseSchema> extends InstallerRelease ? true : never;
export const schemaMatches: _SchemaMatches = true;

const WINDOWS_REQUIRED = [
  "WINDOWS_INSTALLER_URL",
  "WINDOWS_INSTALLER_SHA256",
  "WINDOWS_INSTALLER_SIZE_BYTES",
  "WINDOWS_INSTALLER_VERSION",
  "WINDOWS_INSTALLER_RELEASE_DATE",
] as const;

type Env = Record<string, string | undefined>;

/**
 * The Windows installer release from environment variables, or null when
 * none is configured. Throws when it is configured but incomplete or invalid.
 */
export function windowsReleaseFromEnv(env: Env): InstallerRelease | null {
  const value = (name: string) => (env[name] ?? "").trim();
  const provided = WINDOWS_REQUIRED.filter((name) => value(name) !== "");
  if (provided.length === 0) return null;

  const missing = WINDOWS_REQUIRED.filter((name) => value(name) === "");
  if (missing.length > 0) {
    throw new Error(`Windows installer release is incomplete. Missing: ${missing.join(", ")}`);
  }

  const size = Number(value("WINDOWS_INSTALLER_SIZE_BYTES"));
  const parsed = installerReleaseSchema.safeParse({
    platform: "windows",
    version: value("WINDOWS_INSTALLER_VERSION"),
    releaseDate: value("WINDOWS_INSTALLER_RELEASE_DATE"),
    url: value("WINDOWS_INSTALLER_URL"),
    sizeBytes: size,
    sha256: value("WINDOWS_INSTALLER_SHA256"),
    signed: value("WINDOWS_INSTALLER_SIGNED").toLowerCase() === "true",
    architecture: value("WINDOWS_INSTALLER_ARCH") || "x64",
    format: value("WINDOWS_INSTALLER_URL").toLowerCase().endsWith(".msi") ? "msi" : "exe",
    channel: value("WINDOWS_INSTALLER_CHANNEL") || "stable",
    minimumOs: value("WINDOWS_INSTALLER_MIN_OS") || "Windows 10 or 11 (64-bit)",
    releaseNotesUrl: value("WINDOWS_INSTALLER_NOTES_URL") || "/changelog",
  });
  if (!parsed.success) {
    const problems = parsed.error.issues.map((issue) => `${issue.path.join(".")}: ${issue.message}`);
    throw new Error(`Windows installer release is invalid. ${problems.join("; ")}`);
  }
  return parsed.data;
}
