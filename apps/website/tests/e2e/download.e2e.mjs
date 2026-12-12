// The download flow when a Windows release IS configured. run.sh builds a
// second copy of the site with test release values pointing at an HTTPS
// address that this test answers itself, so a real browser download happens
// without any real installer existing.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");
const BASE = process.env.SITE_URL || "http://localhost:3301";
const BYTES = Buffer.from(process.env.TEST_INSTALLER_CONTENT || "");
const WINDOWS = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36";

(async () => {
  assert.ok(BYTES.length > 0, "TEST_INSTALLER_CONTENT must be set");
  const sha = createHash("sha256").update(BYTES).digest("hex");
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ userAgent: WINDOWS, viewport: { width: 1280, height: 900 }, acceptDownloads: true });
  await ctx.route("https://downloads.buildbrief.test/**", (route) =>
    route.fulfill({ status: 200, body: BYTES, headers: { "content-type": "application/octet-stream", "content-disposition": 'attachment; filename="BuildBrief-Setup.exe"' } }),
  );
  const page = await ctx.newPage();
  const problems = [];
  page.on("console", (m) => (m.type() === "error" ? problems.push(m.text()) : null));
  await page.goto(`${BASE}/download`, { waitUntil: "networkidle" });

  await page.getByRole("heading", { name: "BuildBrief for Windows" }).waitFor();
  const button = page.getByTestId("installer-download");
  assert.equal(await button.textContent(), "Download BuildBrief-Setup.exe");
  const details = await page.locator("dl").last().innerText();
  for (const expected of ["1.2.0", "January 15, 2027", "x64", "Setup wizard (.exe)", "Not code-signed", sha]) {
    assert.ok(details.includes(expected), `release details show ${expected}`);
  }
  console.log("ok - a configured release shows its version, date, size, format, signing status and checksum");

  const [download] = await Promise.all([page.waitForEvent("download"), button.click()]);
  assert.equal(download.suggestedFilename(), "BuildBrief-Setup.exe");
  const saved = readFileSync(await download.path());
  assert.equal(createHash("sha256").update(saved).digest("hex"), sha, "the downloaded file matches the published checksum");
  await page.getByText("Downloading BuildBrief 1.2.0 for Windows").waitFor();
  assert.equal(await page.getByRole("link", { name: "Try again" }).getAttribute("href"), "https://downloads.buildbrief.test/releases/1.2.0/BuildBrief-Setup.exe");
  await page.getByRole("link", { name: "Help center" }).waitFor();
  await page.getByRole("link", { name: "Continue in your browser" }).waitFor();
  console.log("ok - the download really happens, matches its checksum, and shows install steps, retry, help and browser links");

  const status = await page.locator("main").innerText();
  assert.ok(!/Native app: coming soon/.test(status), "no 'coming soon' once a release exists");
  assert.deepEqual(problems, []);
  console.log("ok - no console errors");
  await browser.close();
  console.log("\nall download checks passed");
})().catch((error) => {
  console.error(error);
  process.exit(1);
});
