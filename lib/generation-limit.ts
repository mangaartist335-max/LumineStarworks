import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PLANS, type PlanId } from "@/lib/plans";

type EventKind = "create" | "regenerate" | "build";
type Pool = "blueprints" | "builds";

// Briefs and app builds each have their own daily allowance, set per plan in
// lib/plans.ts.
const POOL_FOR_KIND: Record<EventKind, Pool> = {
  create: "blueprints",
  regenerate: "blueprints",
  build: "builds",
};
const KINDS_IN_POOL: Record<Pool, EventKind[]> = {
  blueprints: ["create", "regenerate"],
  builds: ["build"],
};
const NOUN: Record<Pool, string> = { blueprints: "blueprints", builds: "app builds" };
const WINDOW_MS = 24 * 60 * 60 * 1000;

export function limitFor(plan: PlanId, pool: Pool): number {
  return pool === "blueprints" ? PLANS[plan].blueprintsPerDay : PLANS[plan].buildsPerDay;
}

export type GenerationLimitResult =
  | { allowed: true }
  | {
      allowed: false;
      message: string;
      /** "limit_reached" when the plan's allowance is used up (vs. a lookup failure). */
      code?: "limit_reached";
      /** True when a bigger plan exists and it's fine to suggest it (website only). */
      upgrade?: boolean;
    };

interface LimitOptions {
  plan?: PlanId;
  /**
   * Who's asking. The phone app is a free companion to the website and
   * never shows purchase prompts (App Store / Play rules), so its messages
   * leave upgrades out.
   */
  audience?: "web" | "app";
}

async function countInPool(supabase: SupabaseClient, userId: string, pool: Pool) {
  const since = new Date(Date.now() - WINDOW_MS).toISOString();
  return supabase
    .from("generation_events")
    .select("id", { count: "exact", head: true })
    .eq("user_id", userId)
    .in("kind", KINDS_IN_POOL[pool])
    .gte("created_at", since);
}

// Counts the user's generations in the last 24 hours and, if they're under
// their plan's limit, records this one. Recording at request time (not on
// success) means firing many requests at once can't slip past the check
// while the earlier ones are still generating.
export async function checkAndRecordGeneration(
  supabase: SupabaseClient,
  userId: string,
  kind: EventKind,
  projectId: string | null,
  { plan = "free", audience = "web" }: LimitOptions = {}
): Promise<GenerationLimitResult> {
  const pool = POOL_FOR_KIND[kind];
  const limit = limitFor(plan, pool);

  const { count, error: countError } = await countInPool(supabase, userId, pool);
  if (countError) {
    console.error("[generation-limit.count]", countError);
    return {
      allowed: false,
      message: "Couldn't check your generation limit. Please try again.",
    };
  }

  if ((count ?? 0) >= limit) {
    const canUpgrade = plan !== "pro_plus" && audience === "web";
    const planName = PLANS[plan].name;
    return {
      allowed: false,
      code: "limit_reached",
      upgrade: canUpgrade,
      message: canUpgrade
        ? `You've used all ${limit} ${NOUN[pool]} for today on the ${planName} plan. Upgrade for more, or they refill over the next 24 hours.`
        : `You've used all ${limit} ${NOUN[pool]} for today. They refill over the next 24 hours.`,
    };
  }

  const { error: insertError } = await supabase
    .from("generation_events")
    .insert({ user_id: userId, project_id: projectId, kind });

  if (insertError) {
    console.error("[generation-limit.insert]", insertError);
    return {
      allowed: false,
      message: "Couldn't check your generation limit. Please try again.",
    };
  }

  return { allowed: true };
}

export interface UsageToday {
  blueprints: { used: number; limit: number };
  builds: { used: number; limit: number };
}

/** How much of today's allowance someone has used (for Settings). */
export async function getUsageToday(
  supabase: SupabaseClient,
  userId: string,
  plan: PlanId
): Promise<UsageToday> {
  const [blueprints, builds] = await Promise.all([
    countInPool(supabase, userId, "blueprints"),
    countInPool(supabase, userId, "builds"),
  ]);
  return {
    blueprints: { used: blueprints.count ?? 0, limit: limitFor(plan, "blueprints") },
    builds: { used: builds.count ?? 0, limit: limitFor(plan, "builds") },
  };
}

/** The JSON body for a refused request (429). */
export function limitResponseBody(result: Extract<GenerationLimitResult, { allowed: false }>) {
  return {
    error: result.message,
    ...(result.code ? { code: result.code } : {}),
    ...(result.upgrade ? { upgrade: true } : {}),
  };
}
