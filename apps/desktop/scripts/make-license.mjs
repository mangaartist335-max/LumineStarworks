// Copies BuildBrief's published Terms of Service into the installer's licence
// page, word for word, as plain text.
//
//   node scripts/make-license.mjs [https://buildbrief-beta.vercel.app]
//
// The installer must only show terms the owner has approved: re-run this
// whenever the Terms page changes, and review the result before a release.
import { writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");

const appUrl = (process.argv[2] || process.env.BUILDBRIEF_APP_URL || "https://buildbrief-beta.vercel.app").replace(/\/$/, "");
const out = join(dirname(fileURLToPath(import.meta.url)), "..", "installer", "license.txt");

const browser = await chromium.launch();
try {
  const page = await browser.newPage();
  const response = await page.goto(`${appUrl}/terms`, { waitUntil: "networkidle" });
  if (!response?.ok()) throw new Error(`Terms page returned ${response?.status()}`);
  const text = await page.evaluate(() => {
    const main = document.querySelector("main") ?? document.body;
    const lines = [];
    for (const node of main.querySelectorAll("h1, h2, h3, p, li")) {
      if (node.closest("nav, footer, header")) continue;
      const value = node.innerText.replace(/\s+/g, " ").trim();
      if (!value) continue;
      if (node.tagName === "H1") lines.push(value.toUpperCase(), "");
      else if (node.tagName === "H2" || node.tagName === "H3") lines.push("", value, "");
      else if (node.tagName === "LI") lines.push(`  - ${value}`);
      else lines.push(value, "");
    }
    return lines.join("\r\n").replace(/(\r\n){3,}/g, "\r\n\r\n").trim();
  });
  const header = [
    "BuildBrief Terms of Service",
    `Copied from ${appUrl}/terms. The online version is the one that applies if they ever differ.`,
    "",
    "",
  ].join("\r\n");
  // UTF-8 with a byte-order mark, which NSIS needs to show it correctly.
  writeFileSync(out, `\uFEFF${header}${text}\r\n`, "utf8");
  console.log(`installer/license.txt (${text.length} characters)`);
} finally {
  await browser.close();
}
