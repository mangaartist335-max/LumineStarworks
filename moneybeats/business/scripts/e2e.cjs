// MoneyBeats Business in a real browser (Chromium) against the LOCAL
// Supabase stack: a business signs up (email confirmed from Mailpit),
// creates a sandbox organisation and campaign, a MoneyBeats reviewer
// approves it in the admin console (with two-step sign-in), the business
// funds it with sandbox test money and takes it live, a listener completes
// it, and the dashboard, reports, CSV export, transactions, team and pricing
// pages show the real recorded results.
//
//   cd moneybeats/business && npm run build
//   node scripts/e2e.cjs [screenshots-dir]
//
// Needs: the local stack running, Edge Functions served (tool/backend_test.sh
// or `supabase functions serve`), and .env.local pointing at the local stack.
const { chromium } = require("playwright");
const { execFileSync, spawn } = require("node:child_process");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

const APP = process.env.MB_BUSINESS_URL || "http://127.0.0.1:3100";
const API = process.env.MB_SUPABASE_URL || "http://127.0.0.1:54321";
const MAILPIT = process.env.MB_MAILPIT_URL || "http://127.0.0.1:54324";
const DB_URL = process.env.MB_DB_URL || "postgresql://postgres:postgres@127.0.0.1:54322/postgres";
const PUBLIC_KEY = process.env.MB_PUBLISHABLE_KEY || "sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH";
const SERVICE_KEY = process.env.MB_SERVICE_KEY;
const SHOTS = process.argv[2] || fs.mkdtempSync(path.join(os.tmpdir(), "mb-business-shots-"));
if (!SERVICE_KEY) throw new Error("Set MB_SERVICE_KEY (local stack service key).");
if (!/^http:\/\/(127\.0\.0\.1|localhost)/.test(API)) throw new Error("Local stack only.");

const run = Date.now().toString(36);
const password = "Listen2Music!";
let failures = 0;
const check = (ok, what, detail = "") => {
  console.log(`${ok ? "PASS" : "FAIL"}  ${what}${detail ? `  (${detail})` : ""}`);
  if (!ok) failures++;
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const sql = (s) => execFileSync("psql", [DB_URL, "-v", "ON_ERROR_STOP=1", "-tAc", s]).toString().trim();

async function api(pathname, { method = "GET", token, body, service = false } = {}) {
  const headers = { apikey: service ? SERVICE_KEY : PUBLIC_KEY, "Content-Type": "application/json" };
  if (service && SERVICE_KEY.split(".").length === 3) headers.Authorization = `Bearer ${SERVICE_KEY}`;
  if (token) headers.Authorization = `Bearer ${token}`;
  const res = await fetch(`${API}${pathname}`, { method, headers, body: body ? JSON.stringify(body) : undefined });
  const text = await res.text();
  let json = null;
  try { json = text ? JSON.parse(text) : null; } catch { json = text; }
  return { status: res.status, body: json };
}

async function person(name) {
  const email = `${name}.${run}@example.test`;
  const created = await api("/auth/v1/admin/users", { method: "POST", service: true, body: { email, password, email_confirm: true, user_metadata: { display_name: name } } });
  if (created.status !== 200) throw new Error(JSON.stringify(created.body));
  const s = await api("/auth/v1/token?grant_type=password", { method: "POST", body: { email, password } });
  return { id: created.body.id, email, token: s.body.access_token };
}

function totp(secret, at = Date.now()) {
  const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
  let bits = "";
  for (const ch of secret.replace(/=+$/, "").toUpperCase()) bits += alphabet.indexOf(ch).toString(2).padStart(5, "0");
  const key = Buffer.alloc(Math.floor(bits.length / 8));
  for (let i = 0; i < key.length; i++) key[i] = parseInt(bits.slice(i * 8, i * 8 + 8), 2);
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(Math.floor(at / 30000)));
  const mac = crypto.createHmac("sha1", key).update(counter).digest();
  const o = mac[19] & 0xf;
  const code = ((mac[o] & 0x7f) << 24) | (mac[o + 1] << 16) | (mac[o + 2] << 8) | mac[o + 3];
  return String(code % 1000000).padStart(6, "0");
}

