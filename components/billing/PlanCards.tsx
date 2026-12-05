"use client";

import { useState } from "react";
import { Check, Loader2, Sparkles } from "lucide-react";
import { Button, ButtonLink } from "@/components/ui/Button";
import { PLANS, PLAN_ORDER, formatPrice, type PaidPlanId, type PlanId } from "@/lib/plans";
import { cn } from "@/lib/utils";
import { playSfx } from "@/lib/sfx";

/** Opens Stripe Checkout (or the portal for people already on a paid plan). */
export async function openBilling(path: "/api/billing/checkout" | "/api/billing/portal", plan?: PaidPlanId) {
  const res = await fetch(path, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(plan ? { plan } : {}),
  });
  const data = (await res.json().catch(() => ({}))) as { url?: string; error?: string };
  if (!res.ok || !data.url) throw new Error(data.error || "Couldn't open billing. Please try again.");
  // Only ever follow Stripe's own pages.
  const url = new URL(data.url);
  if (url.protocol !== "https:" && !url.hostname.endsWith("localhost")) throw new Error("Unexpected billing link.");
  window.location.assign(url.toString());
}

export function PlanCards({
  currentPlan,
  isAuthed,
  billingEnabled,
  premiumModel,
}: {
  /** The signed-in user's plan, or null when signed out. */
  currentPlan: PlanId | null;
  isAuthed: boolean;
  billingEnabled: boolean;
  /** Whether Pro+ really gets a premium model (only shown if configured). */
  premiumModel: boolean;
}) {
  const [busy, setBusy] = useState<PlanId | null>(null);
  const [error, setError] = useState<string | null>(null);

  async function choose(plan: PlanId) {
    setError(null);
    setBusy(plan);
    playSfx("tap");
    try {
      if (plan === "free" || currentPlan === plan || (currentPlan && currentPlan !== "free")) {
        // Downgrades, switches and cancellations happen in Stripe's portal.
        await openBilling("/api/billing/portal");
      } else {
        await openBilling("/api/billing/checkout", plan);
      }
    } catch (err) {
      playSfx("error");
      setError(err instanceof Error ? err.message : "Couldn't open billing. Please try again.");
      setBusy(null);
    }
  }

  return (
    <div>
      <div className="grid gap-4 md:grid-cols-3">
        {PLAN_ORDER.map((id) => {
          const plan = PLANS[id];
          const featured = id === "pro";
          const isCurrent = currentPlan === id;
          const highlights =
            id === "pro_plus" && premiumModel
              ? [...plan.highlights, "Apps built with our most capable AI model"]
              : plan.highlights;
          return (
            <div
              key={id}
              className={cn(
                "relative flex flex-col rounded-xl border bg-surface p-6",
                featured ? "border-accent/60 shadow-[0_0_0_1px_rgba(91,124,250,0.25),0_20px_60px_-30px_rgba(91,124,250,0.6)]" : "border-border"
              )}
            >
              {featured && (
                <span className="absolute -top-3 left-6 inline-flex items-center gap-1 rounded-full accent-gradient px-2.5 py-0.5 text-xs font-medium text-white">
                  <Sparkles className="h-3 w-3" aria-hidden="true" />
                  Recommended
                </span>
              )}
              <div className="flex items-center justify-between gap-2">
                <h3 className="text-lg font-semibold">{plan.name}</h3>
                {isCurrent && (
                  <span className="rounded-full border border-success/40 bg-success/10 px-2 py-0.5 text-xs font-medium text-success">
                    Your plan
                  </span>
                )}
              </div>
              <p className="mt-1 text-sm text-muted">{plan.tagline}</p>
              <p className="mt-5 flex items-baseline gap-1">
                <span className="text-4xl font-semibold tracking-tight">{formatPrice(plan)}</span>
                <span className="text-sm text-muted">USD / month</span>
              </p>
              <ul className="mt-6 flex-1 space-y-2.5 text-sm">
                {highlights.map((h) => (
                  <li key={h} className="flex items-start gap-2">
                    <Check className="mt-0.5 h-4 w-4 shrink-0 text-accent" aria-hidden="true" />
                    <span className="text-foreground">{h}</span>
                  </li>
                ))}
              </ul>
              <div className="mt-7">
                <PlanButton
                  id={id}
                  currentPlan={currentPlan}
                  isAuthed={isAuthed}
                  billingEnabled={billingEnabled}
                  featured={featured}
                  busy={busy}
                  onChoose={choose}
                />
              </div>
            </div>
          );
        })}
      </div>
      {error && (
        <p role="alert" className="mt-4 text-center text-sm text-danger">
          {error}
        </p>
      )}
    </div>
  );
}

function PlanButton({
  id,
  currentPlan,
  isAuthed,
  billingEnabled,
  featured,
  busy,
  onChoose,
}: {
  id: PlanId;
  currentPlan: PlanId | null;
  isAuthed: boolean;
  billingEnabled: boolean;
  featured: boolean;
  busy: PlanId | null;
  onChoose: (plan: PlanId) => void;
}) {
  const variant = featured ? "primary" : "secondary";
  const plan = PLANS[id];

  if (!isAuthed) {
    return (
      <ButtonLink href="/auth/sign-up" variant={variant} className="w-full">
        {id === "free" ? "Start for free" : `Get ${plan.name}`}
      </ButtonLink>
    );
  }

  const isCurrent = currentPlan === id;
  if (id === "free") {
    if (isCurrent || !billingEnabled) {
      return (
        <ButtonLink href="/dashboard" variant="secondary" className="w-full">
          Go to dashboard
        </ButtonLink>
      );
    }
    return (
      <Button variant="secondary" className="w-full" onClick={() => onChoose(id)} disabled={busy !== null}>
        {busy === id && <Loader2 className="h-4 w-4 animate-spin" />}
        Manage billing
      </Button>
    );
  }

  if (!billingEnabled) {
    return (
      <Button variant={variant} className="w-full" disabled>
        Coming soon
      </Button>
    );
  }

  const label = isCurrent
    ? "Manage billing"
    : currentPlan && currentPlan !== "free"
      ? `Switch to ${plan.name}`
      : `Upgrade to ${plan.name}`;
  return (
    <Button
      variant={isCurrent ? "secondary" : variant}
      className="w-full"
      onClick={() => onChoose(id)}
      disabled={busy !== null}
    >
      {busy === id && <Loader2 className="h-4 w-4 animate-spin" />}
      {label}
    </Button>
  );
}
