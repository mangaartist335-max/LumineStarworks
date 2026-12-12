// The download flow when a Windows release IS published. run.sh builds a
// second copy of the site from a test release record pointing at an HTTPS
// address this test answers itself, so a real browser download happens
// without any real installer existing.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");
const AXE = readFileSync(require.resolve("axe-core/axe.min.js"), "utf8");
const BASE = process.env.SITE_URL || "http://localhost:3301";
const BYTES = Buffer.from(process.env.TEST_INSTALLER_CONTENT || "");
const FILE = "BuildBrief-Setup-1.2.0-x64.exe";
const URL_ = `https://downloads.buildbrief.test/releases/windows/x64/1.2.0/${FILE}`;
const WINDOWS = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36";

async function axe(page, label) {
  await page.evaluate(AXE);
  const result = await page.evaluate(() =>
    axe.run(document, { iframes: false, runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"] } }),
  );
  const violations = result.violations.map((v) => `${v.id}: ${v.nodes.slice(0, 2).map((n) => n.target.join(" ")).join(" | ")}`);
  assert.deepEqual(violations, [], `accessibility problems on ${label}`);
}

(async () => {
  assert.ok(BYTES.length > 0, "TEST_INSTALLER_CONTENT must be set");
  const sha = createHash("sha256").update(BYTES).digest("hex");
  const browser = await chromium.launch();
  const ctx = await browser.newContext({ userAgent: WINDOWS, viewport: { width: 1280, height: 900 }, acceptDownloads: true });
  let served = 0;
  await ctx.route("https://downloads.buildbrief.test/**", (route) => {
    served += 1;
    return route.fulfill({ status: 200, body: BYTES, headers: { "content-type": "application/octet-stream", "content-disposition": `attachment; filename="${FILE}"` } });
  });
  const page = await ctx.newPage();
  const problems = [];
  page.on("console", (m) => (m.type() === "error" ? problems.push(m.text()) : null));
  await page.goto(`${BASE}/download`, { waitUntil: "networkidle" });

  await page.getByRole("heading", { name: "BuildBrief for Windows" }).waitFor();
  const button = page.getByTestId("installer-download");
  assert.equal(await button.textContent(), "Download BuildBrief-Setup.exe");
  const details = await page.locator("dl").last().innerText();
  for (const expected of ["1.2.0", "January 15, 2027", "x64", FILE, "Setup wizard (.exe)", "Signed", sha]) {
    assert.ok(details.includes(expected), `release details show ${expected}`);
  }
  assert.ok(!details.includes("Not code-signed"));
  console.log("ok - a published release shows its version, date, size, file, format, signing status and checksum");

  const [download] = await Promise.all([page.waitForEvent("download"), button.click()]);
  await page.waitForURL(/\/download\/thank-you\?platform=windows$/);
  assert.equal(download.suggestedFilename(), FILE);
  const saved = readFileSync(await download.path());
  assert.equal(createHash("sha256").update(saved).digest("hex"), sha, "the downloaded file matches the published checksum");
  await page.getByRole("heading", { name: "Welcome to BuildBrief." }).waitFor();
  await page.getByText("Your next creation starts here.", { exact: false }).first().waitFor();
  await page.getByText("Your download should start in a moment.").waitFor();
  for (const step of ["Open", "Install", "Create"]) await page.getByText(step, { exact: true }).first().waitFor();
  assert.equal(await page.locator('main img[src*="wizard"], main img[srcset*="wizard"]').count(), 3, "real wizard screenshots for each step");
  for (const text of ["System requirements", "This release", "Windows 10 or 11 (64-bit)"]) await page.getByText(text).first().waitFor();
  assert.equal(await page.getByTestId("retry-download").getAttribute("href"), URL_);
  assert.equal(await page.locator("main").getByRole("link", { name: "Installation help" }).getAttribute("href"), "/support#installation");
  assert.equal(await page.locator("main").getByRole("link", { name: "Getting started guide" }).getAttribute("href"), "/docs");
  await page.getByRole("link", { name: "Use BuildBrief in your browser instead" }).waitFor();
  assert.equal(await page.getByTestId("thank-you-sha256").textContent(), sha);
  const text = await page.locator("main").innerText();
  assert.ok(!/installed successfully|download complete|has been installed/i.test(text), "never claims the download or install finished");
  await axe(page, "thank-you page");
  console.log("ok - the download really happens, matches its checksum, and the thank-you page shows the steps, retry, help, docs and browser links");

  const before = served;
  await page.reload({ waitUntil: "networkidle" });
  await page.waitForTimeout(1500);
  assert.equal(served, before, "reloading the thank-you page doesn't download the file again");
  console.log("ok - refreshing the thank-you page doesn't start a second download");

  const feed = await page.request.get(`${BASE}/releases/windows/stable/latest.json`);
  assert.equal(feed.status(), 200);
  const json = await feed.json();
  assert.equal(json.version, "1.2.0");
  assert.equal(json.platforms["windows-x86_64"].url, URL_, "the update feed points at the same file as the download page");
  assert.match(json.platforms["windows-x86_64"].signature, /^[A-Za-z0-9+/=]{40,}$/);
  console.log("ok - the in-app update feed offers the same release, with its signature");

  await page.goto(`${BASE}/download`, { waitUntil: "networkidle" });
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
