// Prepares a built installer for publishing (see docs/RELEASE_PIPELINE.md).
//
//   node scripts/release.mjs <installer.exe> --base-url <https folder URL> [options]
//
// Options:
//   --base-url <url>      HTTPS folder the installer will be uploaded to
//                         (versioned, for example .../releases/windows/x64/1.0.0/)
//   --channel stable|beta Release channel (default stable)
//   --notes <file>        Plain-text release notes shown in the app's update screen
//   --date YYYY-MM-DD     Release date (default today, UTC)
//   --approve             Mark the release available for public download.
//                         Only after it passed the Windows checks and the owner
//                         approved it. Unsigned installers can never be approved.
//   --early-access        The owner's choice to publish an UNSIGNED build as
//                         clearly labelled early access before code signing is
//                         set up. The website then explains Windows' SmartScreen
//                         prompt. Not allowed for signed builds (use --approve).
//
// Needs the updater signing key (never committed):
//   TAURI_SIGNING_PRIVATE_KEY_PATH (or TAURI_SIGNING_PRIVATE_KEY) and
//   TAURI_SIGNING_PRIVATE_KEY_PASSWORD
//
// Writes, next to the installer:
//   <installer>.sig  update signature (minisign, bound to the version)
//   release.json     the release record the website's download page reads
//   latest.json      the feed the in-app updater reads
import { createHash } from "node:crypto";
import { execFileSync, spawnSync } from "node:child_process";
import { existsSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { basename, dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");

function fail(message) {
  console.error(`release: ${message}`);
  process.exit(1);
}

const VALUE_OPTIONS = new Set(["base-url", "channel", "notes", "date"]);
const FLAGS = new Set(["approve", "early-access"]);
const options = {};
const positional = [];
const argv = process.argv.slice(2);
for (let i = 0; i < argv.length; i++) {
  const arg = argv[i];
  if (arg.startsWith("--")) {
    const name = arg.slice(2);
    if (VALUE_OPTIONS.has(name)) options[name] = argv[++i];
    else if (FLAGS.has(name)) options[name] = true;
    else fail(`unknown option ${arg}`);
  } else {
    positional.push(arg);
  }
}
const installerArg = positional[0];
const option = (name) => options[name];
const flag = (name) => options[name] === true;

if (!installerArg) fail("pass the installer .exe to release");
const installer = resolve(installerArg);
if (!existsSync(installer)) fail(`${installer} doesn't exist`);

const version = JSON.parse(readFileSync(join(root, "package.json"), "utf8")).version;
const fileName = basename(installer);
const NAME = /^BuildBrief-Setup-(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)-(x64|arm64)(-unsigned)?\.exe$/;
const match = fileName.match(NAME);
if (!match) fail(`${fileName} doesn't follow BuildBrief-Setup-<version>-<arch>.exe`);
if (match[1] !== version) fail(`${fileName} is version ${match[1]} but package.json says ${version}`);
const architecture = match[2];
const unsignedName = Boolean(match[3]);

const baseUrl = option("base-url");
if (!baseUrl) fail("--base-url is required (the https folder the installer will be uploaded to)");
let downloadUrl;
try {
  const base = new URL(baseUrl.endsWith("/") ? baseUrl : `${baseUrl}/`);
  if (base.protocol !== "https:") fail("--base-url must be https");
  downloadUrl = new URL(encodeURIComponent(fileName), base).toString();
} catch {
  fail("--base-url isn't a valid URL");
}
if (!downloadUrl.includes(`/${version}/`)) {
  fail(`--base-url should be a versioned folder containing /${version}/ so every release has its own unchanging address`);
}

const channel = option("channel") ?? "stable";
if (!["stable", "beta"].includes(channel)) fail("--channel must be stable or beta");
const releaseDate = option("date") ?? new Date().toISOString().slice(0, 10);
if (!/^\d{4}-\d{2}-\d{2}$/.test(releaseDate)) fail("--date must be YYYY-MM-DD");
const notesFile = option("notes");
const notes = notesFile ? readFileSync(resolve(notesFile), "utf8").trim() : `BuildBrief ${version}`;

// The real Authenticode state of the file, not a setting.
function authenticodeSigned(file) {
  const tool = spawnSync("osslsigncode", ["verify", "-in", file], { encoding: "utf8" });
  if (tool.error) {
    const ps = spawnSync("powershell.exe", ["-NoProfile", "-Command", `(Get-AuthenticodeSignature -FilePath '${file}').Status`], { encoding: "utf8" });
    if (ps.error) fail("can't check the Authenticode signature: install osslsigncode, or run on Windows");
    return ps.stdout.trim() === "Valid";
  }
  return tool.status === 0 && /Signature verification: ok/i.test(tool.stdout + tool.stderr);
}

const codeSigned = authenticodeSigned(installer);
if (codeSigned && unsignedName) fail("the file is signed but its name says -unsigned; rebuild it");
if (!codeSigned && !unsignedName) fail("the file isn't Authenticode-signed but its name doesn't say -unsigned");
const approve = flag("approve");
if (approve && !codeSigned) fail("unsigned test builds can't be approved for public download (use --early-access to publish one as labelled early access)");
const earlyAccess = flag("early-access");
if (earlyAccess && codeSigned) fail("--early-access is only for unsigned builds; use --approve for a signed one");
if (earlyAccess && approve) fail("use either --approve or --early-access, not both");

const bytes = readFileSync(installer);
const sha256 = createHash("sha256").update(bytes).digest("hex");
const fileSizeBytes = statSync(installer).size;

// Update signature, bound to this version (the app rejects mismatches).
if (!process.env.TAURI_SIGNING_PRIVATE_KEY && !process.env.TAURI_SIGNING_PRIVATE_KEY_PATH) {
  fail("set TAURI_SIGNING_PRIVATE_KEY_PATH (and TAURI_SIGNING_PRIVATE_KEY_PASSWORD) to sign the update");
}
execFileSync("npx", ["tauri", "signer", "sign", "--app-version", version, installer], {
  cwd: root,
  stdio: ["ignore", "ignore", "inherit"],
  env: process.env,
});
const signature = readFileSync(`${installer}.sig`, "utf8").trim();

// Check the signature against the public key built into the app.
const pubkey = readFileSync(join(root, "src-tauri", "updater-public.key"), "utf8").trim();
const decodedPub = Buffer.from(pubkey, "base64").toString("utf8");
const decodedSig = Buffer.from(signature, "base64").toString("utf8");
const keyId = (text) => Buffer.from(text.split("\n")[1] ?? "", "base64").subarray(2, 10).toString("hex");
if (keyId(decodedPub) !== keyId(decodedSig)) fail("the update was signed with a different key than the one in the app");

const release = {
  schemaVersion: 1,
  product: "BuildBrief",
  version,
  channel,
  platform: "windows",
  architecture,
  installerType: "exe",
  fileName,
  downloadUrl,
  fileSizeBytes,
  sha256,
  releaseDate,
  codeSigned,
  available: approve || earlyAccess,
  ...(earlyAccess ? { earlyAccess: true } : {}),
  minimumOs: "Windows 10 or 11 (64-bit)",
  releaseNotesUrl: "/changelog",
  notes,
  updaterSignature: signature,
};

const updaterFeed = {
  version,
  notes,
  pub_date: `${releaseDate}T00:00:00Z`,
  platforms: {
    [`windows-${architecture === "x64" ? "x86_64" : "aarch64"}`]: { signature, url: downloadUrl },
  },
};

const outDir = dirname(installer);
writeFileSync(join(outDir, "release.json"), `${JSON.stringify(release, null, 2)}\n`);
writeFileSync(join(outDir, "latest.json"), `${JSON.stringify(updaterFeed, null, 2)}\n`);

console.log(`Release record for ${fileName}`);
console.log(`  version      ${version} (${channel})`);
console.log(`  size         ${fileSizeBytes} bytes`);
console.log(`  sha256       ${sha256}`);
console.log(`  code-signed  ${codeSigned ? "yes" : "no (test build only)"}`);
console.log(`  available    ${approve ? "yes, approved for public download" : earlyAccess ? "yes, as labelled EARLY ACCESS (unsigned)" : "no (add --approve after owner sign-off)"}`);
console.log(`  wrote        ${join(outDir, "release.json")}`);
console.log(`               ${join(outDir, "latest.json")}`);
console.log(`               ${installer}.sig`);
