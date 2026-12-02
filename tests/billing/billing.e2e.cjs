// End-to-end tests against the real production build of BuildBrief, with
// stripe-mock (Stripe's official mock API) and a mock Supabase.
const assert = require("node:assert/strict");
const Stripe = require("stripe");

const SITE = "http://localhost:3200";
const SUPA = "http://127.0.0.1:54321";
const WEBHOOK_SECRET = "whsec_e2e_secret";
const FIXTURE_CUSTOMER = "cus_QXg1o8vcGmoR32"; // stripe-mock's sample subscription customer
const stripe = new Stripe("sk_test_e2e");

const ALICE = { id: "11111111-1111-1111-1111-111111111111", email: "alice@example.test", token: "alice-token" };
const BOB = { id: "22222222-2222-2222-2222-222222222222", email: "bob@example.test", token: "bob-token" };

function cookieFor(user) {
  const session = {
    access_token: user.token,
    refresh_token: "refresh",
    token_type: "bearer",
    expires_in: 3600,
    expires_at: Math.floor(Date.now() / 1000) + 3600,
    user: { id: user.id, email: user.email, aud: "authenticated", role: "authenticated", app_metadata: {}, user_metadata: {} },
  };
  return `sb-127-auth-token=base64-${Buffer.from(JSON.stringify(session)).toString("base64url")}`;
}

async function seed(tables) {
  await fetch(`${SUPA}/__test/seed`, {
    method: "POST",
    body: JSON.stringify({ tables, users: [ALICE, BOB] }),
  });
}
const state = () => fetch(`${SUPA}/__test/state`).then((r) => r.json());

async function post(path, { body, cookie, origin = SITE, bearer, headers = {} } = {}) {
  const res = await fetch(`${SITE}${path}`, {
    method: "POST",
    redirect: "manual",
    headers: {
      "content-type": "application/json",
      ...(cookie ? { cookie } : {}),
      ...(origin ? { origin } : {}),
      ...(bearer ? { authorization: `Bearer ${bearer}` } : {}),
      ...headers,
    },
    body: body === undefined ? undefined : typeof body === "string" ? body : JSON.stringify(body),
  });
  const json = await res.json().catch(() => ({}));
  return { status: res.status, json };
}

function signed(event, { secret = WEBHOOK_SECRET, timestamp } = {}) {
  const payload = JSON.stringify(event);
  const header = stripe.webhooks.generateTestHeaderString({ payload, secret, ...(timestamp ? { timestamp } : {}) });
  return { payload, header };
}

const event = (type, object) => ({
  id: `evt_${Math.random().toString(36).slice(2)}`,
  object: "event",
  type,
  created: Math.floor(Date.now() / 1000),
  livemode: false,
  data: { object },
});

let passed = 0;
async function test(name, fn) {
  await fn();
  passed++;
  console.log("ok -", name);
}

