import "server-only";
import type Stripe from "stripe";
import type { SupabaseClient, User } from "@supabase/supabase-js";
import { isPaidPlan, type PaidPlanId, type PlanId, type SubscriptionRow } from "@/lib/plans";
import { planForPrice, priceIdForPlan, siteUrl } from "@/lib/stripe";

// Billing flows: Checkout, the customer portal, webhook syncing and account
// deletion. Stripe is the source of truth for subscriptions; the
// `subscriptions` table is a copy that only the server writes, so plans can
// be checked quickly on every AI request.

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const LIVE_STATUSES = new Set(["active", "trialing", "past_due", "unpaid", "incomplete", "paused"]);

export function isLiveStatus(status: string | null | undefined): boolean {
  return !!status && LIVE_STATUSES.has(status);
}

/** The customer for this user, creating it (once) the first time they check out. */
export async function ensureCustomer(
  stripe: Stripe,
  admin: SupabaseClient,
  user: Pick<User, "id" | "email">,
  existing: Pick<SubscriptionRow, "stripe_customer_id"> | null
): Promise<string> {
  if (existing?.stripe_customer_id) return existing.stripe_customer_id;
  const customer = await stripe.customers.create(
    { email: user.email ?? undefined, metadata: { user_id: user.id } },
    // Two quick clicks can't create two customers.
    { idempotencyKey: `buildbrief-customer-${user.id}-${user.email ?? ""}` }
  );
  const { error } = await admin
    .from("subscriptions")
    .upsert({ user_id: user.id, stripe_customer_id: customer.id }, { onConflict: "user_id" });
  if (error) throw error;
  return customer.id;
}

export async function createCheckoutSession(
  stripe: Stripe,
  params: { customerId: string; userId: string; plan: PaidPlanId }
): Promise<string> {
  const price = await priceIdForPlan(stripe, params.plan);
  const site = siteUrl();
  const session = await stripe.checkout.sessions.create({
    mode: "subscription",
    customer: params.customerId,
    client_reference_id: params.userId,
    line_items: [{ price, quantity: 1 }],
    allow_promotion_codes: true,
    billing_address_collection: "auto",
    customer_update: { address: "auto", name: "auto" },
    metadata: { user_id: params.userId, plan: params.plan },
    subscription_data: { metadata: { user_id: params.userId, plan: params.plan } },
    success_url: `${site}/settings?checkout=success#billing`,
    cancel_url: `${site}/pricing?checkout=cancelled`,
  });
  if (!session.url) throw new Error("Stripe didn't return a Checkout URL.");
  return session.url;
}

export async function createPortalSession(stripe: Stripe, customerId: string): Promise<string> {
  const configuration = process.env.STRIPE_PORTAL_CONFIGURATION?.trim();
  const session = await stripe.billingPortal.sessions.create({
    customer: customerId,
    return_url: `${siteUrl()}/settings#billing`,
    ...(configuration ? { configuration } : {}),
  });
  return session.url;
}

async function userIdForCustomer(
  stripe: Stripe,
  admin: SupabaseClient,
  customerId: string
): Promise<string | null> {
  const { data } = await admin
    .from("subscriptions")
    .select("user_id")
    .eq("stripe_customer_id", customerId)
    .maybeSingle<{ user_id: string }>();
  if (data?.user_id) return data.user_id;
  const customer = await stripe.customers.retrieve(customerId);
  if ("deleted" in customer && customer.deleted) return null;
  return (customer as Stripe.Customer).metadata?.user_id ?? null;
}

export interface SyncResult {
  userId: string | null;
  plan: PlanId | null;
  status: string | null;
  skipped?: string;
}

/**
 * Copies one subscription's current state from Stripe into Supabase.
 * Always re-reads the subscription from Stripe instead of trusting the event
 * body, so retried or out-of-order webhooks can't leave a stale plan behind.
 */
