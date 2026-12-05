// Walks through the phone app like a person would, using its web build at
// iPhone size, against the same production server and mocks as the other
// suites: welcome, sign in (wrong then right password), every tab, a project
// and its tabs, playing a built app, Download my data, sign out, sign up
// (agreement required) and password reset. Fails on any console error.
//
// Runs from tests/billing/run.sh, which exports the app to MOBILE_WEB_DIR
// (and runs node with --experimental-strip-types for the sample blueprint).
// On a phone the app calls the API directly; in a browser that would be
// blocked as cross-origin, so this test's browser allows it.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const { chromium } = require("playwright");

const ROOT = process.env.MOBILE_WEB_DIR;
const APP = "http://localhost:8082";
const SUPA = "http://127.0.0.1:54321";
const MIA = { id: "33333333-3333-3333-3333-333333333333", email: "mia@example.test", token: "mia-token", password: "a-good-long-password", metadata: { display_name: "Mia" } };
const PROJECT = "cccccccc-0000-4000-8000-000000000003";
const BUILT_APP = `<!DOCTYPE html><html><body><h1 id="t">waiting</h1><script>document.getElementById("t").textContent = "Bubble Pop works";</script></body></html>`;
// Expo's notifications library warns about this in browsers only.
const KNOWN_WEB_ONLY = [/expo-notifications\] Listening to push token changes is not yet fully supported on web/];

