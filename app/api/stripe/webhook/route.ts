import { NextResponse } from "next/server";
import type Stripe from "stripe";
import { createAdminClient } from "@/lib/supabase/admin";
import { handleStripeEvent } from "@/lib/billing";
import { getStripe } from "@/lib/stripe";

// Stripe → BuildBrief. Every request must carry a valid Stripe-Signature
// for STRIPE_WEBHOOK_SECRET (checked against the raw, unparsed body, with
// Stripe's default 5-minute replay window); anything else is rejected
// before it can touch the database.
export async function POST(request: Request) {
  const stripe = getStripe();
  const admin = createAdminClient();
  const secret = process.env.STRIPE_WEBHOOK_SECRET?.trim();
  if (!stripe || !admin || !secret) {
    console.error("[stripe.webhook] billing isn't configured");
    return NextResponse.json({ error: "Not configured." }, { status: 503 });
  }

  const signature = request.headers.get("stripe-signature");
  if (!signature) {
    return NextResponse.json({ error: "Missing signature." }, { status: 400 });
  }

  const payload = await request.text();
  let event: Stripe.Event;
  try {
    event = stripe.webhooks.constructEvent(payload, signature, secret);
  } catch {
    return NextResponse.json({ error: "Invalid signature." }, { status: 400 });
  }

  try {
    const result = await handleStripeEvent(stripe, admin, event);
    if (result) console.info("[stripe.webhook]", event.type, result);
  } catch (error) {
    // A 500 makes Stripe retry later, so a blip doesn't lose a payment.
    console.error("[stripe.webhook]", event.type, event.id, error);
    return NextResponse.json({ error: "Couldn't process this event." }, { status: 500 });
  }

  return NextResponse.json({ received: true });
}
