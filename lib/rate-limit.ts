import "server-only";

// A small per-user throttle for account and billing endpoints, so a
// runaway script or double-clicking loop can't hammer Stripe or the
// database. It lives in each server instance's memory, so it's a speed
// bump, not a hard global limit: the AI endpoints use the database-backed
// daily limits in lib/generation-limit.ts instead. For stricter global
// limits, add a Vercel Firewall rate-limit rule (see PRODUCTION_READINESS.md).

const buckets = new Map<string, number[]>();
const MAX_KEYS = 5_000;

export function allowRequest(key: string, limit: number, windowMs: number): boolean {
  const now = Date.now();
  const recent = (buckets.get(key) ?? []).filter((t) => now - t < windowMs);
  if (recent.length >= limit) {
    buckets.set(key, recent);
    return false;
  }
  recent.push(now);
  buckets.set(key, recent);
  if (buckets.size > MAX_KEYS) {
    // Forget the oldest keys so memory stays bounded.
    for (const k of Array.from(buckets.keys()).slice(0, buckets.size - MAX_KEYS)) buckets.delete(k);
  }
  return true;
}

export const TOO_MANY_REQUESTS = { error: "Too many requests. Please wait a minute and try again." };
