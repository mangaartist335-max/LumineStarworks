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

// ── Release records from the desktop release pipeline ───────────────────────
//
// apps/desktop/scripts/release.mjs writes release.json next to each installer.
// Point WINDOWS_RELEASE_MANIFEST at it (an https address, or a file path for
// local testing) and the download page and in-app update feed both read it.
// A record is only offered when its owner marked it available, and a record
// marked available must be code-signed: test builds can never go live.

const sha256Hex = z.string().regex(/^[a-fA-F0-9]{64}$/, "sha256 must be 64 hex characters").transform((v) => v.toLowerCase());
const httpsUrl = z.string().url("must be a full address").refine((v) => v.startsWith("https://"), "must use https://");

export const releaseManifestSchema = z
  .object({
    schemaVersion: z.literal(1),
    product: z.literal("BuildBrief"),
    version: z.string().regex(/^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?$/, "version must look like 1.2.3"),
    channel: z.enum(["stable", "beta"]),
    platform: z.literal("windows"),
    architecture: z.enum(["x64", "arm64"]),
    installerType: z.enum(["exe", "msi"]),
    fileName: z.string().regex(/^BuildBrief-Setup-[0-9A-Za-z.-]+-(x64|arm64)(-unsigned)?\.(exe|msi)$/, "unexpected installer file name"),
    downloadUrl: httpsUrl,
    fileSizeBytes: z.number().int().positive(),
    sha256: sha256Hex,
    releaseDate: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).refine(isRealDate, "releaseDate is not a real date"),
    codeSigned: z.boolean(),
    available: z.boolean(),
    minimumOs: z.string().min(1),
    releaseNotesUrl: z.string().min(1),
    notes: z.string().optional(),
    // The owner may publish an unsigned build as clearly labelled early access
    // before code signing is set up. Nothing else unsigned can go live.
    earlyAccess: z.boolean().optional(),
    updaterSignature: z.string().regex(/^[A-Za-z0-9+/=]{40,}$/, "updaterSignature must be the base64 signature"),
  })
  .superRefine((m, ctx) => {
    const last = decodeURIComponent(new URL(m.downloadUrl).pathname.split("/").pop() ?? "");
    if (last !== m.fileName) ctx.addIssue({ code: "custom", path: ["downloadUrl"], message: "downloadUrl must end with fileName" });
    if (!m.downloadUrl.includes(`/${m.version}/`)) {
      ctx.addIssue({ code: "custom", path: ["downloadUrl"], message: "downloadUrl must be a versioned address containing /<version>/" });
    }
    if (!m.fileName.includes(`-${m.version}-`)) ctx.addIssue({ code: "custom", path: ["fileName"], message: "fileName and version differ" });
    if (m.available && !m.codeSigned && !m.earlyAccess) {
      ctx.addIssue({ code: "custom", path: ["available"], message: "an installer that isn't code-signed can only be offered as labelled early access" });
    }
    if (m.earlyAccess && m.codeSigned) {
      ctx.addIssue({ code: "custom", path: ["earlyAccess"], message: "earlyAccess is only for unsigned builds" });
    }
    if (m.codeSigned === m.fileName.includes("-unsigned")) {
      ctx.addIssue({ code: "custom", path: ["codeSigned"], message: "codeSigned doesn't match the file name" });
    }
  });

export type ReleaseManifest = z.infer<typeof releaseManifestSchema>;

/** Validates a release record. Throws on anything wrong. */
export function parseReleaseManifest(raw: unknown): ReleaseManifest {
  const parsed = releaseManifestSchema.safeParse(raw);
  if (!parsed.success) {
    const problems = parsed.error.issues.map((issue) => `${issue.path.join(".") || "record"}: ${issue.message}`);
    throw new Error(`Windows release record is invalid. ${problems.join("; ")}`);
  }
  return parsed.data;
}

/** The installer to offer from a validated record, or null if not approved. */
export function windowsReleaseFromManifest(manifest: ReleaseManifest): InstallerRelease | null {
  if (!manifest.available) return null;
  return {
    platform: "windows",
    version: manifest.version,
    releaseDate: manifest.releaseDate,
    url: manifest.downloadUrl,
    sizeBytes: manifest.fileSizeBytes,
    sha256: manifest.sha256,
    signed: manifest.codeSigned,
    architecture: manifest.architecture,
    format: manifest.installerType,
    channel: manifest.channel,
    minimumOs: manifest.minimumOs,
    releaseNotesUrl: manifest.releaseNotesUrl,
    notes: manifest.notes,
    earlyAccess: !manifest.codeSigned && manifest.earlyAccess === true,
  };
}

/** The in-app updater's feed (Tauri format) for an approved record. */
export function updaterFeed(manifest: ReleaseManifest) {
  if (!manifest.available) return null;
  const target = manifest.architecture === "x64" ? "windows-x86_64" : "windows-aarch64";
  return {
    version: manifest.version,
    notes: manifest.notes ?? `BuildBrief ${manifest.version}`,
    pub_date: `${manifest.releaseDate}T00:00:00Z`,
    platforms: { [target]: { signature: manifest.updaterSignature, url: manifest.downloadUrl } },
  };
}

export interface WindowsReleaseState {
  release: InstallerRelease | null;
  manifest: ReleaseManifest | null;
}

/**
 * Everything the site knows about the Windows release, read once at build
 * time: from WINDOWS_RELEASE_MANIFEST if set, otherwise from the individual
 * WINDOWS_INSTALLER_* variables (download page only, no update feed).
 */
export async function loadWindowsRelease(env: Env = process.env): Promise<WindowsReleaseState> {
  const source = (env.WINDOWS_RELEASE_MANIFEST ?? "").trim();
  if (!source) return { release: windowsReleaseFromEnv(env), manifest: null };
  if (WINDOWS_REQUIRED.some((name) => (env[name] ?? "").trim() !== "")) {
    throw new Error("Set either WINDOWS_RELEASE_MANIFEST or the WINDOWS_INSTALLER_* variables, not both.");
  }
  let text: string;
  if (/^https:\/\//.test(source)) {
    const response = await fetch(source, { cache: "force-cache" });
    if (!response.ok) throw new Error(`Couldn't read the release record at ${source} (HTTP ${response.status}).`);
    text = await response.text();
  } else if (/^[a-z]+:\/\//i.test(source)) {
    throw new Error("WINDOWS_RELEASE_MANIFEST must be an https:// address or a file path.");
  } else {
    const { readFile } = await import("node:fs/promises");
    text = await readFile(source, "utf8");
  }
  let raw: unknown;
  try {
    raw = JSON.parse(text);
  } catch {
    throw new Error("The Windows release record isn't valid JSON.");
  }
  const manifest = parseReleaseManifest(raw);
  return { release: windowsReleaseFromManifest(manifest), manifest };
}
