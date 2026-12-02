#!/usr/bin/env node
// One-time Stripe setup for BuildBrief (safe to run again).
//
//   STRIPE_SECRET_KEY=sk_test_... node scripts/stripe-setup.mjs [--webhook-url https://your-site/api/stripe/webhook]
//
// Creates (or reuses):
//   - Products "BuildBrief Pro" and "BuildBrief Pro+"
//   - Monthly USD prices $9.99 and $20.00, with lookup keys the app uses
//   - The customer portal settings (switch plan, update card, invoices, cancel)
//   - Optionally a webhook endpoint for --webhook-url (prints its signing secret)
//
// Test mode only unless you pass --live.

import Stripe from "stripe";

const args = process.argv.slice(2);
const flag = (name) => {
  const i = args.indexOf(name);
  return i === -1 ? undefined : args[i + 1];
};
const key = process.env.STRIPE_SECRET_KEY?.trim();
if (!key) {
  console.error("Set STRIPE_SECRET_KEY first (Stripe Dashboard → Developers → API keys, test mode).");
  process.exit(1);
}
if (!key.startsWith("sk_test_") && !args.includes("--live")) {
  console.error("That isn't a test-mode key. Re-run with --live if you really mean to set up live mode.");
  process.exit(1);
}

const mock = process.env.STRIPE_MOCK_URL ? new URL(process.env.STRIPE_MOCK_URL) : null;
const stripe = new Stripe(key, {
  appInfo: { name: "BuildBrief setup" },
  ...(mock && key.startsWith("sk_test_")
    ? { host: mock.hostname, port: mock.port, protocol: mock.protocol.replace(":", "") }
    : {}),
});
const site = (process.env.NEXT_PUBLIC_SITE_URL || "https://buildbrief-beta.vercel.app").replace(/\/+$/, "");

const PLANS = [
  { plan: "pro", productId: "buildbrief_pro", name: "BuildBrief Pro", amount: 999, lookupKey: "buildbrief_pro_monthly",
    description: "25 blueprints and 20 app builds a day." },
  { plan: "pro_plus", productId: "buildbrief_pro_plus", name: "BuildBrief Pro+", amount: 2000, lookupKey: "buildbrief_pro_plus_monthly",
    description: "75 blueprints and 60 app builds a day, built with the premium model." },
];

async function ensureProduct(p) {
  try {
    const existing = await stripe.products.retrieve(p.productId);
    if (!existing.active) await stripe.products.update(p.productId, { active: true });
    return existing.id;
  } catch (error) {
    if (error?.code !== "resource_missing" && error?.statusCode !== 404) throw error;
    const created = await stripe.products.create({
      id: p.productId,
      name: p.name,
      description: p.description,
      metadata: { plan: p.plan },
    });
    return created.id;
  }
}

async function ensurePrice(p, productId) {
  const { data } = await stripe.prices.list({ lookup_keys: [p.lookupKey], limit: 1 });
  const found = data[0];
  if (found && found.unit_amount === p.amount && found.currency === "usd" && found.recurring?.interval === "month") {
    return found.id;
  }
  // New price (or the amount changed): create it and move the lookup key over.
  const price = await stripe.prices.create({
    product: productId,
    currency: "usd",
    unit_amount: p.amount,
    recurring: { interval: "month" },
    lookup_key: p.lookupKey,
    transfer_lookup_key: true,
    nickname: `${p.name} monthly`,
    metadata: { plan: p.plan },
  });
  return price.id;
}

const ids = [];
for (const p of PLANS) {
  const productId = await ensureProduct(p);
  const priceId = await ensurePrice(p, productId);
  ids.push({ ...p, productId, priceId });
  console.log(`✓ ${p.name}: product ${productId}, price ${priceId} ($${(p.amount / 100).toFixed(2)}/month)`);
}

const portalFeatures = {
  customer_update: { enabled: true, allowed_updates: ["email", "address", "name"] },
  invoice_history: { enabled: true },
  payment_method_update: { enabled: true },
  subscription_cancel: { enabled: true, mode: "at_period_end", proration_behavior: "none" },
  subscription_update: {
    enabled: true,
    default_allowed_updates: ["price"],
    proration_behavior: "create_prorations",
    products: ids.map((p) => ({ product: p.productId, prices: [p.priceId] })),
  },
};
const portalSettings = {
  business_profile: { headline: "Manage your BuildBrief plan" },
  default_return_url: `${site}/settings#billing`,
  features: portalFeatures,
};
const { data: defaults } = await stripe.billingPortal.configurations.list({ is_default: true, limit: 1 });
if (defaults[0]) {
  await stripe.billingPortal.configurations.update(defaults[0].id, portalSettings);
  console.log(`✓ Customer portal: updated default configuration ${defaults[0].id}`);
} else {
  const created = await stripe.billingPortal.configurations.create(portalSettings);
  console.log(`✓ Customer portal: created configuration ${created.id}`);
  console.log(`  Set STRIPE_PORTAL_CONFIGURATION=${created.id} (or make it the default in the Dashboard).`);
}

const webhookUrl = flag("--webhook-url");
if (webhookUrl) {
  const endpoint = await stripe.webhookEndpoints.create({
    url: webhookUrl,
    description: "BuildBrief subscriptions",
    enabled_events: [
      "checkout.session.completed",
      "checkout.session.async_payment_succeeded",
      "customer.subscription.created",
      "customer.subscription.updated",
      "customer.subscription.deleted",
      "customer.subscription.paused",
      "customer.subscription.resumed",
    ],
  });
  console.log(`✓ Webhook endpoint ${endpoint.id} → ${webhookUrl}`);
  console.log(`  Set STRIPE_WEBHOOK_SECRET=${endpoint.secret ?? "(copy it from the Dashboard)"} (shown only once).`);
}

console.log("\nDone. Prices are found by lookup key, so no price IDs need to be copied anywhere.");
