import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { isMissingTableError } from "@/lib/db-errors";
import { PLANS, effectivePlan, type PlanId, type SubscriptionRow } from "@/lib/plans";

const SUBSCRIPTION_COLUMNS =
  "plan, status, stripe_customer_id, stripe_subscription_id, current_period_end, cancel_at_period_end";

/**
 * The signed-in user's subscription row, read through their own client (RLS
 * only lets them see their own). Until migration 0006 has run there's no
 * table, and everyone is simply on Free, so nothing else breaks.
 */
export async function getSubscription(
  supabase: SupabaseClient,
  userId: string
): Promise<SubscriptionRow | null> {
  const { data, error } = await supabase
    .from("subscriptions")
    .select(SUBSCRIPTION_COLUMNS)
    .eq("user_id", userId)
    .maybeSingle<SubscriptionRow>();
  if (error) {
    if (!isMissingTableError(error)) console.error("[entitlements.subscription]", error);
    return null;
  }
  return data;
}

/** The plan this user gets right now: the server's answer, never the client's. */
export async function getUserPlan(supabase: SupabaseClient, userId: string): Promise<PlanId> {
  return effectivePlan(await getSubscription(supabase, userId));
}

/**
 * The model to build apps with on this plan: Pro+ uses ANTHROPIC_MODEL_PREMIUM
 * when it's set, everyone else (and Pro+ without it) uses ANTHROPIC_MODEL.
 */
export function appBuildModelFor(plan: PlanId): string | undefined {
  if (!PLANS[plan].premiumModel) return undefined;
  return process.env.ANTHROPIC_MODEL_PREMIUM?.trim() || undefined;
}

export function hasPremiumModel(): boolean {
  return !!process.env.ANTHROPIC_MODEL_PREMIUM?.trim();
}