// Serves the exported app, sending every route to index.html (single-page app).
function serve() {
  const types = { ".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".png": "image/png", ".ico": "image/x-icon", ".json": "application/json", ".ttf": "font/ttf", ".wav": "audio/wav" };
  return http
    .createServer((req, res) => {
      let file = path.join(ROOT, decodeURIComponent(new URL(req.url, APP).pathname));
      if (!file.startsWith(ROOT) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) file = path.join(ROOT, "index.html");
      res.writeHead(200, { "content-type": types[path.extname(file)] || "application/octet-stream" });
      fs.createReadStream(file).pipe(res);
    })
    .listen(8082);
}

(async () => {
  assert.ok(ROOT && fs.existsSync(path.join(ROOT, "index.html")), "MOBILE_WEB_DIR must hold the exported app");
  const { SAMPLE_BLUEPRINT: brief } = await import("../../lib/sample-blueprint.ts");
  const now = new Date().toISOString();
  await fetch(`${SUPA}/__test/seed`, {
    method: "POST",
    body: JSON.stringify({
      users: [MIA],
      tables: {
        subscriptions: [],
        generation_events: [],
        profiles: [{ id: MIA.id, display_name: "Mia" }],
        projects: [{
          id: PROJECT, user_id: MIA.id, name: "Bubble Pop", project_type: "Game", idea: brief.projectOverview, target_user: "Casual players",
          preferred_tech: null, extra_requirements: null, status: "building", generated_brief: brief, generation_status: "done", generation_error: null,
          generation_started_at: null, app_html: BUILT_APP, app_status: "done", app_error: null, app_started_at: null, created_at: now, updated_at: now,
        }],
      },
    }),
  });

  const server = serve();
  const browser = await chromium.launch({ args: ["--disable-web-security"] });
  const context = await browser.newContext({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true, timezoneId: "America/Toronto", locale: "en-CA" });
  const page = await context.newPage();
  const problems = [];
  page.on("console", (m) => {
    if (m.type() !== "error" && m.type() !== "warning") return;
    if (KNOWN_WEB_ONLY.some((re) => re.test(m.text()))) return;
    // The wrong-password step is supposed to get a 400 from sign-in.
    if (m.text().includes("status of 400") && expectingBadPassword) return;
    problems.push(`${m.type()}: ${m.text().slice(0, 300)}`);
  });
  page.on("pageerror", (e) => problems.push(`page error: ${e.message}`));
  let expectingBadPassword = false;

  // Taps whatever is actually on screen with this text, like a finger would.
  // (Inactive tabs stay loaded underneath, so plain selectors can find
  // hidden copies.)
  async function tap(text, { exact = true } = {}) {
    for (let tries = 0; tries < 25; tries++) {
      const point = await page.evaluate(([text, exact]) => {
        const re = exact ? null : new RegExp(text);
        const matches = [...document.querySelectorAll("body *")].filter((el) => {
          const t = (el.innerText || "").trim();
          return el.children.length <= 3 && t.length < 80 && (exact ? t === text : re.test(t));
        });
        for (const el of matches.reverse()) {
          const r = el.getBoundingClientRect();
          if (!r.width || !r.height || r.top < 0 || r.bottom > innerHeight) continue;
          const x = r.left + r.width / 2, y = r.top + r.height / 2;
          const top = document.elementFromPoint(x, y);
          if (top && (el.contains(top) || top.contains(el))) return [x, y];
        }
        return null;
      }, [text, exact]);
      if (point) {
        await page.mouse.click(point[0], point[1]);
        await page.waitForTimeout(500);
        return;
      }
      await page.waitForTimeout(300);
    }
    throw new Error(`nothing on screen says "${text}"`);
  }
  const onScreen = async (text) => page.evaluate((t) => document.body.innerText.includes(t), text);
  const scrollIntoView = (text) =>
    page.evaluate((t) => {
      const el = [...document.querySelectorAll("body *")].find((e) => e.children.length <= 2 && (e.innerText || "").trim() === t && e.getBoundingClientRect().height);
      el?.scrollIntoView({ inline: "center", block: "center" });
    }, text);
  const field = (placeholder) => page.locator(`input[placeholder="${placeholder}"] >> visible=true`).first();

  await page.goto(`${APP}/`);
  await page.getByText("From idea").waitFor();
  console.log("ok - welcome screen");

  await tap("I already have an account");
  await field("you@example.com").fill(MIA.email);
  await field("••••••••").fill("not-the-password");
  expectingBadPassword = true;
  await tap("Sign in");
  await page.getByText("That email and password don't match an account.").waitFor();
  expectingBadPassword = false;
  await field("••••••••").fill(MIA.password);
  await tap("Sign in");
  await page.getByRole("tab", { name: "Home" }).waitFor();
  assert.ok(await onScreen("Mia"), "greets the person by name");
  console.log("ok - sign in: a wrong password gets a friendly message, the right one opens Home");

  // The same project appears once on Home, not twice.
  const cards = await page.evaluate(() => [...document.querySelectorAll("body *")].filter((e) => e.children.length === 0 && e.textContent === "Bubble Pop" && e.getBoundingClientRect().height).length);
  assert.equal(cards, 1, "a project shows once on the home screen");
  for (const tab of ["Projects", "Templates", "Settings", "Home"]) {
    await page.getByRole("tab", { name: tab }).click();
    await page.waitForTimeout(400);
  }
  await tap("Create");
  await page.waitForURL(/create/);
  console.log("ok - every tab opens, including by tapping the word Create, and Home lists each project once");

  await page.getByRole("tab", { name: "Projects" }).click();
  await tap("Bubble Pop");
  await page.waitForURL(/project\//);
  for (const t of ["Build App", "Features", "Tasks", "Blueprint"]) {
    await scrollIntoView(t);
    await tap(t);
  }
  assert.ok(await onScreen("written by AI (Anthropic's Claude)"), "the blueprint says it was written by AI");
  await scrollIntoView("Overview");
  await tap("Overview");
  await tap("Open my app");
  await page.waitForURL(/preview/);
  const played = await page.frameLocator('iframe[title="Bubble Pop app"]').getByText("Bubble Pop works").isVisible({ timeout: 8000 }).catch(() => false);
  assert.ok(played, "the built app runs in the player");
  assert.ok(!(await onScreen("does not support this platform")), "no 'unsupported' message");
  await page.goBack();
  console.log("ok - a project opens with all its tabs, the AI label, and the built app plays");

  await page.goto(`${APP}/settings`);
  await page.getByRole("tab", { name: "Settings" }).waitFor();
  await page.getByText("Download my data").last().waitFor({ state: "attached" });
  await scrollIntoView("Download my data");
  const [download] = await Promise.all([page.waitForEvent("download"), tap("Download my data")]);
  assert.match(download.suggestedFilename(), /^buildbrief-data-\d{4}-\d{2}-\d{2}\.json$/);
  const data = JSON.parse(fs.readFileSync(await download.path(), "utf8"));
  assert.equal(data.account.email, MIA.email);
  assert.deepEqual(data.projects.map((p) => p.id), [PROJECT]);
  console.log("ok - Download my data saves the person's own data");

  await scrollIntoView("Sign out");
  await tap("Sign out");
  if (await onScreen("Sign out?")) await tap("Sign out");
  await page.getByText("From idea").waitFor();
  console.log("ok - sign out returns to the welcome screen");

  await tap("Get started");
  await field("you@example.com").fill("new-phone-person@example.test");
  await field("••••••••").fill("a-long-password");
  await tap("Create account");
  assert.ok(await onScreen("Please confirm you're 16 or older"), "asks for the agreement first");
  const box = await page.locator('[role="checkbox"] >> visible=true').first().boundingBox();
  await page.mouse.click(box.x + 11, box.y + 11);
  await tap("Create account");
  await page.getByText("Check your inbox to confirm your email").waitFor();
  const state = await (await fetch(`${SUPA}/__test/state`)).json();
  const signup = state.signups.find((s) => s.email === "new-phone-person@example.test");
  assert.equal(signup?.data.age_confirmed, 16);
  assert.ok(signup?.data.terms_version && signup?.data.terms_accepted_at, "the agreement is recorded");
  console.log("ok - sign up needs the age and terms agreement, records it, and asks to confirm the email");

  await tap("Sign in");
  await tap("Forgot password?");
  await field("you@example.com").fill(MIA.email);
  await tap("Send reset link");
  await page.getByText("a reset link is on its way").waitFor();
  console.log("ok - password reset sends a link");

  assert.deepEqual(problems, [], `console errors in the phone app:\n${problems.join("\n")}`);
  console.log("ok - no errors or warnings in the console during the whole walkthrough");

  await browser.close();
  server.close();
  console.log("\nall phone app checks passed");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
