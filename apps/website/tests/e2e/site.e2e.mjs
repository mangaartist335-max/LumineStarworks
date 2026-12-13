// End-to-end checks for the BuildBrief website, against a production build.
// Run through tests/e2e/run.sh (which builds and starts the site).
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { PLANS as APP_PLANS } from "../../../../lib/plans.ts";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");
const here = dirname(fileURLToPath(import.meta.url));
const AXE = readFileSync(join(here, "..", "..", "node_modules", "axe-core", "axe.min.js"), "utf8");
const BASE = process.env.SITE_URL || "http://localhost:3300";
const APP = "https://buildbrief-beta.vercel.app";
const LANDING = ["/create-apps", "/create-websites", "/create-games", "/for-developers", "/for-creators", "/for-businesses"];
const ROUTES = ["/", "/features", "/playground", "/showcase", "/download", "/pricing", "/docs", "/changelog", "/support", ...LANDING];
const UA = {
  windows: "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36",
  mac: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
  android: "Mozilla/5.0 (Linux; Android 14; SM-S921B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36",
  iphone: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1",
  linux: "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36",
};

let passed = 0;
async function check(name, fn) {
  await fn();
  passed += 1;
  console.log(`ok - ${name}`);
}

function watchConsole(page, problems) {
  page.on("console", (m) => {
    if (m.type() === "error" || m.type() === "warning") problems.push(`${m.type()} on ${page.url()}: ${m.text().slice(0, 240)}`);
  });
  page.on("pageerror", (e) => problems.push(`page error on ${page.url()}: ${e.message}`));
}