async function confirmationLink(email) {
  for (let i = 0; i < 60; i++) {
    const search = await (await fetch(`${MAILPIT}/api/v1/search?query=${encodeURIComponent(`to:${email}`)}`)).json();
    const message = (search.messages || [])[0];
    if (message) {
      const full = await (await fetch(`${MAILPIT}/api/v1/message/${message.ID}`)).json();
      const link = /(https?:\/\/\S+\/auth\/v1\/verify\S+)/.exec(full.Text || "");
      if (link) return link[1].replace(/&amp;/g, "&");
    }
    await sleep(250);
  }
  throw new Error("No confirmation email arrived");
}

async function ensureServer() {
  try {
    await fetch(APP);
    return null;
  } catch {
    const child = spawn("npx", ["next", "start", "-p", "3100"], { cwd: path.join(__dirname, ".."), stdio: "ignore", detached: true });
    for (let i = 0; i < 60; i++) {
      await sleep(500);
      try { await fetch(APP); return child; } catch { /* waiting */ }
    }
    throw new Error("next start didn't come up");
  }
}

(async () => {
  const server = await ensureServer();
  const browser = await chromium.launch();
  const errors = [];
  const watch = (page) => page.on("pageerror", (e) => errors.push(e.message));
  const shot = (page, name) => page.screenshot({ path: path.join(SHOTS, `${name}.png`), fullPage: true });

  try {
    // ---------------------------------------------------- business sign-up
    const owner = await browser.newContext({ viewport: { width: 1280, height: 900 }, deviceScaleFactor: 1 });
    const page = await owner.newPage();
    watch(page);
    await page.goto(APP);
    check(await page.getByText("Fund listening that").isVisible(), "the landing page explains MoneyBeats Business");
    check(await page.getByText("Real-money campaigns open once").isVisible(), "and says real-money campaigns aren't live yet");
    await shot(page, "business_01_landing");

    const email = `olive.${run}@example.test`;
    await page.getByRole("link", { name: "Create a business account" }).click();
    await page.getByLabel("Your name").fill("Olive Green");
    await page.getByLabel("Work email").fill(email);
    await page.getByLabel("Password").fill(password);
    await page.getByRole("button", { name: "Create account" }).click();
    await page.getByText("Check your inbox").waitFor();
    check(true, "sign-up asks to confirm the email");

    await page.goto(await confirmationLink(email));
    await page.waitForURL(/\/onboarding/, { timeout: 20000 });
    check(true, "the email link signs in and opens onboarding");
    await page.getByLabel("Organisation name").fill(`Olive Test Studio ${run}`);
    await page.getByLabel("Type").selectOption("record_label");
    await page.getByLabel("Website (optional)").fill("https://olive.example");
    await page.getByText("Sandbox organisation for testing.").click();
    await shot(page, "business_02_onboarding");
    await page.getByRole("button", { name: "Create organisation" }).click();
    await page.waitForURL(/\/dashboard/);
    await page.getByText("Everything here uses test funding").waitFor();
    check(true, "a sandbox organisation is labelled as test money on the dashboard");

    // --------------------------------------------------- campaign builder
    await page.getByRole("link", { name: "Create campaign" }).first().click();
    await page.getByLabel("Campaign name").fill("Sandbox listening study");
    await page.getByLabel("Description (shown to listeners)").fill("Listen to one of your own songs and tell us how it felt.");
    await page.getByLabel("Maximum participants").fill("3");
    await page.getByRole("button", { name: "$5.00" }).click();
    const start = new Date(Date.now() - 60_000);
    const pad = (n) => String(n).padStart(2, "0");
    await page.getByLabel("Starts").fill(`${start.getFullYear()}-${pad(start.getMonth() + 1)}-${pad(start.getDate())}T${pad(start.getHours())}:${pad(start.getMinutes())}`);
    await page.getByLabel("Minimum listening (seconds)").fill("30");
    await page.getByRole("button", { name: "Add question" }).click();
    await page.getByLabel("Question", { exact: true }).fill("How much did you enjoy it?");
    await page.getByLabel(/^Why you're running this campaign/).fill("To learn how people enjoy their own music.");
    await page.getByTestId("quote-total").waitFor();
    check((await page.getByTestId("quote-total").textContent()) === "$30.00", "the server quotes $30.00 for 3 × $5.00", await page.getByTestId("quote-total").textContent());
    await shot(page, "business_03_campaign_builder");
    await page.getByRole("button", { name: "Save draft" }).click();
    await page.waitForURL(/\/campaigns\/[0-9a-f-]{36}/);
    const campaignId = page.url().split("/campaigns/")[1].split("?")[0];
    await page.getByRole("button", { name: "Submit for review" }).click();
    await page.getByText("Submitted for MoneyBeats review.").waitFor();
    check(true, "the draft is submitted for review");

    // ------------------------------------- staff review with two-step sign-in
    const rita = await person("rita");
    sql(`insert into private.platform_roles (user_id, role) values ('${rita.id}', 'campaign_reviewer')`);
    const enrol = await api("/auth/v1/factors", { method: "POST", token: rita.token, body: { factor_type: "totp", friendly_name: "e2e" } });
    const ch = await api(`/auth/v1/factors/${enrol.body.id}/challenge`, { method: "POST", token: rita.token, body: {} });
    await api(`/auth/v1/factors/${enrol.body.id}/verify`, { method: "POST", token: rita.token, body: { challenge_id: ch.body.id, code: totp(enrol.body.totp.secret) } });

    const staff = await browser.newContext({ viewport: { width: 1280, height: 900 } });
    const admin = await staff.newPage();
    watch(admin);
    admin.on("dialog", (d) => d.accept("Clear and friendly campaign."));
    await admin.goto(`${APP}/login`);
    await admin.getByLabel("Email").fill(rita.email);
    await admin.getByLabel("Password").fill(password);
    await admin.getByRole("button", { name: "Sign in" }).click();
    await admin.waitForURL(/\/admin/);
    await admin.getByText("Enter the code from your authenticator app").waitFor();
    check(true, "staff tools ask for the second sign-in step first");
    await sleep(31_000 - (Date.now() % 30_000)); // a fresh code window
    await admin.getByLabel("Code").fill(totp(enrol.body.totp.secret));
    await admin.getByRole("button", { name: "Verify" }).click();
    await admin.getByText("Every action here is audited").waitFor();
    await admin.getByRole("tab", { name: "Campaign review" }).click();
    await admin.getByText("Sandbox listening study").waitFor();
    await shot(admin, "business_04_admin_review");
    await admin.getByRole("button", { name: "Approve" }).first().click();
    await admin.getByText("Approved.").waitFor();
    check(true, "the reviewer approves the campaign in the admin console");
    await admin.getByRole("tab", { name: "Audit log" }).click();
    await admin.getByText("campaign approved").first().waitFor();
    check(true, "the approval is in the audit log");
    await staff.close();

    // --------------------------------------------- terms, funding, go live
    await page.goto(`${APP}/settings`);
    await page.getByRole("button", { name: /Accept on behalf of/ }).click();
    await page.getByText("Terms accepted.").waitFor();
    check(true, "the owner accepts the (draft) business terms");
    await page.goto(`${APP}/campaigns/${campaignId}`);
    await page.getByRole("button", { name: /Fund with sandbox test money/ }).click();
    await page.getByText("Funded with sandbox test money.").waitFor();
    await page.getByRole("button", { name: "Go live" }).click();
    await page.getByText("Your campaign is live for listeners.").waitFor();
    check(true, "sandbox funding pays for it and it goes live");
    await shot(page, "business_05_campaign_live");

    // A listener completes it (as the MoneyBeats app would).
    const ana = await person("ana");
    const offers = await api("/rest/v1/rpc/available_campaigns", { method: "POST", token: ana.token, body: {} });
    const offer = offers.body.find((o) => o.campaign_id === campaignId);
    const joined = await api("/rest/v1/rpc/join_campaign", { method: "POST", token: ana.token, body: { p_campaign: campaignId, p_consent_hash: offer.consent_hash, p_age_confirmed: true, p_country: "US" } });
    const device = crypto.randomUUID();
    await api("/functions/v1/register-device", { method: "POST", token: ana.token, body: { device_id: device, device_name: "Android phone", platform: "android" } });
    const now = Date.now();
    const submitted = await api("/functions/v1/campaign-submit", {
      method: "POST", token: ana.token, body: {
        participation_id: joined.body.participation_id, device_id: device, feedback: { q1: 5 },
        session: { local_session_id: `e2e-${run}`, started_at: new Date(now - 45_000).toISOString(), ended_at: new Date(now - 4_000).toISOString(),
          elapsed_playback_ms: 40_000, media_duration_ms: 40_000, unique_content_played_ms: 40_000, completion_percentage: 100,
          session_status: "completed", reached_end: true, speed_min: 1, speed_max: 1, client_flags: [], origin: "signed_in", policy_version: 1 },
      },
    });
    check(submitted.body?.result === "accepted", "a listener's completion is accepted", JSON.stringify(submitted.body));

    // ---------------------------------------------------- real figures
    await page.goto(`${APP}/dashboard`);
    await page.getByText("Completed sessions").waitFor();
    const text = await page.locator("main").innerText();
    check(/Campaign funding\s*\$30\.00/.test(text), "the dashboard shows the verified $30.00 funding");
    check(/Allocated rewards\s*\$15\.00/.test(text), "and $15.00 allocated to listener rewards");
    check(/Completed sessions\s*1/.test(text), "and one completed session");
    check(/Active campaigns\s*1/.test(text), "and one active campaign");
    await shot(page, "business_06_dashboard");

    await page.goto(`${APP}/reports`);
    await page.getByText("Accepted completions").first().waitFor();
    const download = page.waitForEvent("download");
    await page.getByRole("button", { name: "Export CSV" }).click();
    const csv = fs.readFileSync(await (await download).path(), "utf8");
    check(csv.startsWith("Period start,Participants joined,Submissions,Accepted completions"), "reports export a CSV");
    check(csv.split("\r\n").slice(1).some((line) => line.split(",")[3] === "1"), "with the accepted completion in it");
    check(!csv.includes(ana.email) && !csv.includes(ana.id), "and no personal data");
    await shot(page, "business_07_reports");

    await page.goto(`${APP}/transactions`);
    await page.getByRole("button", { name: "Receipt" }).click();
    await page.getByText("Sandbox receipt: test money").waitFor();
    check(true, "transactions show the sandbox purchase with a receipt");
    await shot(page, "business_08_transactions");

    await page.goto(`${APP}/team`);
    await page.getByLabel("Their email").fill(`ivy.${run}@example.test`);
    await page.getByRole("button", { name: "Create invitation" }).click();
    const link = await page.getByTestId("invite-link").textContent();
    check(/\/invite\?token=/.test(link || ""), "owners can invite their team with a one-time link");

    await page.goto(`${APP}/pricing`);
    await page.getByText("MoneyBeats Business economics").waitFor();
    const pricing = await page.locator("main").innerText();
    check(/Required price per campaign\s*\$2,000\.00/.test(pricing), "the simulator shows $2,000.00 for 100 × $10.00");
    check(/Listener rewards\s*\$10,000\.00/.test(pricing) && /MoneyBeats retains\s*\$10,000\.00/.test(pricing), "with the 50/50 split for 10 campaigns");
    check(pricing.includes("not actual revenue"), "and is labelled as illustrative");
    await shot(page, "business_09_pricing");

    // Narrow screens work too.
    const phone = await browser.newContext({ viewport: { width: 390, height: 844 }, deviceScaleFactor: 1, storageState: await owner.storageState() });
    const mobile = await phone.newPage();
    watch(mobile);
    await mobile.goto(`${APP}/dashboard`);
    await mobile.getByText("Completed sessions").waitFor();
    const overflow = await mobile.evaluate(() => document.documentElement.scrollWidth - window.innerWidth);
    check(overflow <= 1, "the dashboard fits a phone screen", `overflow ${overflow}px`);
    await shot(mobile, "business_10_mobile");
    await phone.close();

    check(errors.length === 0, "no page errors", errors.join(" | ").slice(0, 300));
  } catch (error) {
    console.error(error);
    failures++;
  } finally {
    await browser.close();
    // Stop the whole process group (npx and the Next.js server it started).
    if (server) process.kill(-server.pid, "SIGTERM");
  }
  console.log(failures === 0 ? "ALL BUSINESS CHECKS PASSED" : `${failures} CHECK(S) FAILED`);
  console.log(`Screenshots: ${SHOTS}`);
  process.exit(failures === 0 ? 0 : 1);
})();