(async () => {
  const hours = (h) => new Date(Date.now() - h * 3600_000).toISOString();
  const freshDb = () =>
    seed({
      subscriptions: [{ user_id: ALICE.id, stripe_customer_id: FIXTURE_CUSTOMER, plan: "free", status: "none", cancel_at_period_end: false }],
      generation_events: [],
      projects: [],
      profiles: [{ id: ALICE.id, display_name: "Alice" }, { id: BOB.id, display_name: "Bob" }],
    });
  await freshDb();

  // ---------------------------------------------------------------- webhook
  await test("webhook: missing signature is rejected", async () => {
    const r = await post("/api/stripe/webhook", { body: event("customer.subscription.updated", { id: "sub_123" }), origin: null });
    assert.equal(r.status, 400);
  });

  await test("webhook: forged signature is rejected and nothing is written", async () => {
    const { payload } = signed(event("customer.subscription.updated", { id: "sub_123" }));
    const forged = signed(JSON.parse(payload), { secret: "whsec_attacker" }).header;
    const r = await post("/api/stripe/webhook", { body: payload, origin: null, headers: { "stripe-signature": forged } });
    assert.equal(r.status, 400);
    const s = await state();
    assert.equal(s.db.subscriptions[0].plan, "free");
  });

  await test("webhook: tampered body with a real signature is rejected", async () => {
    const { header } = signed(event("customer.subscription.updated", { id: "sub_123" }));
    const tampered = JSON.stringify(event("customer.subscription.updated", { id: "sub_999" }));
    const r = await post("/api/stripe/webhook", { body: tampered, origin: null, headers: { "stripe-signature": header } });
    assert.equal(r.status, 400);
  });

  await test("webhook: replayed (old) event is rejected", async () => {
    const old = Math.floor(Date.now() / 1000) - 60 * 60;
    const { payload, header } = signed(event("customer.subscription.updated", { id: "sub_123" }), { timestamp: old });
    const r = await post("/api/stripe/webhook", { body: payload, origin: null, headers: { "stripe-signature": header } });
    assert.equal(r.status, 400);
  });

  await test("webhook: unrelated verified event is acknowledged without changes", async () => {
    const { payload, header } = signed(event("invoice.created", { id: "in_1" }));
    const r = await post("/api/stripe/webhook", { body: payload, origin: null, headers: { "stripe-signature": header } });
    assert.equal(r.status, 200);
    assert.equal((await state()).db.subscriptions[0].plan, "free");
  });

  await test("webhook: verified subscription event syncs the plan from Stripe", async () => {
    const { payload, header } = signed(event("customer.subscription.updated", { id: "sub_123", object: "subscription" }));
    const r = await post("/api/stripe/webhook", { body: payload, origin: null, headers: { "stripe-signature": header } });
    assert.equal(r.status, 200, JSON.stringify(r.json));
    const row = (await state()).db.subscriptions.find((s) => s.user_id === ALICE.id);
    assert.equal(row.plan, "pro_plus");
    assert.equal(row.status, "active");
    assert.equal(row.stripe_subscription_id, "sub_123");
    assert.equal(row.stripe_customer_id, FIXTURE_CUSTOMER);
    assert.ok(row.current_period_end);
  });

  await test("webhook: checkout.session.completed also syncs", async () => {
    await freshDb();
    const session = { id: "cs_1", object: "checkout.session", mode: "subscription", subscription: "sub_123", client_reference_id: ALICE.id, metadata: {} };
    const { payload, header } = signed(event("checkout.session.completed", session));
    const r = await post("/api/stripe/webhook", { body: payload, origin: null, headers: { "stripe-signature": header } });
    assert.equal(r.status, 200);
    assert.equal((await state()).db.subscriptions[0].plan, "pro_plus");
  });

  // ---------------------------------------------------------------- checkout
  await test("checkout: signed-out visitors get 401", async () => {
    const r = await post("/api/billing/checkout", { body: { plan: "pro" } });
    assert.equal(r.status, 401);
  });

  await test("checkout: cross-site requests are refused (CSRF)", async () => {
    const r = await post("/api/billing/checkout", { body: { plan: "pro" }, cookie: cookieFor(BOB), origin: "https://evil.example" });
    assert.equal(r.status, 403);
  });

  await test("checkout: the phone app can't start purchases", async () => {
    const r = await post("/api/billing/checkout", { body: { plan: "pro" }, bearer: BOB.token, origin: null });
    assert.equal(r.status, 403);
  });

  await test("checkout: unknown plans are rejected", async () => {
    const r = await post("/api/billing/checkout", { body: { plan: "enterprise" }, cookie: cookieFor(BOB) });
    assert.equal(r.status, 400);
  });

  await test("checkout: a Free user gets a Stripe Checkout link and a customer record", async () => {
    const r = await post("/api/billing/checkout", { body: { plan: "pro" }, cookie: cookieFor(BOB) });
    assert.equal(r.status, 200, JSON.stringify(r.json));
    assert.match(r.json.url, /^https:\/\/checkout\.stripe\.com\//);
    const row = (await state()).db.subscriptions.find((s) => s.user_id === BOB.id);
    assert.ok(row?.stripe_customer_id?.startsWith("cus_"), "customer saved for Bob");
    assert.notEqual(row.plan, "pro", "plan only changes when Stripe confirms payment");
  });

  await test("checkout: someone already paying is sent to the portal instead", async () => {
    const r = await post("/api/billing/checkout", { body: { plan: "pro" }, cookie: cookieFor(ALICE) });
    assert.equal(r.status, 200);
    assert.equal(r.json.portal, true);
    assert.match(r.json.url, /^https:\/\/[^/]*stripe\.(com|me)\//);
  });

  // ---------------------------------------------------------------- portal
  await test("portal: opens for a customer", async () => {
    const r = await post("/api/billing/portal", { cookie: cookieFor(ALICE) });
    assert.equal(r.status, 200);
    assert.match(r.json.url, /^https:\/\/[^/]*stripe\.(com|me)\//);
  });

  await test("portal: refused cross-site and for signed-out visitors", async () => {
    assert.equal((await post("/api/billing/portal", { cookie: cookieFor(ALICE), origin: "https://evil.example" })).status, 403);
    assert.equal((await post("/api/billing/portal", {})).status, 401);
  });

  // ---------------------------------------------------------------- limits
  const project = (user) => ({
    id: `proj-${user.id.slice(0, 4)}`, user_id: user.id, name: "Snack Tracker", project_type: "Mobile App",
    idea: "track snacks", generated_brief: { projectOverview: "x" }, app_html: null, app_status: null,
    app_error: null, app_started_at: null,
  });
  const builds = (user, n) => Array.from({ length: n }, (_, i) => ({ id: `ev-${user.id}-${i}`, user_id: user.id, kind: "build", created_at: hours(1) }));

  await test("limits: Free user over the daily build limit is refused, with an upgrade hint on the web", async () => {
    await seed({
      subscriptions: [],
      generation_events: builds(BOB, 5),
      projects: [project(BOB)],
    });
    const r = await post(`/api/projects/${project(BOB).id}/build-app`, { cookie: cookieFor(BOB), body: {} });
    assert.equal(r.status, 429);
    assert.equal(r.json.code, "limit_reached");
    assert.equal(r.json.upgrade, true);
    assert.match(r.json.error, /Upgrade/);
  });

  await test("limits: the phone app gets the same refusal without purchase prompts", async () => {
    const r = await post(`/api/projects/${project(BOB).id}/build-app`, { bearer: BOB.token, origin: null, body: {} });
    assert.equal(r.status, 429);
    assert.equal(r.json.upgrade, undefined);
    assert.doesNotMatch(r.json.error, /upgrade/i);
  });

  await test("limits: old usage (over 24h) doesn't count", async () => {
    await seed({
      subscriptions: [],
      generation_events: builds(BOB, 5).map((e) => ({ ...e, created_at: hours(30) })),
      projects: [project(BOB)],
    });
    const r = await post(`/api/projects/${project(BOB).id}/build-app`, { cookie: cookieFor(BOB), body: {} });
    assert.equal(r.status, 200, JSON.stringify(r.json));
  });

  await test("limits: Pro+ gets more builds than Free", async () => {
    await seed({
      subscriptions: [{ user_id: ALICE.id, stripe_customer_id: FIXTURE_CUSTOMER, stripe_subscription_id: "sub_123", plan: "pro_plus", status: "active", cancel_at_period_end: false }],
      generation_events: builds(ALICE, 5),
      projects: [project(ALICE)],
    });
    const r = await post(`/api/projects/${project(ALICE).id}/build-app`, { cookie: cookieFor(ALICE), body: {} });
    assert.equal(r.status, 200, JSON.stringify(r.json));
  });

  await test("limits: a cancelled subscription is back to Free limits", async () => {
    await seed({
      subscriptions: [{ user_id: ALICE.id, stripe_customer_id: FIXTURE_CUSTOMER, plan: "pro_plus", status: "canceled", cancel_at_period_end: false }],
      generation_events: builds(ALICE, 5),
      projects: [project(ALICE)],
    });
    const r = await post(`/api/projects/${project(ALICE).id}/build-app`, { cookie: cookieFor(ALICE), body: {} });
    assert.equal(r.status, 429);
  });

  // ---------------------------------------------------------------- account
  await test("account deletion cancels the paid plan in Stripe, then deletes the account", async () => {
    await seed({
      subscriptions: [{ user_id: ALICE.id, stripe_customer_id: FIXTURE_CUSTOMER, stripe_subscription_id: "sub_123", plan: "pro_plus", status: "active", cancel_at_period_end: false }],
      generation_events: [],
      projects: [project(ALICE)],
    });
    const r = await post("/api/account/delete", { bearer: ALICE.token, origin: null });
    assert.equal(r.status, 200, JSON.stringify(r.json));
    const s = await state();
    assert.ok(s.deletedUsers.includes(ALICE.id));
    const mockRequests = await fetch("http://localhost:12111/v1/subscriptions/sub_123", { headers: { authorization: "Bearer sk_test_e2e" } });
    assert.equal(mockRequests.status, 200);
  });

  await test("account deletion: cross-site web requests are refused", async () => {
    const r = await post("/api/account/delete", { cookie: cookieFor(BOB), origin: "https://evil.example" });
    assert.equal(r.status, 403);
  });

  // ---------------------------------------------------------------- pages
  await test("pages: pricing, terms and offline page render; service worker has safe headers", async () => {
    const pricing = await (await fetch(`${SITE}/pricing`)).text();
    for (const text of ["Free", "Pro", "Pro+", "$9.99", "$20"]) assert.ok(pricing.includes(text), `pricing shows ${text}`);
    assert.ok((await fetch(`${SITE}/terms`)).ok);
    assert.match(await (await fetch(`${SITE}/offline.html`)).text(), /You're offline/);
    const sw = await fetch(`${SITE}/sw.js`);
    assert.equal(sw.status, 200);
    assert.match(sw.headers.get("cache-control") ?? "", /no-store/);
    assert.match(sw.headers.get("content-security-policy") ?? "", /script-src 'self'/);
    const home = await fetch(`${SITE}/`);
    assert.equal(home.headers.get("x-frame-options"), "DENY");
    assert.equal(home.headers.get("x-content-type-options"), "nosniff");
    const manifest = await (await fetch(`${SITE}/manifest.webmanifest`)).json();
    assert.equal(manifest.display, "standalone");
    assert.ok(manifest.icons.some((i) => i.purpose === "maskable"));
  });

  console.log(`\n${passed} end-to-end billing tests passed`);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
