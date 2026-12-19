// Keeps the website honest: prices match the app, every example has its
// sample app and picture, and release notes are in order.
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { PLANS as APP_PLANS } from "../../../../lib/plans.ts";
import { CHANGELOG } from "../../config/changelog.ts";
import { EXAMPLES, SHOWCASE, SHOWCASE_CATEGORIES } from "../../config/examples.ts";
import { PLANS } from "../../config/pricing.ts";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");

test("website prices and allowances match the BuildBrief app's plans", () => {
  assert.deepEqual(
    PLANS.map((p) => p.id),
    ["free", "pro", "pro_plus"],
  );
  for (const plan of PLANS) {
    const app = APP_PLANS[plan.id];
    assert.equal(plan.name, app.name, `${plan.id} name`);
    assert.equal(plan.priceMonthly, app.priceMonthly, `${plan.id} price`);
    assert.equal(plan.blueprintsPerDay, app.blueprintsPerDay, `${plan.id} blueprints`);
    assert.equal(plan.buildsPerDay, app.buildsPerDay, `${plan.id} builds`);
    assert.equal(plan.tagline, app.tagline, `${plan.id} tagline`);
  }
});

test("every example has a playable sample and a picture", () => {
  const ids = new Set<string>();
  for (const item of SHOWCASE) {
    assert.ok(!ids.has(item.id), `duplicate id ${item.id}`);
    ids.add(item.id);
    assert.ok(SHOWCASE_CATEGORIES.includes(item.category), `${item.id} category`);
    const sample = join(root, "public", item.sample);
    const image = join(root, "public", item.image);
    assert.ok(existsSync(sample), `${item.sample} exists`);
    assert.ok(existsSync(image), `${item.image} exists`);
    const html = readFileSync(sample, "utf8");
    assert.doesNotMatch(html, /<(script|link|img|iframe)[^>]+(src|href)=["']https?:/i, `${item.sample} loads nothing from the internet`);
    assert.doesNotMatch(html, /\b(var|let|const)\s+(history|location|name|status|top|parent|self|length)\s*=/, `${item.sample} doesn't shadow browser globals`);
  }
  for (const category of SHOWCASE_CATEGORIES) assert.ok(SHOWCASE.some((i) => i.category === category), `${category} has at least one project`);
});

test("playground examples have complete blueprints", () => {
  assert.ok(EXAMPLES.length >= 6);
  for (const e of EXAMPLES) {
    const bp = e.blueprint;
    assert.ok(e.prompt.length > 40, `${e.id} prompt`);
    assert.ok(bp.overview && bp.goal && bp.audience, `${e.id} overview`);
    assert.ok(bp.features.length >= 3 && bp.features.some((f) => f.priority === "High"), `${e.id} features`);
    assert.ok(bp.screens.length >= 1 && bp.screens.every((s) => s.components.length > 0), `${e.id} screens`);
    assert.equal(bp.buildPlan.length, 4, `${e.id} build plan`);
  }
});

test("release notes are newest first with real dates", () => {
  const dates = CHANGELOG.map((e) => e.date);
  assert.deepEqual([...dates].sort().reverse(), dates);
  for (const d of dates) assert.ok(!Number.isNaN(Date.parse(d)), d);
});

// ── Phase 3: landing pages and analytics ───────────────────────────────────
import { LANDING_PAGES } from "../../config/landing.ts";
import { SHOWCASE as ALL_EXAMPLES } from "../../config/examples.ts";
import { campaignFrom, cleanValue, eventProperties } from "../../lib/analytics.ts";

test("every landing page is complete and uses real examples", () => {
  const slugs = new Set<string>();
  for (const page of LANDING_PAGES) {
    assert.ok(!slugs.has(page.slug), `${page.slug} is unique`);
    slugs.add(page.slug);
    assert.ok(page.metaDescription.length >= 50 && page.metaDescription.length <= 170, `${page.slug} description length`);
    assert.ok(page.useCases.length >= 3 && page.benefits.length >= 3 && page.faq.length >= 3, `${page.slug} has real content`);
    for (const id of [page.featuredExample, ...page.moreExamples]) assert.ok(ALL_EXAMPLES.some((e) => e.id === id), `${page.slug} example ${id} exists`);
  }
  const headlines = new Set(LANDING_PAGES.map((p) => p.headline));
  assert.equal(headlines.size, LANDING_PAGES.length, "no two landing pages share a headline");
});

test("landing pages make no claims BuildBrief can't back up", () => {
  const text = JSON.stringify(LANDING_PAGES).toLowerCase();
  for (const banned of [/\btestimonial/, /\btrusted by\b/, /\brated\b/, /\bstars\b/, /\bcustomers love\b/, /\bmillions?\b/, /#1\b/, /\bguarantee/]) {
    assert.ok(!banned.test(text), `no ${banned}`);
  }
});

test("analytics only sends short, cleaned identifiers from an allow-list", () => {
  assert.equal(cleanValue("Comet Dash!"), "comet-dash");
  assert.equal(cleanValue("x".repeat(100))?.length, 64);
  assert.equal(cleanValue(42), null);
  assert.deepEqual(eventProperties("example_selected", { example: "fittrack", prompt: "my secret idea", email: "a@b.c" }), { example: "fittrack" });
  assert.deepEqual(eventProperties("download_clicked", { platform: "windows", source: "hero", path: "/x" }), { platform: "windows", source: "hero" });
  assert.deepEqual(campaignFrom("?utm_source=Google&utm_campaign=Spring Launch&email=a@b.c&gclid=123"), { utm_source: "google", utm_campaign: "spring-launch" });
});
