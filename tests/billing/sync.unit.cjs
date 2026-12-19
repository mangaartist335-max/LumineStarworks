// Unit tests for syncSubscription's edge cases, with fake Stripe and Supabase.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const ts = require("typescript");

const out = path.resolve(__dirname, "../../node_modules/.cache/buildbrief-billing-unit");
fs.mkdirSync(out, { recursive: true });
for (const name of ["billing", "stripe", "plans", "site"]) {
  let js = ts.transpileModule(fs.readFileSync(path.resolve(__dirname, "../../lib", `${name}.ts`), "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true },
  }).outputText;
  js = js.replace(/require\("server-only"\);?/g, "").replace(/require\("@\/lib\/([^"]+)"\)/g, 'require("./$1.js")');
  fs.writeFileSync(path.join(out, `${name}.js`), js);
}
const { syncSubscription, handleStripeEvent } = require(path.join(out, "billing.js"));
const { effectivePlan } = require(path.join(out, "plans.js"));

const U = "11111111-1111-1111-1111-111111111111";
function fakeStripe(subs) {
  return {
    subscriptions: { retrieve: async (id) => subs[id] },
    customers: { retrieve: async () => ({ id: "cus_1", metadata: {} }) },
  };
}
function fakeAdmin(rows, { fkFail = false } = {}) {
  const calls = [];
  const from = () => {
    const q = {
      filters: {},
      select() { return q; },
      eq(k, v) { q.filters[k] = v; return q; },
      async maybeSingle() {
        const row = rows.find((r) => Object.entries(q.filters).every(([k, v]) => r[k] === v));
        return { data: row ?? null, error: null };
      },
      async upsert(row) {
        calls.push(row);
        if (fkFail) return { error: { code: "23503" } };
        const existing = rows.find((r) => r.user_id === row.user_id);
        if (existing) Object.assign(existing, row);
        else rows.push({ ...row });
        return { error: null };
      },
    };
    return q;
  };
  return { from, calls, rows };
}
const sub = (id, status, plan, extra = {}) => ({
  id, status, customer: "cus_1", metadata: { user_id: U }, cancel_at_period_end: false, cancel_at: null,
  items: { data: [{ current_period_end: 1893456000, price: { id: `price_${plan}`, lookup_key: null, metadata: { plan } } }] },
  ...extra,
});

(async () => {
  // A cancelled duplicate must not downgrade the paid one.
  {
    const admin = fakeAdmin([{ user_id: U, stripe_customer_id: "cus_1", stripe_subscription_id: "sub_paid", status: "active", plan: "pro" }]);
    const r = await syncSubscription(fakeStripe({ sub_dup: sub("sub_dup", "canceled", "pro") }), admin, "sub_dup");
    assert.equal(r.skipped, "older_subscription");
    assert.equal(admin.rows[0].plan, "pro");
    assert.equal(admin.rows[0].stripe_subscription_id, "sub_paid");
    console.log("ok - a cancelled duplicate subscription doesn't downgrade the paid one");
  }
  // A new active subscription replaces the record.
  {
    const admin = fakeAdmin([{ user_id: U, stripe_customer_id: "cus_1", stripe_subscription_id: "sub_old", status: "canceled", plan: "free" }]);
    await syncSubscription(fakeStripe({ sub_new: sub("sub_new", "active", "pro_plus") }), admin, "sub_new");
    assert.equal(admin.rows[0].plan, "pro_plus");
    assert.equal(effectivePlan(admin.rows[0]), "pro_plus");
    assert.equal(admin.rows[0].current_period_end, new Date(1893456000 * 1000).toISOString());
    console.log("ok - a new subscription is recorded with its plan and renewal date");
  }
  // Cancel at period end keeps access until then.
  {
    const admin = fakeAdmin([]);
    await syncSubscription(fakeStripe({ s: sub("s", "active", "pro", { cancel_at_period_end: true }) }), admin, "s");
    assert.equal(admin.rows[0].cancel_at_period_end, true);
    assert.equal(effectivePlan(admin.rows[0]), "pro");
    console.log("ok - cancelling at period end keeps the plan until then");
  }
  // Payment problems: past_due keeps access (Stripe retrying), unpaid doesn't.
  {
    assert.equal(effectivePlan({ plan: "pro", status: "past_due" }), "pro");
    assert.equal(effectivePlan({ plan: "pro", status: "unpaid" }), "free");
    assert.equal(effectivePlan({ plan: "pro", status: "incomplete" }), "free");
    assert.equal(effectivePlan({ plan: "pro_plus", status: "canceled" }), "free");
    assert.equal(effectivePlan({ plan: "hacker", status: "active" }), "free");
    assert.equal(effectivePlan(null), "free");
    console.log("ok - only active, trialing and past-due subscriptions unlock paid plans");
  }
  // A price that isn't one of ours never grants a paid plan.
  {
    const admin = fakeAdmin([]);
    const foreign = sub("s", "active", "x");
    foreign.items.data[0].price = { id: "price_other", lookup_key: "something_else", metadata: {} };
    await syncSubscription(fakeStripe({ s: foreign }), admin, "s");
    assert.equal(admin.rows[0].plan, "free");
    console.log("ok - unknown prices don't unlock anything");
  }
  // The account was deleted: acknowledge instead of retrying forever.
  {
    const admin = fakeAdmin([], { fkFail: true });
    const r = await syncSubscription(fakeStripe({ s: sub("s", "canceled", "pro") }), admin, "s");
    assert.equal(r.skipped, "user_deleted");
    console.log("ok - events for a deleted account are acknowledged");
  }
  // Metadata that isn't a valid user id is ignored (falls back to the customer).
  {
    const admin = fakeAdmin([{ user_id: U, stripe_customer_id: "cus_1", status: "none", plan: "free" }]);
    const odd = sub("s", "active", "pro", { metadata: { user_id: "'; drop table users; --" } });
    const r = await syncSubscription(fakeStripe({ s: odd }), admin, "s");
    assert.equal(r.userId, U);
    console.log("ok - bogus user ids in metadata are ignored");
  }
  // One-off payments and other event types are ignored.
  {
    const admin = fakeAdmin([]);
    const r = await handleStripeEvent(fakeStripe({}), admin, {
      type: "checkout.session.completed",
      data: { object: { mode: "payment", subscription: null } },
    });
    assert.equal(r, null);
    assert.equal(admin.calls.length, 0);
    console.log("ok - non-subscription checkouts are ignored");
  }
  console.log("\nall sync unit tests passed");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
