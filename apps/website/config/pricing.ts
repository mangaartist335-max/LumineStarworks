// BuildBrief's plans, as the website shows them. The source of truth is the
// app's lib/plans.ts (it enforces the limits); tests/unit/pricing.test.ts fails
// if these numbers ever drift from it.

export type PlanId = "free" | "pro" | "pro_plus";

export interface WebsitePlan {
  id: PlanId;
  name: string;
  /** US dollars per month. */
  priceMonthly: number;
  tagline: string;
  /** New or regenerated blueprints per rolling 24 hours. */
  blueprintsPerDay: number;
  /** Build App, Rebuild and "Fix it for me" per rolling 24 hours. */
  buildsPerDay: number;
  featured?: boolean;
}

export const PLANS: WebsitePlan[] = [
  {
    id: "free",
    name: "Free",
    priceMonthly: 0,
    tagline: "Try it out and build your first ideas.",
    blueprintsPerDay: 5,
    buildsPerDay: 5,
  },
  {
    id: "pro",
    name: "Pro",
    priceMonthly: 9.99,
    tagline: "For makers shipping ideas every week.",
    blueprintsPerDay: 25,
    buildsPerDay: 20,
    featured: true,
  },
  {
    id: "pro_plus",
    name: "Pro+",
    priceMonthly: 20,
    tagline: "For power builders and small teams.",
    blueprintsPerDay: 75,
    buildsPerDay: 60,
  },
];

export function formatPrice(price: number): string {
  if (price === 0) return "$0";
  return `$${price % 1 === 0 ? price.toFixed(0) : price.toFixed(2)}`;
}

/** Included on every plan, with no daily limit (from the app's pricing FAQ). */
export const UNLIMITED_ON_EVERY_PLAN = [
  "Editing your blueprints",
  "Playing your apps",
  "Exporting and downloading",
  "Using BuildBrief on any device",
];

export const PRICING_FAQ = [
  {
    q: "What counts as a blueprint or an app build?",
    a: "Every new or regenerated blueprint counts as one blueprint. Every Build App, Rebuild or “Fix it for me” counts as one app build. Allowances refill on a rolling 24-hour basis. Everything else (editing, exporting, downloading, playing your apps, the phone app) is unlimited on every plan.",
  },
  {
    q: "Can I cancel any time?",
    a: "Yes. Cancel from Settings → Plan & billing → Manage billing in the BuildBrief app. You keep your plan until the end of the month you've paid for, then move back to Free. Your projects stay yours either way.",
  },
  {
    q: "Can I switch between Pro and Pro+?",
    a: "Yes, from Manage billing. Upgrades apply straight away and you're only charged the difference for the rest of the month.",
  },
  {
    q: "Does my plan work on my phone?",
    a: "Yes. Your plan belongs to your account, so the same allowances apply wherever you sign in: on the website from any device, and in the BuildBrief phone app once it's released.",
  },
  {
    q: "Are taxes included?",
    a: "Prices are in US dollars. Any taxes are shown at checkout before you pay, and checkout may offer your local currency. There are no set-up or cancellation fees.",
  },
];
