// Site-wide checks on the production build: security headers, broken links,
// console errors and Content-Security-Policy violations, automated
// accessibility checks (axe-core, WCAG 2.1 A/AA rules), keyboard and dialog
// behaviour, sign-up consent, "Download my data", built apps running under
// the security policy, and draft saving.
//
// Runs from tests/billing/run.sh (it needs the server and mocks it starts).
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { SAMPLE_BLUEPRINT } from "../../lib/sample-blueprint.ts";

const require = createRequire(import.meta.url);
const { chromium, devices } = require("playwright");
const AXE_SOURCE = readFileSync(require.resolve("axe-core/axe.min.js"), "utf8");

const SITE = "http://localhost:3200";
const SUPA = "http://127.0.0.1:54321";

const ALICE = { id: "11111111-1111-1111-1111-111111111111", email: "alice@example.test", token: "alice-token" };
const BOB = { id: "22222222-2222-2222-2222-222222222222", email: "bob@example.test", token: "bob-token" };

const PUBLIC_PAGES = ["/", "/pricing", "/sample", "/about", "/support", "/privacy", "/terms", "/refunds", "/cookies", "/auth/sign-in", "/auth/sign-up"];

// A tiny "built app" that needs inline scripts and eval (like a calculator).
const BUILT_APP = `<!DOCTYPE html><html><head><title>Calc</title></head><body>
<p id="out">waiting</p>
<script>document.getElementById("out").textContent = eval("6*7") === 42 ? "app works" : "broken";</script>
</body></html>`;

function sessionCookie(user) {
  const session = {
    access_token: user.token, refresh_token: "refresh", token_type: "bearer", expires_in: 3600,
    expires_at: Math.floor(Date.now() / 1000) + 3600,
    user: { id: user.id, email: user.email, aud: "authenticated", role: "authenticated", app_metadata: {}, user_metadata: {} },
  };
  return { name: "sb-127-auth-token", value: `base64-${Buffer.from(JSON.stringify(session)).toString("base64url")}`, url: SITE };
}

function project(id, user, name, extra = {}) {
  const now = new Date().toISOString();
  return {
    id, user_id: user.id, name, project_type: "Game", idea: SAMPLE_BLUEPRINT.projectOverview,
    target_user: "Casual players", preferred_tech: null, extra_requirements: null, status: "planning",
    generated_brief: SAMPLE_BLUEPRINT, generation_status: "done", generation_error: null, generation_started_at: null,
    app_html: null, app_status: null, app_error: null, app_started_at: null, created_at: now, updated_at: now, ...extra,
  };
}

// Records console errors and CSP violations for every page in a context.
async function watch(context) {
  const problems = [];
  await context.addInitScript(() => {
    document.addEventListener("securitypolicyviolation", (e) => {
      console.error(`CSP violation: ${e.violatedDirective} blocked ${e.blockedURI || "inline"}`);
    });
  });
  context.on("page", (page) => {
    page.on("console", (msg) => {
      if (msg.type() !== "error") return;
      // The 404 test page is supposed to answer 404.
      if (page.url().includes("does-not-exist") && msg.text().includes("status of 404")) return;
      problems.push(`${page.url()}: ${msg.text()}`);
    });
    page.on("pageerror", (err) => problems.push(`${page.url()}: ${err.message}`));
  });
  return problems;
}