export async function syncSubscription(
  stripe: Stripe,
  admin: SupabaseClient,
  subscriptionId: string,
  hintUserId?: string | null
): Promise<SyncResult> {
  const sub = await stripe.subscriptions.retrieve(subscriptionId);
  const customerId = typeof sub.customer === "string" ? sub.customer : sub.customer.id;

  let userId = sub.metadata?.user_id || hintUserId || null;
  if (!userId || !UUID_RE.test(userId)) userId = await userIdForCustomer(stripe, admin, customerId);
  if (!userId || !UUID_RE.test(userId)) {
    console.warn("[billing.sync] no BuildBrief user for subscription", sub.id);
    return { userId: null, plan: null, status: sub.status, skipped: "no_user" };
  }

  const item = sub.items?.data?.[0];
  const plan = planForPrice(item?.price) ?? null;
  if (!plan && isLiveStatus(sub.status)) {
    console.warn("[billing.sync] subscription uses a price that isn't a BuildBrief plan", sub.id, item?.price?.id);
  }

  // Someone with two subscriptions (two checkouts at once): a cancelled
  // extra one must not downgrade the one that's still paid for.
  const { data: current } = await admin
    .from("subscriptions")
    .select("stripe_subscription_id, status")
    .eq("user_id", userId)
    .maybeSingle<{ stripe_subscription_id: string | null; status: string }>();
  if (
    current?.stripe_subscription_id &&
    current.stripe_subscription_id !== sub.id &&
    isLiveStatus(current.status) &&
    !isLiveStatus(sub.status)
  ) {
    return { userId, plan, status: sub.status, skipped: "older_subscription" };
  }

  const periodEnd = item?.current_period_end;
  const row = {
    user_id: userId,
    stripe_customer_id: customerId,
    stripe_subscription_id: sub.id,
    plan: plan && isPaidPlan(plan) ? plan : "free",
    status: sub.status,
    price_id: item?.price?.id ?? null,
    current_period_end: periodEnd ? new Date(periodEnd * 1000).toISOString() : null,
    cancel_at_period_end: !!sub.cancel_at_period_end || !!sub.cancel_at,
  };
  const { error } = await admin.from("subscriptions").upsert(row, { onConflict: "user_id" });
  if (error) {
    // The account was deleted (foreign key gone): nothing left to update.
    if (error.code === "23503") return { userId, plan, status: sub.status, skipped: "user_deleted" };
    throw error;
  }
  return { userId, plan: row.plan as PlanId, status: sub.status };
}

/** Handles one verified webhook event. Unknown event types are ignored. */
export async function handleStripeEvent(
  stripe: Stripe,
  admin: SupabaseClient,
  event: Stripe.Event
): Promise<SyncResult | null> {
  switch (event.type) {
    case "checkout.session.completed":
    case "checkout.session.async_payment_succeeded": {
      const session = event.data.object as Stripe.Checkout.Session;
      if (session.mode !== "subscription" || !session.subscription) return null;
      const subscriptionId =
        typeof session.subscription === "string" ? session.subscription : session.subscription.id;
      return syncSubscription(
        stripe,
        admin,
        subscriptionId,
        session.client_reference_id ?? session.metadata?.user_id
      );
    }
    case "customer.subscription.created":
    case "customer.subscription.updated":
    case "customer.subscription.deleted":
    case "customer.subscription.paused":
    case "customer.subscription.resumed": {
      const sub = event.data.object as Stripe.Subscription;
      return syncSubscription(stripe, admin, sub.id);
    }
    default:
      return null;
  }
}

/**
 * Cancels every subscription this customer still has (used before deleting
 * an account, so nobody keeps being charged for an account that's gone).
 */
export async function cancelAllSubscriptions(stripe: Stripe, customerId: string): Promise<number> {
  let cancelled = 0;
  const list = await stripe.subscriptions.list({ customer: customerId, status: "all", limit: 100 });
  for (const sub of list.data) {
    if (!isLiveStatus(sub.status)) continue;
    await stripe.subscriptions.cancel(sub.id);
    cancelled++;
  }
  return cancelled;
}
