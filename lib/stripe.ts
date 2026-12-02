import "server-only";
import Stripe from "stripe";
import { isPaidPlan, type PaidPlanId, type PlanId } from "@/lib/plans";
import { SITE } from "@/lib/site";

// Stripe setup lives here. Everything is driven by environment variables
// (see docs/BILLING.md); with STRIPE_SECRET_KEY unset, billing is simply
// switched off and everyone stays on Free.

/** Stable names for the two prices, created by scripts/stripe-setup.mjs. */
export const PRICE_LOOKUP_KEYS: Record<PaidPlanId, string> = {
  pro: "buildbrief_pro_monthly",
  pro_plus: "buildbrief_pro_plus_monthly",
};

let cached: Stripe | null = null;

export function getStripe(): Stripe | null {
  const key = process.env.STRIPE_SECRET_KEY?.trim();
  if (!key) return null;
  if (!cached) {
    cached = new Stripe(key, {
      appInfo: { name: "BuildBrief" },
      maxNetworkRetries: 2,
      ...mockServerConfig(key),
    });
  }
  return cached;
}

/**
 * Local testing only: STRIPE_MOCK_URL points the SDK at stripe-mock (Stripe's
 * official mock API server). It's ignored for anything but a test-mode key,
 * so live traffic can never be redirected.
 */
function mockServerConfig(key: string): Partial<Stripe.StripeConfig> {
  const mock = process.env.STRIPE_MOCK_URL?.trim();
  if (!mock || !key.startsWith("sk_test_")) return {};
  const url = new URL(mock);
  return {
    host: url.hostname,
    port: url.port || (url.protocol === "https:" ? "443" : "80"),
    protocol: url.protocol === "https:" ? "https" : "http",
  };
}

export function isBillingConfigured(): boolean {
  return !!process.env.STRIPE_SECRET_KEY?.trim();
}

/** The site's public address, used for Checkout and portal return links. */
export function siteUrl(): string {
  return (process.env.NEXT_PUBLIC_SITE_URL?.trim() || SITE.url).replace(/\/+$/, "");
}

function envPriceId(plan: PaidPlanId): string | undefined {
  const value = plan === "pro" ? process.env.STRIPE_PRICE_PRO : process.env.STRIPE_PRICE_PRO_PLUS;
  return value?.trim() || undefined;
}

export class BillingSetupError extends Error {}

const priceCache = new Map<PaidPlanId, { id: string; at: number }>();
const PRICE_CACHE_MS = 10 * 60 * 1000;

/** The Stripe price to charge for a plan: STRIPE_PRICE_* if set, else by lookup key. */
export async function priceIdForPlan(stripe: Stripe, plan: PaidPlanId): Promise<string> {
  const fromEnv = envPriceId(plan);
  if (fromEnv) return fromEnv;
  const hit = priceCache.get(plan);
  if (hit && Date.now() - hit.at < PRICE_CACHE_MS) return hit.id;
  const { data } = await stripe.prices.list({
    lookup_keys: [PRICE_LOOKUP_KEYS[plan]],
    active: true,
    limit: 1,
  });
  const price = data[0];
  if (!price) {
    throw new BillingSetupError(
      `No Stripe price found for ${plan}. Run scripts/stripe-setup.mjs or set STRIPE_PRICE_${plan === "pro" ? "PRO" : "PRO_PLUS"}.`
    );
  }
  priceCache.set(plan, { id: price.id, at: Date.now() });
  return price.id;
}

/**
 * Which plan a Stripe price grants. Checked in order: the price's
 * metadata.plan (set by the setup script, and the safest to keep when you
 * change prices later), its lookup key, then the STRIPE_PRICE_* ids.
 */
export function planForPrice(price: Stripe.Price | string | null | undefined): PlanId | null {
  if (!price) return null;
  if (typeof price !== "string") {
    if (isPaidPlan(price.metadata?.plan)) return price.metadata.plan;
    for (const plan of ["pro", "pro_plus"] as const) {
      if (price.lookup_key === PRICE_LOOKUP_KEYS[plan]) return plan;
    }
  }
  const id = typeof price === "string" ? price : price.id;
  for (const plan of ["pro", "pro_plus"] as const) {
    if (envPriceId(plan) === id) return plan;
  }
  return null;
}