async function axe(page, label) {
  await page.evaluate(AXE);
  const result = await page.evaluate(() =>
    // Sample apps run in sandboxed (opaque-origin) frames that axe can't enter by design.
    axe.run(document, { iframes: false, runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"] } }),
  );
  const violations = result.violations.map((v) => `${v.id} (${v.nodes.length}): ${v.nodes.slice(0, 2).map((n) => n.target.join(" ")).join(" | ")}`);
  assert.deepEqual(violations, [], `accessibility problems on ${label}`);
}

async function scrollThrough(page) {
  const height = await page.evaluate(() => document.body.scrollHeight);
  for (let y = 0; y < height; y += 500) {
    await page.evaluate((top) => window.scrollTo(0, top), y);
    await page.waitForTimeout(60);
  }
  await page.evaluate(() => window.scrollTo(0, 0));
}

(async () => {
  const browser = await chromium.launch();
  const problems = [];

  await check("security headers on pages, and a locked-down policy for sample apps", async () => {
    const page = await fetch(`${BASE}/`);
    const csp = page.headers.get("content-security-policy") || "";
    assert.match(csp, /default-src 'self'/);
    assert.match(csp, /frame-ancestors 'none'/);
    assert.match(csp, /object-src 'none'/);
    assert.doesNotMatch(csp, /unsafe-eval/, "no eval in production");
    assert.equal(page.headers.get("x-frame-options"), "DENY");
    assert.equal(page.headers.get("x-content-type-options"), "nosniff");
    assert.ok(page.headers.get("referrer-policy"));
    assert.ok(page.headers.get("permissions-policy"));
    assert.equal(page.headers.get("x-powered-by"), null);
    const sample = await fetch(`${BASE}/samples/comet-dash.html`);
    assert.equal(sample.status, 200);
    assert.match(sample.headers.get("content-security-policy") || "", /default-src 'none'.*frame-ancestors 'self'/);
    assert.equal(sample.headers.get("x-frame-options"), "SAMEORIGIN");
  });

  await check("every page loads with its own title, description and canonical URL", async () => {
    const titles = new Set();
    for (const route of ROUTES) {
      const res = await fetch(BASE + route);
      assert.equal(res.status, 200, route);
      const html = await res.text();
      const title = html.match(/<title>([^<]+)<\/title>/)?.[1];
      assert.ok(title, `${route} title`);
      assert.ok(!titles.has(title), `${route} title is unique`);
      titles.add(title);
      assert.match(html, /<meta name="description" content="[^"]{40,}"/, `${route} description`);
      assert.match(html, /<link rel="canonical" href="[^"]+"/, `${route} canonical`);
      assert.match(html, /<meta property="og:image"/, `${route} sharing image`);
      assert.equal((html.match(/<h1[\s>]/g) || []).length, 1, `${route} has exactly one h1`);
    }
    const missing = await fetch(`${BASE}/no-such-page`);
    assert.equal(missing.status, 404);
  });

  await check("sitemap, robots and the sharing image", async () => {
    const sitemap = await (await fetch(`${BASE}/sitemap.xml`)).text();
    for (const route of ROUTES) assert.ok(sitemap.includes(`${route === "/" ? "" : route}</loc>`), `sitemap lists ${route}`);
    const robots = await (await fetch(`${BASE}/robots.txt`)).text();
    assert.match(robots, /Sitemap: .*\/sitemap\.xml/);
    const og = await fetch(`${BASE}/opengraph-image`);
    assert.equal(og.status, 200);
    assert.equal(og.headers.get("content-type"), "image/png");
  });

  await check("legal pages point to the reviewed copies in the BuildBrief app", async () => {
    for (const route of ["privacy", "terms", "refunds", "cookies"]) {
      const res = await fetch(`${BASE}/${route}`, { redirect: "manual" });
      assert.ok([307, 308].includes(res.status), `${route} redirects`);
      assert.equal(res.headers.get("location"), `${APP}/${route}`);
    }
  });

  await check("every page passes WCAG 2.2 AA checks (desktop and phone) and breaks no security-policy rule", async () => {
    for (const [width, height, mobile] of [
      [1440, 900, false],
      [390, 844, true],
    ]) {
      const ctx = await browser.newContext({ viewport: { width, height }, isMobile: mobile, hasTouch: mobile, reducedMotion: "reduce" });
      await ctx.addInitScript(() => {
        window.__cspViolations = [];
        document.addEventListener("securitypolicyviolation", (e) => window.__cspViolations.push(`${e.violatedDirective} ${e.blockedURI} ${e.sourceFile}`));
      });
      const page = await ctx.newPage();
      watchConsole(page, problems);
      for (const route of ROUTES) {
        await page.goto(BASE + route, { waitUntil: "networkidle" });
        await axe(page, `${route} at ${width}px`);
        assert.deepEqual(await page.evaluate(() => window.__cspViolations), [], `${route}: nothing is blocked by the security policy`);
      }
      await ctx.close();
    }
  });

  await check("nothing overflows sideways from 320px phones to 4K screens", async () => {
    for (const width of [320, 390, 768, 1280, 3840]) {
      const ctx = await browser.newContext({ viewport: { width, height: 900 } });
      const page = await ctx.newPage();
      watchConsole(page, problems);
      for (const route of ROUTES) {
        await page.goto(BASE + route, { waitUntil: "networkidle" });
        await scrollThrough(page);
        const { scroll, client } = await page.evaluate(() => ({ scroll: document.documentElement.scrollWidth, client: document.documentElement.clientWidth }));
        assert.ok(scroll <= client, `${route} at ${width}px is ${scroll}px wide`);
      }
      await ctx.close();
    }
  });

  await check("internal links all lead somewhere", async () => {
    const seen = new Set();
    for (const route of ROUTES) {
      const html = await (await fetch(BASE + route)).text();
      for (const [, href] of html.matchAll(/href="(\/[^"#]*)/g)) {
        if (href.startsWith("/_next") || seen.has(href)) continue;
        seen.add(href);
        const res = await fetch(BASE + href, { redirect: "manual" });
        assert.ok(res.status < 400, `${href} from ${route} returned ${res.status}`);
      }
    }
    assert.ok(seen.size >= 12);
  });

  await check("header: sticky, Product and Resources menus work with keyboard, mobile menu traps focus", async () => {
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 800 } });
    const page = await ctx.newPage();
    watchConsole(page, problems);
    await page.goto(`${BASE}/`, { waitUntil: "networkidle" });
    const header = page.locator("header").first();
    const before = await header.evaluate((el) => getComputedStyle(el).backgroundColor);
    await page.mouse.wheel(0, 600);
    await page.waitForTimeout(500);
    const after = await header.evaluate((el) => getComputedStyle(el).backgroundColor);
    assert.notEqual(before, after, "header gains a background when scrolling");
    assert.equal(await header.evaluate((el) => el.getBoundingClientRect().top), 0, "header stays at the top");

    const resources = page.getByRole("button", { name: "Resources" });
    await resources.focus();
    await page.keyboard.press("ArrowDown");
    await page.waitForTimeout(250);
    assert.equal(await resources.getAttribute("aria-expanded"), "true");
    assert.equal(await page.evaluate(() => document.activeElement?.textContent?.includes("Documentation")), true, "first item focused");
    await page.keyboard.press("ArrowDown");
    assert.equal(await page.evaluate(() => document.activeElement?.textContent?.includes("Changelog")), true);
    await page.keyboard.press("Escape");
    await page.waitForTimeout(250);
    assert.equal(await resources.getAttribute("aria-expanded"), "false");
    assert.equal(await page.evaluate(() => document.activeElement?.textContent?.trim()), "Resources", "focus returns to the button");
    await resources.click();
    await page.getByRole("link", { name: /Changelog/ }).first().click();
    await page.waitForURL(/\/changelog$/);

    const product = page.getByRole("button", { name: "Product" });
    await product.focus();
    await page.keyboard.press("ArrowDown");
    await page.waitForTimeout(250);
    assert.equal(await page.evaluate(() => document.activeElement?.textContent?.includes("Features")), true, "Product menu opens on Features");
    await page.keyboard.press("Escape");
    await product.click();
    await page.getByRole("link", { name: /Create games/ }).first().click();
    await page.waitForURL(/\/create-games$/);
    await ctx.close();

    const phone = await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true });
    const m = await phone.newPage();
    watchConsole(m, problems);
    await m.goto(`${BASE}/`, { waitUntil: "networkidle" });
    await m.getByRole("button", { name: "Open menu" }).click();
    const dialog = m.getByRole("dialog", { name: "Menu" });
    await dialog.waitFor();
    for (let i = 0; i < 14; i++) await m.keyboard.press("Tab");
    assert.equal(await m.evaluate(() => !!document.activeElement?.closest("[role=dialog]")), true, "focus stays in the menu");
    await m.keyboard.press("Escape");
    await dialog.waitFor({ state: "detached" });
    assert.equal(await m.evaluate(() => document.activeElement?.getAttribute("aria-label")), "Open menu", "focus returns to the menu button");
    await m.getByRole("button", { name: "Open menu" }).click();
    await m.getByRole("dialog", { name: "Menu" }).getByRole("link", { name: "Pricing" }).click();
    await m.waitForURL(/\/pricing$/);
    await m.getByRole("dialog").waitFor({ state: "detached" });
    await phone.close();
  });

  await check("playground: describe → plan → play, with an honest note when the idea is edited", async () => {
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 } });
    const page = await ctx.newPage();
    watchConsole(page, problems);
    await page.goto(`${BASE}/playground`, { waitUntil: "networkidle" });
    await page.getByRole("button", { name: /Arcade game/ }).click();
    const idea = page.getByLabel("Your idea");
    assert.match(await idea.inputValue(), /spaceship/);
    await page.getByRole("button", { name: "Generate blueprint" }).click();
    await page.getByRole("heading", { name: "Comet Dash" }).waitFor();
    for (const section of ["Overview", "Main features", "Screens", "Tech stack", "Two-day build plan"]) {
      await page.getByRole("heading", { name: section }).waitFor();
    }
    assert.equal(await page.getByText("You changed the idea").count(), 0, "no notice for the untouched example");
    await page.getByRole("button", { name: "Build app" }).click();
    const frame = page.locator('iframe[title="Comet Dash — example app"]');
    await frame.waitFor();
    assert.equal(await frame.getAttribute("sandbox"), "allow-scripts", "sample apps are sandboxed");
    await frame.scrollIntoViewIfNeeded();
    const game = page.frameLocator('iframe[title="Comet Dash — example app"]');
    await game.getByRole("button", { name: "Play" }).click();
    await page.waitForTimeout(1500);
    assert.ok(Number(await game.locator("#score").textContent()) > 0, "the game runs and scores");

    await page.getByRole("button", { name: "Restart demo" }).click();
    await page.getByRole("button", { name: /Fitness dashboard/ }).click();
    await page.getByLabel("Your idea").fill("A dog-walking schedule for my street");
    await page.getByRole("button", { name: "Generate blueprint" }).click();
    await page.getByText("You changed the idea").waitFor();
    await page.getByRole("heading", { name: "FitTrack" }).waitFor();
    assert.equal(await page.getByRole("link", { name: /Build it for real in BuildBrief/ }).getAttribute("href"), `${APP}/projects/new`);
    await axe(page, "playground blueprint");
    await ctx.close();
  });

  await check("showcase: search and filters work, and every example plays in a sandboxed preview", async () => {
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 }, reducedMotion: "reduce" });
    const page = await ctx.newPage();
    watchConsole(page, problems);
    await page.goto(`${BASE}/showcase`, { waitUntil: "networkidle" });
    const cards = page.locator("main li h2");
    assert.equal(await cards.count(), 9);
    await page.getByLabel("Search example projects").fill("cart shop");
    await page.waitForTimeout(300);
    assert.deepEqual((await cards.allTextContents()).map((t) => t.replace(/^\W+/u, "").trim()), ["Pebble & Pine"], "search finds the shop");
    await page.getByLabel("Search example projects").fill("zzzz");
    await page.getByText(/No example matches/).waitFor();
    await page.getByRole("button", { name: "show everything" }).click();
    await page.waitForTimeout(300);
    assert.equal(await cards.count(), 9);
    await page.getByRole("button", { name: /^Games/ }).click();
    await page.waitForTimeout(300);
    assert.deepEqual((await cards.allTextContents()).map((t) => t.replace(/^\W+/u, "").trim()).sort(), ["Bubble Pop", "Comet Dash"]);
    await page.getByRole("button", { name: /^All/ }).click();
    await page.waitForTimeout(300);
    for (const name of ["FitTrack", "Juniper Studio", "Flow Board", "Shopkeeper", "Pixel Paint", "Bubble Pop", "Beat Pad", "Comet Dash", "Pebble & Pine"]) {
      const opener = page.getByRole("button", { name: `Preview ${name}` });
      await opener.click();
      const dialog = page.getByRole("dialog", { name });
      await dialog.waitFor();
      const frame = dialog.locator("iframe");
      assert.equal(await frame.getAttribute("sandbox"), "allow-scripts");
      await page.frameLocator(`iframe[title="${name} — example app"]`).locator("body").waitFor();
      if (name === "Pixel Paint") await axe(page, "showcase preview dialog");
      await page.keyboard.press("Escape");
      await dialog.waitFor({ state: "hidden" });
      assert.equal(await page.evaluate(() => document.activeElement?.getAttribute("aria-label")), `Preview ${name}`, "focus returns to the card");
    }
    await ctx.close();
  });

  await check("download center: detects the platform, never offers an installer or update that doesn't exist", async () => {
    const expectations = [
      [UA.windows, 0, "windows", "BuildBrief for Windows"],
      [UA.mac, 0, "macos", "BuildBrief on a Mac"],
      [UA.mac, 5, "ios", "BuildBrief on iPhone and iPad"],
      [UA.android, 0, "android", "BuildBrief on Android"],
      [UA.iphone, 0, "ios", "BuildBrief on iPhone and iPad"],
      [UA.linux, 0, "web", "BuildBrief in your browser"],
    ];
    for (const [userAgent, touch, id, heading] of expectations) {
      const ctx = await browser.newContext({ userAgent, viewport: { width: 1280, height: 900 }, hasTouch: touch > 0 });
      if (touch) await ctx.addInitScript(() => Object.defineProperty(navigator, "maxTouchPoints", { get: () => 5 }));
      const page = await ctx.newPage();
      watchConsole(page, problems);
      await page.goto(`${BASE}/download`, { waitUntil: "networkidle" });
      await page.getByRole("heading", { name: heading }).waitFor();
      const selected = page.getByRole("tab", { selected: true });
      assert.match((await selected.textContent()) || "", /Your device/, `${id} tab marked as this device`);
      await ctx.close();
    }

    const ctx = await browser.newContext({ userAgent: UA.windows, viewport: { width: 1280, height: 900 } });
    const page = await ctx.newPage();
    watchConsole(page, problems);
    await page.goto(`${BASE}/download`, { waitUntil: "networkidle" });
    await page.getByText("Native app: coming soon").waitFor();
    await page.getByText(/isn't released yet/).first().waitFor();
    assert.equal(await page.locator('[data-testid="installer-download"]').count(), 0, "no installer button without a real release");
    assert.equal(await page.locator('a[href$=".exe"], a[href$=".msi"], a[download]').count(), 0, "no download links at all");
    assert.equal(await page.getByRole("link", { name: /Open BuildBrief in your browser/ }).getAttribute("href"), APP);
    await page.getByRole("tab", { selected: true }).focus();
    await page.keyboard.press("ArrowRight");
    await page.getByRole("heading", { name: "BuildBrief on a Mac" }).waitFor();
    assert.match(page.url(), /platform=macos/);
    await page.keyboard.press("End");
    await page.getByRole("heading", { name: "BuildBrief on iPhone and iPad" }).waitFor();
    await axe(page, "download center");
    await page.goto(`${BASE}/download?platform=android`, { waitUntil: "networkidle" });
    await page.getByRole("heading", { name: "BuildBrief on Android" }).waitFor();

    // Without a release, the thank-you page and the update feed don't pretend.
    let downloads = 0;
    page.on("download", () => downloads++);
    await page.goto(`${BASE}/download/thank-you?platform=windows`, { waitUntil: "networkidle" });
    await page.getByRole("heading", { name: "The Windows app isn't available yet" }).waitFor();
    await page.waitForTimeout(1000);
    assert.equal(downloads, 0, "no download starts without a release");
    assert.equal(await page.locator('a[href$=".exe"], a[href$=".msi"]').count(), 0, "no installer links on the thank-you page");
    assert.equal(await page.getByRole("link", { name: "Open BuildBrief in your browser" }).getAttribute("href"), APP);
    await axe(page, "thank-you page without a release");
    const feed = await page.request.get(`${BASE}/releases/windows/stable/latest.json`);
    assert.equal(feed.status(), 404, "no update feed without an approved release");
    await ctx.close();
  });

  await check("pricing matches the app and every purchase goes through the app's checkout", async () => {
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 }, reducedMotion: "reduce" });
    const page = await ctx.newPage();
    watchConsole(page, problems);
    await page.goto(`${BASE}/pricing`, { waitUntil: "networkidle" });
    const text = await page.locator("main").innerText();
    for (const id of ["free", "pro", "pro_plus"]) {
      const plan = APP_PLANS[id];
      const price = plan.priceMonthly === 0 ? "$0" : plan.priceMonthly % 1 === 0 ? `$${plan.priceMonthly}` : `$${plan.priceMonthly.toFixed(2)}`;
      assert.ok(text.includes(price), `${plan.name} price ${price}`);
      assert.ok(text.includes(String(plan.blueprintsPerDay)) && text.includes(String(plan.buildsPerDay)), `${plan.name} allowances`);
    }
    assert.equal(await page.getByRole("link", { name: "Start free" }).first().getAttribute("href"), `${APP}/auth/sign-up`);
    assert.equal(await page.getByRole("link", { name: "Get Pro in the BuildBrief app" }).getAttribute("href"), `${APP}/pricing`);
    assert.equal(await page.getByRole("link", { name: "Get Pro+ in the BuildBrief app" }).getAttribute("href"), `${APP}/pricing`);
    const faq = page.locator("details").first();
    await faq.locator("summary").press("Enter");
    assert.equal(await faq.evaluate((el) => el.open), true, "FAQ opens from the keyboard");
    await ctx.close();
  });

  await check("reduced motion: content is still, visible and the preview doesn't cycle", async () => {
    const ctx = await browser.newContext({ viewport: { width: 1440, height: 900 }, reducedMotion: "reduce" });
    const page = await ctx.newPage();
    await page.goto(`${BASE}/`, { waitUntil: "networkidle" });
    assert.equal(await page.locator("h1").evaluate((el) => getComputedStyle(el).animationName), "none");
    const pressed = () => page.locator('[aria-label="Product preview"] [aria-pressed="true"]').textContent();
    const first = await pressed();
    await page.waitForTimeout(5000);
    assert.equal(await pressed(), first, "the product preview stays on one screen");
    await scrollThrough(page);
    const hidden = await page.evaluate(() => [...document.querySelectorAll("main section *")].filter((el) => el.style.opacity === "0").length);
    assert.equal(hidden, 0, "nothing is left hidden waiting for an animation");
    await ctx.close();
  });

  await check("without JavaScript, every page's content is readable", async () => {
    const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 }, javaScriptEnabled: false });
    const page = await ctx.newPage();
    for (const route of ROUTES) {
      await page.goto(BASE + route);
      await page.waitForTimeout(1200);
      assert.equal(await page.locator("h1").isVisible(), true, `${route} h1`);
      const invisible = await page.evaluate(() => [...document.querySelectorAll("main h2")].filter((h) => getComputedStyle(h).opacity === "0" || getComputedStyle(h.parentElement).opacity === "0").length);
      assert.equal(invisible, 0, `${route} headings visible`);
    }
    await ctx.close();
  });

  assert.deepEqual(problems, [], `console errors:\n${problems.join("\n")}`);
  console.log("ok - no console errors or warnings anywhere");
  await browser.close();
  console.log(`\nall ${passed + 1} website checks passed`);
})().catch((error) => {
  console.error(error);
  process.exit(1);
});
