import assert from "node:assert/strict";
import { test } from "node:test";
import { formatBytes, releaseFileName, windowsReleaseFromEnv } from "../../lib/releases.ts";

const VALID = {
  WINDOWS_INSTALLER_URL: "https://downloads.example.com/releases/1.0.0/BuildBrief-Setup.exe",
  WINDOWS_INSTALLER_SHA256: "A".repeat(64),
  WINDOWS_INSTALLER_SIZE_BYTES: "98234112",
  WINDOWS_INSTALLER_VERSION: "1.0.0",
  WINDOWS_INSTALLER_RELEASE_DATE: "2027-01-15",
};

test("no installer is offered when nothing is configured", () => {
  assert.equal(windowsReleaseFromEnv({}), null);
  assert.equal(windowsReleaseFromEnv({ WINDOWS_INSTALLER_SIGNED: "true", WINDOWS_INSTALLER_ARCH: "x64" }), null);
});

test("a complete, valid release is offered with safe defaults", () => {
  const release = windowsReleaseFromEnv(VALID);
  assert.ok(release);
  assert.equal(release.platform, "windows");
  assert.equal(release.sha256, "a".repeat(64), "checksum is normalised to lower case");
  assert.equal(release.signed, false, "unsigned unless explicitly marked signed");
  assert.equal(release.architecture, "x64");
  assert.equal(release.format, "exe");
  assert.equal(release.channel, "stable");
  assert.equal(release.releaseNotesUrl, "/changelog");
  assert.equal(releaseFileName(release), "BuildBrief-Setup.exe");
});

test("partial configuration fails loudly instead of showing a broken download", () => {
  const missingChecksum: Record<string, string> = { ...VALID };
  delete missingChecksum.WINDOWS_INSTALLER_SHA256;
  assert.throws(() => windowsReleaseFromEnv(missingChecksum), /Missing: WINDOWS_INSTALLER_SHA256/);
});

test("invalid values are rejected", () => {
  const cases: [Record<string, string>, RegExp][] = [
    [{ ...VALID, WINDOWS_INSTALLER_URL: "http://downloads.example.com/BuildBrief-Setup.exe" }, /https/],
    [{ ...VALID, WINDOWS_INSTALLER_URL: "not a url" }, /url/],
    [{ ...VALID, WINDOWS_INSTALLER_SHA256: "1234" }, /sha256/],
    [{ ...VALID, WINDOWS_INSTALLER_SIZE_BYTES: "0" }, /sizeBytes/],
    [{ ...VALID, WINDOWS_INSTALLER_SIZE_BYTES: "12.5" }, /sizeBytes/],
    [{ ...VALID, WINDOWS_INSTALLER_VERSION: "v1" }, /version/],
    [{ ...VALID, WINDOWS_INSTALLER_RELEASE_DATE: "2027-02-30" }, /releaseDate/],
    [{ ...VALID, WINDOWS_INSTALLER_ARCH: "mips" }, /architecture/],
  ];
  for (const [env, message] of cases) assert.throws(() => windowsReleaseFromEnv(env), message);
});

test("an .msi installer is labelled as such", () => {
  const release = windowsReleaseFromEnv({ ...VALID, WINDOWS_INSTALLER_URL: "https://downloads.example.com/BuildBrief.msi", WINDOWS_INSTALLER_SIGNED: "TRUE" });
  assert.equal(release?.format, "msi");
  assert.equal(release?.signed, true);
});

test("file sizes read naturally", () => {
  assert.equal(formatBytes(512), "512 B");
  assert.equal(formatBytes(2048), "2.0 KB");
  assert.equal(formatBytes(98234112), "93.7 MB");
  assert.equal(formatBytes(1.5 * 1024 ** 3), "1.5 GB");
});

// ── Release records from the desktop release pipeline ──────────────────────
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { loadWindowsRelease, parseReleaseManifest, updaterFeed, windowsReleaseFromManifest } from "../../lib/releases.ts";

const RECORD = {
  schemaVersion: 1,
  product: "BuildBrief",
  version: "1.2.0",
  channel: "stable",
  platform: "windows",
  architecture: "x64",
  installerType: "exe",
  fileName: "BuildBrief-Setup-1.2.0-x64.exe",
  downloadUrl: "https://downloads.example.com/releases/windows/x64/1.2.0/BuildBrief-Setup-1.2.0-x64.exe",
  fileSizeBytes: 2401223,
  sha256: "B".repeat(64),
  releaseDate: "2027-01-15",
  codeSigned: true,
  available: true,
  minimumOs: "Windows 10 or 11 (64-bit)",
  releaseNotesUrl: "/changelog",
  notes: "First release.",
  updaterSignature: "dW50cnVzdGVkIGNvbW1lbnQ6IHNpZ25hdHVyZSBmcm9tIHRhdXJpIHNlY3JldCBrZXkK",
};