async function axe(page, label) {
  await page.evaluate(AXE_SOURCE);
  const result = await page.evaluate(() =>
    axe.run(document, { runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa"] } })
  );
  const issues = result.violations.map(
    (v) => `${label}: [${v.impact}] ${v.id} - ${v.help}\n    ${v.nodes.slice(0, 3).map((n) => n.target.join(" ")).join("\n    ")}`
  );
  assert.equal(issues.length, 0, `accessibility problems:\n${issues.join("\n")}`);
}

async function noSideScroll(page, label) {
  const { scroll, width } = await page.evaluate(() => ({ scroll: document.documentElement.scrollWidth, width: window.innerWidth }));
  assert.ok(scroll <= width + 1, `${label}: page is ${scroll}px wide on a ${width}px screen`);
}

const ALICE_PROJECT = "aaaaaaaa-0000-4000-8000-000000000001";
const BOB_PROJECT = "bbbbbbbb-0000-4000-8000-000000000002";

await fetch(`${SUPA}/__test/seed`, {
  method: "POST",
  body: JSON.stringify({
    users: [ALICE, BOB],
    tables: {
      subscriptions: [{ user_id: ALICE.id, stripe_customer_id: "cus_QXg1o8vcGmoR32", stripe_subscription_id: "sub_123", plan: "pro_plus", status: "active", current_period_end: "2027-01-02T00:00:00Z", cancel_at_period_end: false }],
      generation_events: [
        { id: "e1", user_id: ALICE.id, kind: "create", project_id: ALICE_PROJECT, created_at: new Date().toISOString() },
        { id: "e2", user_id: BOB.id, kind: "build", project_id: BOB_PROJECT, created_at: new Date().toISOString() },
      ],
      projects: [
        project(ALICE_PROJECT, ALICE, "Bubble Pop", { app_html: BUILT_APP, app_status: "done", updated_at: new Date(Date.now() - 30_000).toISOString() }),
        project(BOB_PROJECT, BOB, "Bob's private project"),
      ],
      profiles: [{ id: ALICE.id, display_name: "Alice" }, { id: BOB.id, display_name: "Bob" }],
    },
  }),
});

// ---- Security headers
{
  const home = await fetch(`${SITE}/`);
  const csp = home.headers.get("content-security-policy") || "";
  for (const part of ["default-src 'self'", "object-src 'none'", "frame-ancestors 'none'", "base-uri 'self'", "form-action 'self'"]) {
    assert.ok(csp.includes(part), `CSP has ${part}: ${csp}`);
  }
  assert.ok(!csp.includes("unsafe-eval"), "no eval on ordinary pages");
  assert.ok(csp.includes(`connect-src 'self' ${SUPA}`), "the browser may only talk to us and Supabase");
  assert.equal(home.headers.get("x-frame-options"), "DENY");
  assert.equal(home.headers.get("x-content-type-options"), "nosniff");
  assert.equal(home.headers.get("referrer-policy"), "strict-origin-when-cross-origin");
  assert.match(home.headers.get("strict-transport-security") || "", /max-age=\d+/);
  assert.match(home.headers.get("permissions-policy") || "", /camera=\(\)/);
  assert.equal(home.headers.get("x-powered-by"), null, "doesn't advertise the framework");
  const projectPage = await fetch(`${SITE}/projects/${ALICE_PROJECT}`, { redirect: "manual" });
  assert.ok((projectPage.headers.get("content-security-policy") || "").includes("'unsafe-eval'"), "project pages let built apps use eval");
  const api = await fetch(`${SITE}/api/account/export`);
  assert.ok(api.headers.get("content-security-policy"), "API responses get the headers too");
  console.log("ok - security headers (CSP, HSTS, framing, sniffing, referrer, permissions) are sent");
}

const browser = await chromium.launch();

// ---- Public pages: console/CSP errors, accessibility, links
{
  const context = await browser.newContext({ viewport: { width: 1280, height: 900 } });
  const problems = await watch(context);
  const page = await context.newPage();
  const links = new Map(); // href -> page it was found on
  for (const path of [...PUBLIC_PAGES, "/auth/forgot-password", "/this-page-does-not-exist"]) {
    const res = await page.goto(`${SITE}${path}`);
    assert.equal(res.status(), path.includes("does-not-exist") ? 404 : 200, `${path} loads`);
    assert.equal(await page.locator("main#main").count(), 1, `${path} has a main landmark for the skip link`);
    assert.ok((await page.title()).length > 0, `${path} has a title`);
    await axe(page, path);
    for (const href of await page.$$eval("a[href]", (as) => as.map((a) => a.getAttribute("href")))) {
      if (href.startsWith("/") && !links.has(href)) links.set(href, path);
    }
  }
  assert.deepEqual(problems, [], `console errors or blocked content:\n${problems.join("\n")}`);
  console.log(`ok - ${PUBLIC_PAGES.length + 2} public pages (including the 404 page) load with no console errors, no CSP violations and no axe (WCAG 2.1 AA) violations`);

  const broken = [];
  for (const [href, from] of links) {
    const [path, hash] = href.split("#");
    const res = await fetch(`${SITE}${path || "/"}`, { redirect: "manual" });
    if (res.status >= 400) {
      broken.push(`${href} (on ${from}) → ${res.status}`);
      continue;
    }
    if (hash && res.status === 200) {
      const html = await res.text();
      if (!html.includes(`id="${hash}"`)) broken.push(`${href} (on ${from}) → no #${hash} on that page`);
    }
  }
  assert.deepEqual(broken, [], `broken links:\n${broken.join("\n")}`);
  console.log(`ok - all ${links.size} internal links on public pages work (including #section links)`);

  // Keyboard: the first Tab reaches "Skip to main content".
  await page.goto(`${SITE}/`);
  await page.keyboard.press("Tab");
  assert.equal(await page.evaluate(() => document.activeElement?.textContent?.trim()), "Skip to main content");
  await page.keyboard.press("Enter");
  assert.ok(page.url().endsWith("#main"), "skip link jumps to the main content");
  console.log("ok - keyboard users can skip straight to the main content");

  // Cookie preferences: no banner (nothing optional is used), dialog opens
  // from the footer, traps focus, closes with Escape, returns focus.
  await page.goto(`${SITE}/`);
  assert.equal(await page.getByRole("dialog").count(), 0, "no cookie banner when no optional cookies are used");
  const prefs = page.getByRole("button", { name: "Cookie preferences" });
  await prefs.click();
  const dialog = page.getByRole("dialog", { name: "Cookie preferences" });
  await dialog.waitFor();
  assert.ok(await dialog.evaluate((d) => d.contains(document.activeElement)), "focus moves into the dialog");
  for (let i = 0; i < 8; i++) await page.keyboard.press("Tab");
  assert.ok(await dialog.evaluate((d) => d.contains(document.activeElement)), "Tab stays inside the dialog");
  await axe(page, "cookie preferences dialog");
  await page.keyboard.press("Escape");
  await dialog.waitFor({ state: "detached" });
  assert.ok(await prefs.evaluate((b) => b === document.activeElement), "focus returns to the button that opened it");
  console.log("ok - cookie preferences: no banner needed, accessible dialog from the footer (focus trap, Escape, focus return)");

  // Sign-up needs the age/terms agreement, checked again on the server.
  await page.goto(`${SITE}/auth/sign-up`);
  const agree = page.locator("#agreeTerms");
  assert.equal(await agree.isChecked(), false, "agreement box starts unticked");
  await page.fill("#email", "new@example.test");
  await page.fill("#password", "long-enough-password");
  await agree.evaluate((el) => el.removeAttribute("required")); // get past the browser's own check
  await page.getByRole("button", { name: "Create account" }).click();
  await page.getByRole("alert").filter({ hasText: "Please confirm you're 16 or older" }).waitFor();
  console.log("ok - sign-up is refused by the server without the age and terms agreement");
  await context.close();
}

// ---- Phone layouts for the new pages
{
  const phone = await browser.newContext({ ...devices["iPhone 14"] });
  const page = await phone.newPage();
  for (const path of ["/sample", "/about", "/refunds", "/cookies", "/privacy", "/terms"]) {
    await page.goto(`${SITE}${path}`);
    await noSideScroll(page, path);
  }
  await page.goto(`${SITE}/sample`);
  await page.locator('summary[aria-label="Menu"]').click();
  assert.ok(await page.getByRole("link", { name: "Sample blueprint" }).first().isVisible(), "phone menu opens");
  await phone.close();
  console.log("ok - new pages fit a phone screen, and the phone menu opens");
}

// ---- Download my data
{
  const anon = await fetch(`${SITE}/api/account/export`);
  assert.equal(anon.status, 401, "signed-out visitors get nothing");
  const cookie = sessionCookie(ALICE);
  const res = await fetch(`${SITE}/api/account/export`, { headers: { cookie: `${cookie.name}=${cookie.value}` } });
  assert.equal(res.status, 200);
  assert.match(res.headers.get("content-disposition") || "", /attachment; filename="buildbrief-data-\d{4}-\d{2}-\d{2}\.json"/);
  assert.equal(res.headers.get("cache-control"), "no-store");
  const text = await res.text();
  const data = JSON.parse(text);
  assert.equal(data.account.email, ALICE.email);
  assert.deepEqual(data.projects.map((p) => p.id), [ALICE_PROJECT]);
  assert.equal(data.subscription.plan, "pro_plus");
  assert.equal(data.usageHistory.length, 1);
  assert.ok(!text.includes(BOB.id) && !text.includes("Bob's private project"), "nobody else's data is included");
  console.log("ok - Download my data: signed-in user gets only their own account, projects, plan and usage");
}

// ---- Signed-in pages
{
  // A visitor in another time zone and language than the server, so anything
  // that renders differently in the browser than on the server shows up as a
  // hydration error in the console check below.
  const context = await browser.newContext({ viewport: { width: 1280, height: 900 }, timezoneId: "America/Toronto", locale: "en-CA" });
  await context.addCookies([sessionCookie(ALICE)]);
  const problems = await watch(context);
  const page = await context.newPage();
  for (const path of ["/dashboard", "/settings", "/projects/new", `/projects/${ALICE_PROJECT}`]) {
    const res = await page.goto(`${SITE}${path}`);
    assert.equal(res.status(), 200, `${path} loads`);
    await axe(page, path);
  }
  await page.goto(`${SITE}/settings`);
  // Renewal is 2027-01-02 00:00 UTC, which is still January 1 in Toronto.
  await page.getByText("Renews on January 1, 2027.").waitFor();
  const download = page.getByRole("link", { name: "Download my data" });
  assert.equal(await download.getAttribute("href"), "/api/account/export");
  assert.ok(await page.getByRole("link", { name: "Help & support" }).isVisible(), "help is one click away");
  console.log("ok - signed-in pages pass axe checks; renewal date is shown in the visitor's own time zone; Settings has Download my data; sidebar links to Help & support");

  // The AI label sits on the blueprint.
  await page.goto(`${SITE}/projects/${ALICE_PROJECT}`);
  assert.ok(await page.getByText("Written by AI (Anthropic's Claude)").isVisible(), "blueprints are labelled as AI-written");

  // A built app (inline script + eval) runs inside the sandboxed preview.
  await page.getByRole("button", { name: "Open my app" }).first().click();
  const frame = page.frameLocator('iframe[title="Bubble Pop app preview"]');
  await frame.getByText("app works").waitFor({ timeout: 10000 });
  const sandbox = await page.locator('iframe[title="Bubble Pop app preview"]').getAttribute("sandbox");
  assert.ok(!sandbox.includes("allow-same-origin"), "built apps can't reach the account");
  await axe(page, "app builder");
  await page.keyboard.press("Escape");
  console.log("ok - built apps still run in the sandboxed preview under the security policy, labelled as AI-written");

  // Draft saving on the new-project form.
  await page.goto(`${SITE}/projects/new`);
  await page.fill("#idea", "A tiny journal that asks one kind question each evening.");
  await page.waitForTimeout(300);
  await page.reload();
  await page.getByText("We restored the idea you were working on").waitFor();
  assert.equal(await page.inputValue("#idea"), "A tiny journal that asks one kind question each evening.");
  await page.getByRole("button", { name: "Start fresh" }).click();
  assert.equal(await page.inputValue("#idea"), "");
  console.log("ok - the new-project form keeps a draft through a reload, and Start fresh clears it");

  assert.deepEqual(problems, [], `console errors or blocked content:\n${problems.join("\n")}`);
  console.log("ok - no console errors or CSP violations on signed-in pages or in the built app");
  await context.close();
}

// ---- Rate limiting (last: it uses up Alice's export allowance)
{
  const cookie = sessionCookie(ALICE);
  const statuses = [];
  for (let i = 0; i < 6; i++) {
    const res = await fetch(`${SITE}/api/account/export`, { headers: { cookie: `${cookie.name}=${cookie.value}` } });
    statuses.push(res.status);
  }
  assert.equal(statuses.at(-1), 429, `too many requests are slowed down: ${statuses.join(",")}`);
  console.log("ok - repeated requests are rate limited (429)");
}

await browser.close();
console.log("\nall site checks passed");
