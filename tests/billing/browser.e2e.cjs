// Browser checks on the production build: phone layouts, PWA installability
// (Chrome's own installability check), the service worker and offline page.
const assert = require("node:assert/strict");
const { chromium, devices } = require("playwright");

const SITE = "http://localhost:3200";
const SUPA = "http://127.0.0.1:54321";
const SHOTS = process.env.SHOTS_DIR || require("node:path").join(require("node:os").tmpdir(), "buildbrief-shots");
require("node:fs").mkdirSync(SHOTS, { recursive: true });

const ALICE = { id: "11111111-1111-1111-1111-111111111111", email: "alice@example.test", token: "alice-token" };
const BOB = { id: "22222222-2222-2222-2222-222222222222", email: "bob@example.test", token: "bob-token" };

function sessionCookie(user) {
  const session = {
    access_token: user.token, refresh_token: "refresh", token_type: "bearer", expires_in: 3600,
    expires_at: Math.floor(Date.now() / 1000) + 3600,
    user: { id: user.id, email: user.email, aud: "authenticated", role: "authenticated", app_metadata: {}, user_metadata: {} },
  };
  return { name: "sb-127-auth-token", value: `base64-${Buffer.from(JSON.stringify(session)).toString("base64url")}`, url: SITE };
}

async function noSideScroll(page, label) {
  const { scroll, width } = await page.evaluate(() => ({ scroll: document.documentElement.scrollWidth, width: window.innerWidth }));
  assert.ok(scroll <= width + 1, `${label}: page is ${scroll}px wide on a ${width}px screen`);
}

(async () => {
  const ago = (h) => new Date(Date.now() - h * 3600_000).toISOString();
  await fetch(`${SUPA}/__test/seed`, {
    method: "POST",
    body: JSON.stringify({
      users: [ALICE, BOB],
      tables: {
        subscriptions: [{ user_id: ALICE.id, stripe_customer_id: "cus_QXg1o8vcGmoR32", stripe_subscription_id: "sub_123", plan: "pro_plus", status: "active", current_period_end: "2027-01-02T00:00:00Z", cancel_at_period_end: false }],
        generation_events: [
          { id: "e1", user_id: BOB.id, kind: "create", created_at: ago(2) },
          { id: "e2", user_id: BOB.id, kind: "build", created_at: ago(1) },
          { id: "e3", user_id: BOB.id, kind: "build", created_at: ago(1) },
          { id: "e4", user_id: ALICE.id, kind: "build", created_at: ago(1) },
        ],
        projects: [],
        profiles: [{ id: ALICE.id, display_name: "Alice" }, { id: BOB.id, display_name: "Bob" }],
      },
    }),
  });

  const browser = await chromium.launch();

  // ---- Phone layouts
  const phone = await browser.newContext({ ...devices["iPhone 14"] });
  let page = await phone.newPage();
  await page.goto(`${SITE}/pricing`);
  await noSideScroll(page, "pricing (signed out)");
  await page.screenshot({ path: `${SHOTS}/pricing-phone.png`, fullPage: true });
  for (const p of ["/terms", "/privacy", "/support", "/"]) {
    await page.goto(`${SITE}${p}`);
    await noSideScroll(page, p);
  }
  console.log("ok - public pages fit a phone screen (no sideways scrolling)");

  await phone.addCookies([sessionCookie(BOB)]);
  page = await phone.newPage();
  await page.goto(`${SITE}/settings?checkout=success#billing`);
  await page.getByText("Plan & billing").waitFor();
  assert.ok(await page.getByText("1 / 5").isVisible(), "blueprint usage shown");
  assert.ok(await page.getByText("2 / 5").isVisible(), "build usage shown");
  assert.ok(await page.getByText("Switching on your new plan").isVisible(), "waits for the webhook after checkout");
  await noSideScroll(page, "settings (Free)");
  await page.locator("#billing").screenshot({ path: `${SHOTS}/billing-free-phone.png` });
  await page.goto(`${SITE}/pricing`);
  assert.ok(await page.getByRole("button", { name: "Upgrade to Pro", exact: true }).isVisible());
  await page.screenshot({ path: `${SHOTS}/pricing-free-user-phone.png`, fullPage: true });
  console.log("ok - Free user sees usage, the post-checkout wait, and upgrade buttons on a phone");
  await phone.close();

  const alice = await browser.newContext({ viewport: { width: 1280, height: 900 } });
  await alice.addCookies([sessionCookie(ALICE)]);
  page = await alice.newPage();
  await page.goto(`${SITE}/settings#billing`);
  await page.getByText("Renews on").waitFor();
  assert.ok(await page.getByRole("button", { name: "Manage billing" }).isVisible());
  assert.equal(await page.getByRole("link", { name: /Upgrade|See Pro\+/ }).count(), 0, "Pro+ has nothing to upgrade to");
  await page.locator("#billing").screenshot({ path: `${SHOTS}/billing-proplus-desktop.png` });
  await page.goto(`${SITE}/pricing`);
  await page.screenshot({ path: `${SHOTS}/pricing-desktop.png`, fullPage: true });
  console.log("ok - Pro+ user sees renewal date and Manage billing");
  await alice.close();

  // ---- PWA: Chrome's own installability check, service worker, offline
  const ctx = await browser.newContext({ viewport: { width: 412, height: 915 } });
  page = await ctx.newPage();
  await page.goto(`${SITE}/`);
  await page.evaluate(() => navigator.serviceWorker.ready);
  await page.reload();
  const controlled = await page.evaluate(() => !!navigator.serviceWorker.controller);
  assert.ok(controlled, "service worker controls the page");
  const cdp = await ctx.newCDPSession(page);
  const { installabilityErrors } = await cdp.send("Page.getInstallabilityErrors");
  assert.deepEqual(installabilityErrors, [], `Chrome installability errors: ${JSON.stringify(installabilityErrors)}`);
  const manifest = await cdp.send("Page.getAppManifest");
  assert.equal(manifest.errors.length, 0, JSON.stringify(manifest.errors));
  console.log("ok - Chrome reports the site as installable, with a valid manifest and active service worker");

  const cached = await page.evaluate(async () => {
    const keys = await caches.keys();
    const all = [];
    for (const k of keys) for (const r of await (await caches.open(k)).keys()) all.push(new URL(r.url).pathname);
    return all;
  });
  assert.ok(cached.includes("/offline.html"));
  assert.ok(cached.every((p) => p === "/offline.html" || p.startsWith("/_next/static/") || /icon/.test(p)), `only static files cached: ${cached.join(", ")}`);
  console.log("ok - the service worker only caches static files (never pages or account data)");

  await ctx.setOffline(true);
  await page.goto(`${SITE}/dashboard`).catch(() => {});
  await page.getByText("You're offline").waitFor({ timeout: 5000 });
  await page.screenshot({ path: `${SHOTS}/offline-phone.png` });
  await ctx.setOffline(false);
  console.log("ok - offline navigation shows the friendly offline screen");

  await browser.close();
  console.log("\nall browser checks passed");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