test("an approved, signed release record is offered for download", () => {
  const release = windowsReleaseFromManifest(parseReleaseManifest(RECORD));
  assert.ok(release);
  assert.equal(release.url, RECORD.downloadUrl);
  assert.equal(release.sha256, "b".repeat(64));
  assert.equal(release.signed, true);
  assert.equal(releaseFileName(release), "BuildBrief-Setup-1.2.0-x64.exe");
});

test("a record that isn't approved yet is not offered", () => {
  const manifest = parseReleaseManifest({ ...RECORD, available: false });
  assert.equal(windowsReleaseFromManifest(manifest), null);
  assert.equal(updaterFeed(manifest), null);
});

test("an unsigned test build can never be made available", () => {
  const unsigned = { ...RECORD, codeSigned: false, fileName: "BuildBrief-Setup-1.2.0-x64-unsigned.exe", downloadUrl: RECORD.downloadUrl.replace("x64.exe", "x64-unsigned.exe") };
  assert.throws(() => parseReleaseManifest(unsigned), /isn't code-signed/);
  assert.equal(windowsReleaseFromManifest(parseReleaseManifest({ ...unsigned, available: false })), null);
});

test("an unsigned build can be offered only as labelled early access", () => {
  const unsigned = { ...RECORD, codeSigned: false, fileName: "BuildBrief-Setup-1.2.0-x64-unsigned.exe", downloadUrl: RECORD.downloadUrl.replace("x64.exe", "x64-unsigned.exe") };
  const release = windowsReleaseFromManifest(parseReleaseManifest({ ...unsigned, earlyAccess: true }));
  assert.ok(release);
  assert.equal(release.signed, false);
  assert.equal(release.earlyAccess, true);
  assert.throws(() => parseReleaseManifest({ ...RECORD, earlyAccess: true }), /only for unsigned/);
  assert.equal(windowsReleaseFromManifest(parseReleaseManifest(RECORD))?.earlyAccess, false);
});

test("records with mismatched or unsafe details are rejected", () => {
  const cases: [Record<string, unknown>, RegExp][] = [
    [{ ...RECORD, downloadUrl: RECORD.downloadUrl.replace("https", "http") }, /https/],
    [{ ...RECORD, downloadUrl: "https://downloads.example.com/latest/BuildBrief-Setup-1.2.0-x64.exe" }, /versioned/],
    [{ ...RECORD, fileName: "BuildBrief-Setup-1.3.0-x64.exe" }, /fileName/],
    [{ ...RECORD, sha256: "abc" }, /sha256/],
    [{ ...RECORD, codeSigned: false }, /code-signed|codeSigned/],
    [{ ...RECORD, product: "Other" }, /product/],
    [{ ...RECORD, updaterSignature: "<script>" }, /updaterSignature/],
  ];
  for (const [record, message] of cases) assert.throws(() => parseReleaseManifest(record), message);
});

test("the update feed matches the download exactly", () => {
  const feed = updaterFeed(parseReleaseManifest(RECORD));
  assert.deepEqual(feed, {
    version: "1.2.0",
    notes: "First release.",
    pub_date: "2027-01-15T00:00:00Z",
    platforms: { "windows-x86_64": { signature: RECORD.updaterSignature, url: RECORD.downloadUrl } },
  });
});

test("the release record is read from a file, and mixing sources is refused", async () => {
  const dir = mkdtempSync(join(tmpdir(), "bb-release-"));
  const file = join(dir, "release.json");
  writeFileSync(file, JSON.stringify(RECORD));
  const state = await loadWindowsRelease({ WINDOWS_RELEASE_MANIFEST: file });
  assert.equal(state.release?.version, "1.2.0");
  await assert.rejects(loadWindowsRelease({ WINDOWS_RELEASE_MANIFEST: file, ...VALID }), /not both/);
  await assert.rejects(loadWindowsRelease({ WINDOWS_RELEASE_MANIFEST: "http://downloads.example.com/release.json" }), /https/);
  writeFileSync(file, "{ broken");
  await assert.rejects(loadWindowsRelease({ WINDOWS_RELEASE_MANIFEST: file }), /valid JSON/);
  assert.equal((await loadWindowsRelease({})).release, null);
});
