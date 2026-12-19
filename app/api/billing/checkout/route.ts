import { NextResponse } from "next/server";
import { TOO_MANY_REQUESTS, allowRequest } from "@/lib/rate-limit";
import { z } from "zod";
import { getRequestAuth } from "@/lib/supabase/request";
import { createAdminClient } from "@/lib/supabase/admin";
import { getSubscription } from "@/lib/entitlements";
import { effectivePlan } from "@/lib/plans";
import { createCheckoutSession, createPortalSession, ensureCustomer } from "@/lib/billing";
import { BillingSetupError, getStripe } from "@/lib/stripe";
import { isSameOrigin } from "@/lib/http";

const bodySchema = z.object({ plan: z.enum(["pro", "pro_plus"]) });

// Starts Stripe Checkout for Pro or Pro+ and returns its URL. Someone who
// already pays is sent to the customer portal instead, to switch plans
// there, so nobody ends up with two subscriptions.
export async function POST(request: Request) {
  const { supabase, user, audience } = await getRequestAuth(request);
  if (!user) {
    return NextResponse.json({ error: "Please sign in first." }, { status: 401 });
  }
  if (!allowRequest(`checkout:${user.id}`, 10, 60000)) {
    return NextResponse.json(TOO_MANY_REQUESTS, { status: 429 });
  }
  if (audience !== "web" || !isSameOrigin(request)) {
    return NextResponse.json({ error: "Plans can be changed on the BuildBrief website." }, { status: 403 });
  }

  let body: unknown;
  try {
    body = await request.json();
  } catch {
    return NextResponse.json({ error: "Invalid request." }, { status: 400 });
  }
  const parsed = bodySchema.safeParse(body);
  if (!parsed.success) {
    return NextResponse.json({ error: "Choose Pro or Pro+." }, { status: 400 });
  }

  const stripe = getStripe();
  const admin = createAdminClient();
  if (!stripe || !admin) {
    return NextResponse.json(
      { error: "Payments aren't switched on yet. Please check back soon." },
      { status: 503 }
    );
  }

  try {
    const subscription = await getSubscription(supabase, user.id);
    if (effectivePlan(subscription) !== "free" && subscription?.stripe_customer_id) {
      const url = await createPortalSession(stripe, subscription.stripe_customer_id);
      return NextResponse.json({ url, portal: true });
    }
    const customerId = await ensureCustomer(stripe, admin, user, subscription);
    const url = await createCheckoutSession(stripe, {
      customerId,
      userId: user.id,
      plan: parsed.data.plan,
    });
    return NextResponse.json({ url });
  } catch (error) {
    console.error("[billing.checkout]", error);
    const message =
      error instanceof BillingSetupError
        ? "Payments aren't fully set up yet. Please check back soon."
        : (error as { code?: string })?.code === "PGRST205" || (error as { code?: string })?.code === "42P01"
          ? "Billing needs a database update. Run supabase/migrations/0006_subscriptions.sql in Supabase."
          : "Couldn't open checkout. Please try again.";
    return NextResponse.json({ error: message }, { status: 500 });
  }
}
