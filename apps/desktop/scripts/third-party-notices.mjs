// Collects licence notices for everything compiled into BuildBrief.exe and
// its bundled pages, for THIRD_PARTY_NOTICES.txt (installed next to the app
// and opened from Settings → About).
//
//   node scripts/third-party-notices.mjs [target-triple] [output-file]
//
// Reads `cargo metadata` for the Rust crates (normal dependencies only, for
// the given Windows target) and the licence files each crate ships with.
import { createHash } from "node:crypto";
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const target = process.argv[2] || "x86_64-pc-windows-msvc";
const outFile = process.argv[3] || join(root, "release-out", "THIRD_PARTY_NOTICES.txt");

const meta = JSON.parse(
  execFileSync("cargo", ["metadata", "--format-version", "1", "--locked", "--filter-platform", target], {
    cwd: join(root, "src-tauri"),
    maxBuffer: 256 * 1024 * 1024,
  }).toString(),
);

const byId = new Map(meta.packages.map((p) => [p.id, p]));
const nodes = new Map(meta.resolve.nodes.map((n) => [n.id, n]));
const rootId = meta.resolve.root;

// Walk normal (non-build, non-dev) dependencies from the app crate.
const seen = new Set();
const stack = [rootId];
while (stack.length) {
  const id = stack.pop();
  if (seen.has(id)) continue;
  seen.add(id);
  for (const dep of nodes.get(id)?.deps ?? []) {
    if (dep.dep_kinds.some((k) => k.kind === null)) stack.push(dep.pkg);
  }
}
seen.delete(rootId);

const LICENSE_FILE = /^(licen[cs]e|copying|notice|unlicense)([-_.].*)?$/i;
const texts = new Map(); // hash -> { text, users: [] }
const rows = [];

for (const id of [...seen].sort()) {
  const pkg = byId.get(id);
  const dir = dirname(pkg.manifest_path);
  const files = existsSync(dir) ? readdirSync(dir).filter((f) => LICENSE_FILE.test(f)).sort() : [];
  const label = `${pkg.name} ${pkg.version}`;
  rows.push(`${label.padEnd(44)} ${pkg.license ?? "see licence file"}${pkg.repository ? `  ${pkg.repository}` : ""}`);
  if (files.length === 0) continue;
  for (const file of files) {
    const text = readFileSync(join(dir, file), "utf8").replace(/\r\n/g, "\n").trim();
    const hash = createHash("sha256").update(text).digest("hex");
    if (!texts.has(hash)) texts.set(hash, { text, users: [] });
    texts.get(hash).users.push(label);
  }
}

function npmLicence(pkgDir) {
  const dir = join(root, "node_modules", pkgDir);
  const pkg = JSON.parse(readFileSync(join(dir, "package.json"), "utf8"));
  const files = readdirSync(dir).filter((f) => LICENSE_FILE.test(f)).sort();
  return {
    label: `${pkg.name} ${pkg.version}`,
    license: typeof pkg.license === "string" ? pkg.license : "see licence file",
    texts: files.map((f) => readFileSync(join(dir, f), "utf8").replace(/\r\n/g, "\n").trim()),
  };
}

const bundled = [npmLicence("@tauri-apps/api"), npmLicence("geist")];

const line = "=".repeat(78);
const out = [];
out.push("BuildBrief for Windows: third-party software notices", "");
out.push(
  "BuildBrief is made by Lumine StarWorks. It includes the open-source software listed below.",
  "Each component is used under its own licence, reproduced or referenced here.",
  "",
);
out.push(line, "Microsoft Edge WebView2", line);
out.push(
  "BuildBrief displays its pages with the Microsoft Edge WebView2 Runtime, which Microsoft installs and updates",
  "separately. WebView2Loader.dll, installed next to BuildBrief.exe, is Microsoft's WebView2 loader from the",
  "Microsoft.Web.WebView2 SDK (Copyright (C) Microsoft Corporation), redistributed under the licence terms included",
  "with that SDK package.",
  "",
);
out.push(line, "Bundled in BuildBrief's own pages", line);
for (const item of bundled) {
  out.push(`${item.label} (${item.license})`, "");
  for (const text of item.texts) out.push(text, "");
}
out.push(line, `Rust crates compiled into BuildBrief.exe (${rows.length})`, line, ...rows, "");
out.push(line, "Licence texts", line, "");
for (const { text, users } of texts.values()) {
  out.push(`--- Used by: ${users.join(", ")}`, "", text, "");
}
out.push(
  "Where a crate above ships no licence file, its SPDX licence identifier is listed and the full text is at",
  "https://spdx.org/licenses/.",
);

writeFileSync(outFile, out.join("\r\n") + "\r\n", "utf8");
console.log(`${outFile}: ${rows.length} crates, ${texts.size} distinct licence texts`);
