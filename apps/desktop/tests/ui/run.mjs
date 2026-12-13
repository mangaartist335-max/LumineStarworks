// Browser tests for BuildBrief's bundled pages (startup/offline and settings).
// Serves dist/ with the same Content Security Policy as the app, stands in
// for the Rust side of the app (its commands and events), and checks what
// people see and what each control asks the app to do. Also runs axe
// (WCAG 2.2 AA) on every state.
//
//   npm run build && npm run test:ui
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { readFileSync, existsSync } from "node:fs";
import { createRequire } from "node:module";
import { extname, join, dirname, normalize } from "node:path";
import { fileURLToPath } from "node:url";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");
const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const dist = join(root, "dist");
const AXE = readFileSync(require.resolve("axe-core/axe.min.js"), "utf8");
const conf = JSON.parse(readFileSync(join(root, "src-tauri", "tauri.conf.json"), "utf8"));
const CSP = Object.entries(conf.app.security.csp).map(([k, v]) => `${k} ${v}`).join("; ");
const TYPES = { ".html": "text/html", ".js": "text/javascript", ".css": "text/css", ".woff2": "font/woff2", ".svg": "image/svg+xml" };

assert.ok(existsSync(join(dist, "index.html")), "run npm run build first");
const server = createServer((req, res) => {
  const path = normalize(decodeURIComponent(new URL(req.url, "http://x").pathname)).replace(/^\/+/, "") || "index.html";
  const file = join(dist, path);
  if (!file.startsWith(dist) || !existsSync(file)) return res.writeHead(404).end();
  res.writeHead(200, { "Content-Type": TYPES[extname(file)] ?? "application/octet-stream", "Content-Security-Policy": CSP });
  res.end(readFileSync(file));
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const BASE = `http://127.0.0.1:${server.address().port}`;

// A stand-in for the Rust side: answers commands from `window.__mock`, records
// every call in `window.__calls`, and lets tests emit events.
function mockShell(responses) {
  window.__calls = [];
  window.__listeners = {};
  let nextId = 1;
  const callbacks = {};
  window.__TAURI_EVENT_PLUGIN_INTERNALS__ = { unregisterListener() {} };
  window.__TAURI_INTERNALS__ = {
    metadata: { currentWindow: { label: "settings" }, currentWebview: { label: "settings", windowLabel: "settings" } },
    transformCallback(cb) {
      const id = nextId++;
      callbacks[id] = cb;
      return id;
    },
    async invoke(cmd, args) {
      window.__calls.push({ cmd, args: JSON.parse(JSON.stringify(args ?? {})) });
      if (cmd === "plugin:event|listen") {
        (window.__listeners[args.event] ??= []).push(callbacks[args.handler]);
        return nextId++;
      }
      if (cmd === "plugin:event|unlisten") return null;
      const answer = window.__mock[cmd];
      if (answer === undefined) throw `unexpected command ${cmd}`;
      // Answers arrive as JSON, so behaviours are described with markers.
      if (answer && answer.__reject) throw answer.__reject;
      if (answer && answer.__pending) return new Promise(() => {});
      if (answer && answer.__echoArg) return args[answer.__echoArg];
      if (answer && answer.__echoPrefs) return { ...window.__mock.get_settings.prefs, [args.change.key]: args.change.value };
      return answer;
    },
  };
  window.__emit = (event, payload) => (window.__listeners[event] ?? []).forEach((cb) => cb({ event, id: 0, payload }));
  window.__mock = responses;
}

const INFO = { version: "1.0.0", channel: "stable", appHost: "buildbrief-beta.vercel.app", reduceMotion: false };
const VIEW = {
  prefs: { exportDir: null, revealAfterExport: false, reopenLastPage: true, checkUpdatesAutomatically: true, reduceMotion: false, zoom: 1, lastPath: null },
  exportDir: "C:\\Users\\Sam\\Downloads\\BuildBrief",
  defaultExportDir: "C:\\Users\\Sam\\Downloads\\BuildBrief",
  usingDefaultExportDir: true,
  launchAtLogin: false,
  updatesConfigured: true,
  initialTab: null,
};
const ABOUT = { version: "1.0.0", channel: "stable", tauriVersion: "2.13.0", webviewVersion: "143.0.3650.80", identifier: "com.luminestarworks.buildbrief", hasWebsite: true, hasReleaseNotes: true };

const browser = await chromium.launch();
let failures = 0;
async function check(name, fn) {
  try {
    await fn();
    console.log(`ok - ${name}`);
  } catch (error) {
    failures += 1;
    console.log(`not ok - ${name}\n  ${String(error.stack ?? error).split("\n").slice(0, 12).join("\n  ")}`);
  }
}

async function open(path, responses, options = {}) {
  const ctx = await browser.newContext({ viewport: options.viewport ?? { width: 1100, height: 760 }, reducedMotion: options.reducedMotion ?? "no-preference" });
  await ctx.addInitScript(mockShell, responses);
  const page = await ctx.newPage();
  const problems = [];
  page.on("console", (m) => m.type() === "error" && problems.push(m.text()));
  page.on("pageerror", (e) => problems.push(e.message));
  await page.addInitScript(() => document.addEventListener("securitypolicyviolation", (e) => console.error(`CSP: ${e.violatedDirective} ${e.blockedURI}`)));
  await page.goto(`${BASE}/${path}`);
  return { ctx, page, problems, calls: () => page.evaluate(() => window.__calls.filter((c) => !c.cmd.startsWith("plugin:event"))) };
}

async function axe(page, label) {
  await page.evaluate(AXE);
  const result = await page.evaluate(() => axe.run(document, { runOnly: { type: "tag", values: ["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"] } }));
  const violations = result.violations.map((v) => `${v.id}: ${v.nodes.slice(0, 2).map((n) => n.target.join(" ")).join(" | ")}`);
  assert.deepEqual(violations, [], `accessibility problems on ${label}`);
}

await check("startup: loads preferences, checks the connection, then opens the workspace", async () => {
  const { ctx, page, problems, calls } = await open("index.html", { startup_info: INFO, check_connection: { state: "online", millis: 90 }, open_workspace: null });
  await page.waitForFunction(() => window.__calls.some((c) => c.cmd === "open_workspace"));
  assert.deepEqual((await calls()).map((c) => c.cmd), ["startup_info", "check_connection", "open_workspace"]);
  assert.equal(await page.locator("#version").textContent(), "Version 1.0.0");
  await page.locator('li[data-step="open"][data-state="done"]').waitFor();
  await page.getByText("Developed by Lumine StarWorks").waitFor();
  await axe(page, "startup");
  assert.deepEqual(problems, []);
  await ctx.close();
});

await check("offline: explains, offers retry, exports and settings, and retries on its own", async () => {
  const { ctx, page, problems, calls } = await open("index.html", { startup_info: INFO, check_connection: { state: "offline", reason: "Couldn't connect." }, open_settings: null, open_exports_folder: null });
  await page.getByRole("heading", { name: "You're offline" }).waitFor();
  await page.getByText("Couldn't connect.").waitFor();
  await page.getByText(/Trying again in 10 seconds/).waitFor();
  assert.ok(await page.locator("#progress").isHidden());
  await page.getByRole("button", { name: "Settings" }).click();
  await page.getByRole("button", { name: "Open exports folder" }).click();
  await page.evaluate(() => (window.__mock.check_connection = { state: "online", millis: 50 }, window.__mock.open_workspace = null));
  await page.getByRole("button", { name: "Try again" }).click();
  await page.waitForFunction(() => window.__calls.some((c) => c.cmd === "open_workspace"));
  const cmds = (await calls()).map((c) => c.cmd);
  assert.ok(cmds.includes("open_exports_folder"));
  assert.deepEqual((await calls()).find((c) => c.cmd === "open_settings").args, { tab: "general" });
  assert.deepEqual(problems, []);
  await ctx.close();
});

await check("offline screen passes accessibility checks; server trouble gets its own message", async () => {
  const { ctx, page } = await open("index.html", { startup_info: INFO, check_connection: { state: "serverTrouble", status: 503 } });
  await page.getByRole("heading", { name: "BuildBrief is having a moment" }).waitFor();
  await page.getByText(/error 503/).waitFor();
  await axe(page, "offline");
  await ctx.close();
});

await check("reduce motion: the saved preference stills the startup screen", async () => {
  const { ctx, page } = await open("index.html", { startup_info: { ...INFO, reduceMotion: true }, check_connection: { __pending: true } });
  await page.waitForFunction(() => document.documentElement.dataset.motion === "reduce");
  const animation = await page.locator(".glow").evaluate((el) => getComputedStyle(el).animationName);
  assert.equal(animation, "none");
  await ctx.close();
});

const SETTINGS = {
  get_settings: VIEW,
  startup_info: INFO,
  about_info: ABOUT,
  update_setting: { __echoPrefs: true },
  set_launch_at_login: { __echoArg: "enabled" },
  list_exports: [
    { id: 2, fileName: "plant-pal.html", path: "C:\\Users\\Sam\\Downloads\\BuildBrief\\plant-pal.html", sizeBytes: 48211, finishedAt: Math.floor(Date.now() / 1000) - 120, stillThere: true },
    { id: 1, fileName: "plant-pal-buildbrief.md", path: "C:\\Users\\Sam\\Downloads\\BuildBrief\\plant-pal-buildbrief.md", sizeBytes: 9120, finishedAt: Math.floor(Date.now() / 1000) - 90000, stillThere: false },
  ],
  reveal_export: null,
  clear_exports: null,
  choose_export_folder: "D:\\Projects\\BuildBrief exports",
  reset_export_folder: "C:\\Users\\Sam\\Downloads\\BuildBrief",
  open_exports_folder: null,
  open_app_page: null,
  open_link: null,
  open_licenses: null,
  check_for_update: { state: "available", currentVersion: "1.0.0", version: "1.1.0", notes: "Faster builds.\nA new Templates page.", date: "2027-02-01T00:00:00Z" },
  install_update: { __pending: true },
};

await check("settings: each switch sends exactly one typed change to the app", async () => {
  const { ctx, page, problems, calls } = await open("settings.html", SETTINGS);
  await page.getByRole("heading", { name: "General" }).waitFor();
  await page.getByRole("switch", { name: "Open BuildBrief when you sign in to Windows" }).click();
  await page.getByRole("switch", { name: "Reduce motion" }).click();
  await page.getByLabel("Your dashboard").check();
  await page.waitForFunction(() => window.__calls.filter((c) => c.cmd === "update_setting").length === 2);
  const changes = (await calls()).filter((c) => ["update_setting", "set_launch_at_login"].includes(c.cmd)).map((c) => c.args);
  assert.deepEqual(changes, [{ enabled: true }, { change: { key: "reduceMotion", value: true } }, { change: { key: "reopenLastPage", value: false } }]);
  assert.equal(await page.getByRole("switch", { name: "Reduce motion" }).getAttribute("aria-checked"), "true");
  await axe(page, "settings: general");
  assert.deepEqual(problems, []);
  await ctx.close();
});

await check("settings tabs work with the keyboard", async () => {
  const { ctx, page } = await open("settings.html", SETTINGS);
  await page.getByRole("tab", { name: "General" }).focus();
  await page.keyboard.press("ArrowDown");
  await page.getByRole("heading", { name: "Workspace" }).waitFor();
  await page.keyboard.press("End");
  await page.getByRole("tab", { name: "About", selected: true }).waitFor();
  await page.keyboard.press("Home");
  await page.getByRole("tab", { name: "General", selected: true }).waitFor();
  await page.evaluate(() => window.__emit("show-tab", "updates"));
  await page.getByRole("heading", { name: "Updates" }).waitFor();
  await ctx.close();
});

await check("workspace: export folder and recent exports never send paths from the page", async () => {
  const { ctx, page, calls } = await open("settings.html", { ...SETTINGS, get_settings: { ...VIEW, initialTab: "workspace" } });
  await page.getByRole("heading", { name: "Workspace" }).waitFor();
  await page.getByText("plant-pal.html").waitFor();
  await page.getByText(/moved or deleted/).waitFor();
  assert.ok(await page.getByRole("button", { name: "Show plant-pal-buildbrief.md in File Explorer" }).isDisabled());
  await page.getByRole("button", { name: "Show plant-pal.html in File Explorer" }).click();
  await page.getByRole("button", { name: "Change folder…" }).click();
  await page.getByText("D:\\Projects\\BuildBrief exports").waitFor();
  await page.getByRole("button", { name: "Use default folder" }).click();
  await page.getByText("Back to the default folder.").waitFor();
  const sent = await calls();
  assert.deepEqual(sent.find((c) => c.cmd === "reveal_export").args, { id: 2 }, "reveal by id, not by path");
  assert.deepEqual(sent.find((c) => c.cmd === "choose_export_folder").args, {}, "the native dialog picks the folder");
  await axe(page, "settings: workspace");
  await ctx.close();
});

await check("account: every button opens BuildBrief's own pages", async () => {
  const { ctx, page, calls } = await open("settings.html", { ...SETTINGS, get_settings: { ...VIEW, initialTab: "account" } });
  for (const name of ["Account and plan", "Manage billing", "Compare plans"]) await page.getByRole("button", { name: new RegExp(name) }).click();
  assert.deepEqual((await calls()).filter((c) => c.cmd === "open_app_page").map((c) => c.args.page), ["account", "billing", "pricing"]);
  await axe(page, "settings: account");
  await ctx.close();
});

await check("updates: shows a found update and real download progress", async () => {
  const { ctx, page } = await open("settings.html", { ...SETTINGS, get_settings: { ...VIEW, initialTab: "updates" } });
  await page.getByRole("button", { name: "Check for updates" }).click();
  await page.getByRole("heading", { name: "BuildBrief 1.1.0 is available" }).waitFor();
  await page.getByText("A new Templates page.").waitFor();
  await page.getByRole("button", { name: "Download and install" }).click();
  await page.waitForFunction(() => window.__listeners["update-progress"]?.length > 0);
  await page.evaluate(() => window.__emit("update-progress", { phase: "downloading", downloaded: 512, total: 2048 }));
  await page.getByText("Downloading… 25%").waitFor();
  assert.equal(await page.getByRole("progressbar", { name: "Update download" }).getAttribute("aria-valuenow"), "25");
  await page.evaluate(() => window.__emit("update-progress", { phase: "installing" }));
  await page.getByText(/Verified\. Installing/).waitFor();
  await axe(page, "settings: updates");
  await ctx.close();
});

await check("updates: builds without an update address say so honestly", async () => {
  const { ctx, page } = await open("settings.html", { ...SETTINGS, get_settings: { ...VIEW, updatesConfigured: false, initialTab: "updates" } });
  await page.getByText("Automatic updates aren't set up in this copy of BuildBrief.").waitFor();
  assert.equal(await page.getByRole("button", { name: "Check for updates" }).count(), 0);
  await ctx.close();
});

await check("about: version, attribution, links and licences", async () => {
  const { ctx, page, calls } = await open("settings.html", { ...SETTINGS, get_settings: { ...VIEW, initialTab: "about" } });
  await page.getByText("Version 1.0.0 · Stable channel").waitFor();
  await page.getByText("Lumine StarWorks", { exact: true }).waitFor();
  await page.getByText("143.0.3650.80").waitFor({ state: "attached" });
  for (const name of ["Official website", "Getting started", "Release notes", "Privacy policy", "Terms of service"]) await page.getByRole("button", { name }).click();
  await page.getByRole("button", { name: "Third-party licences" }).click();
  const sent = await calls();
  assert.deepEqual(sent.filter((c) => c.cmd === "open_link").map((c) => c.args.link), ["website", "docs", "releaseNotes", "privacy", "terms"]);
  assert.ok(sent.some((c) => c.cmd === "open_licenses"));
  await axe(page, "settings: about");
  await ctx.close();
});

await check("errors from the app are shown, not swallowed", async () => {
  const { ctx, page } = await open("settings.html", { ...SETTINGS, set_launch_at_login: { __reject: "Windows didn't accept the change (access denied)." } });
  await page.getByRole("switch", { name: "Open BuildBrief when you sign in to Windows" }).click();
  await page.getByText("Windows didn't accept the change (access denied).").waitFor();
  assert.equal(await page.getByRole("switch", { name: "Open BuildBrief when you sign in to Windows" }).getAttribute("aria-checked"), "false");
  await ctx.close();
});

await browser.close();
server.close();
console.log(failures ? `\n${failures} check(s) failed` : "\nall desktop page checks passed");
process.exit(failures ? 1 : 0);
