import { NextResponse } from "next/server";
import { TOO_MANY_REQUESTS, allowRequest } from "@/lib/rate-limit";
import { getRequestAuth } from "@/lib/supabase/request";
import { SITE } from "@/lib/site";

// "Download my data": everything BuildBrief stores about the signed-in
// user, as one JSON file. Reads go through the user's own session, so
// database rules (RLS) guarantee it can only ever contain their own rows.
// GET for the website (a normal download link), POST for the mobile app.

async function exportFor(request: Request) {
  const { supabase, user } = await getRequestAuth(request);
  if (!user) {
    return NextResponse.json({ error: "Please sign in first." }, { status: 401 });
  }
  if (!allowRequest(`export:${user.id}`, 5, 60000)) {
    return NextResponse.json(TOO_MANY_REQUESTS, { status: 429 });
  }

  const [profile, subscription, projects, usage] = await Promise.all([
    supabase.from("profiles").select("*").eq("id", user.id).maybeSingle(),
    supabase
      .from("subscriptions")
      .select("plan, status, current_period_end, cancel_at_period_end, stripe_customer_id, stripe_subscription_id, created_at, updated_at")
      .eq("user_id", user.id)
      .maybeSingle(),
    supabase.from("projects").select("*").eq("user_id", user.id).order("created_at", { ascending: true }),
    supabase
      .from("generation_events")
      .select("kind, project_id, created_at")
      .eq("user_id", user.id)
      .order("created_at", { ascending: true }),
  ]);

  if (projects.error || profile.error) {
    console.error("[account.export]", projects.error?.code ?? profile.error?.code);
    return NextResponse.json({ error: "Couldn't prepare your data. Please try again." }, { status: 500 });
  }

  const body = {
    exportedAt: new Date().toISOString(),
    about: `Your data from ${SITE.name} (${SITE.company}). Payment details are held by Stripe; contact ${SITE.supportEmail} for anything not included here.`,
    account: {
      id: user.id,
      email: user.email,
      createdAt: user.created_at,
      details: user.user_metadata ?? {},
    },
    profile: profile.data ?? null,
    subscription: subscription.error ? null : subscription.data ?? null,
    projects: projects.data ?? [],
    usageHistory: usage.error ? [] : usage.data ?? [],
  };

  const date = new Date().toISOString().slice(0, 10);
  return new NextResponse(JSON.stringify(body, null, 2), {
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Content-Disposition": `attachment; filename="buildbrief-data-${date}.json"`,
      "Cache-Control": "no-store",
    },
  });
}

export async function GET(request: Request) {
  return exportFor(request);
}

export async function POST(request: Request) {
  return exportFor(request);
}
