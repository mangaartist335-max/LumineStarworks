import { NextResponse } from "next/server";
import { TOO_MANY_REQUESTS, allowRequest } from "@/lib/rate-limit";
import { getRequestAuth } from "@/lib/supabase/request";
import { getSubscription } from "@/lib/entitlements";
import { createPortalSession } from "@/lib/billing";
import { getStripe } from "@/lib/stripe";
import { isSameOrigin } from "@/lib/http";

// Opens Stripe's customer portal: switch plans, update the card, download
// invoices or cancel.
export async function POST(request: Request) {
  const { supabase, user, audience } = await getRequestAuth(request);
  if (!user) {
    return NextResponse.json({ error: "Please sign in first." }, { status: 401 });
  }
  if (!allowRequest(`portal:${user.id}`, 10, 60000)) {
    return NextResponse.json(TOO_MANY_REQUESTS, { status: 429 });
  }
  if (audience !== "web" || !isSameOrigin(request)) {
    return NextResponse.json({ error: "Billing can be managed on the BuildBrief website." }, { status: 403 });
  }

  const stripe = getStripe();
  if (!stripe) {
    return NextResponse.json(
      { error: "Payments aren't switched on yet. Please check back soon." },
      { status: 503 }
    );
  }

  const subscription = await getSubscription(supabase, user.id);
  if (!subscription?.stripe_customer_id) {
    return NextResponse.json({ error: "You don't have a billing account yet." }, { status: 400 });
  }

  try {
    const url = await createPortalSession(stripe, subscription.stripe_customer_id);
    return NextResponse.json({ url });
  } catch (error) {
    console.error("[billing.portal]", error);
    return NextResponse.json({ error: "Couldn't open billing. Please try again." }, { status: 500 });
  }
}
