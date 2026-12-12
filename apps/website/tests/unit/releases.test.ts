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
