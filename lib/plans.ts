// BuildBrief's plans. Shared by the server (which enforces them) and the UI
// (which describes them). The mobile app keeps a copy in
// apps/mobile/src/shared/plans.ts: keep the two in sync.
//
// Limits are rolling 24-hour windows, the same mechanism the free tier has
// always used. Tune them here; nothing else needs to change.

export type PlanId = "free" | "pro" | "pro_plus";
export type PaidPlanId = Exclude<PlanId, "free">;

export interface Plan {
  id: PlanId;
  name: string;
  /** US dollars per month. */
  priceMonthly: number;
  tagline: string;
  /** New blueprints + regenerations per 24 hours. */
  blueprintsPerDay: number;
  /** App builds + "Fix it for me" repairs per 24 hours. */
  buildsPerDay: number;
  /** Builds apps with the premium model (when one is configured). */
  premiumModel: boolean;
  highlights: string[];
}

export const PLANS: Record<PlanId, Plan> = {
  free: {
    id: "free",
    name: "Free",
    priceMonthly: 0,
    tagline: "Try it out and build your first ideas.",
    blueprintsPerDay: 5,
    buildsPerDay: 5,
    premiumModel: false,
    highlights: [
      "5 blueprints a day",
      "5 app builds or fixes a day",
      "Website, phone app and downloads",
    ],
  },
  pro: {
    id: "pro",
    name: "Pro",
    priceMonthly: 9.99,
    tagline: "For makers shipping ideas every week.",
    blueprintsPerDay: 25,
    buildsPerDay: 20,
    premiumModel: false,
    highlights: [
      "25 blueprints a day",
      "20 app builds or fixes a day",
      "Everything in Free",
    ],
  },
  pro_plus: {
    id: "pro_plus",
    name: "Pro+",
    priceMonthly: 20,
    tagline: "For power builders and small teams.",
    blueprintsPerDay: 75,
    buildsPerDay: 60,
    premiumModel: true,
    highlights: [
      "75 blueprints a day",
      "60 app builds or fixes a day",
      "Everything in Pro",
    ],
  },
};

export const PLAN_ORDER: PlanId[] = ["free", "pro", "pro_plus"];
export const PAID_PLANS: PaidPlanId[] = ["pro", "pro_plus"];

export function isPaidPlan(value: unknown): value is PaidPlanId {
  return value === "pro" || value === "pro_plus";
}

export function formatPrice(plan: Plan): string {
  if (plan.priceMonthly === 0) return "$0";
  return `$${plan.priceMonthly % 1 === 0 ? plan.priceMonthly.toFixed(0) : plan.priceMonthly.toFixed(2)}`;
}

/** Stripe statuses that keep paid features on (past_due = Stripe is still retrying the card). */
const PAID_ACCESS_STATUSES = new Set(["active", "trialing", "past_due"]);

export interface SubscriptionRow {
  plan: PlanId;
  status: string;
  stripe_customer_id: string | null;
  stripe_subscription_id: string | null;
  current_period_end: string | null;
  cancel_at_period_end: boolean;
}

/** The plan someone actually gets right now, given their subscription row (if any). */
export function effectivePlan(row: Pick<SubscriptionRow, "plan" | "status"> | null | undefined): PlanId {
  if (!row || !isPaidPlan(row.plan)) return "free";
  return PAID_ACCESS_STATUSES.has(row.status) ? row.plan : "free";
}
