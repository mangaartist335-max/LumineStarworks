"use client";

import { useEffect, useRef, useState } from "react";
import { useHydrated } from "@/lib/use-hydrated";
import { useRouter } from "next/navigation";
import { CheckCircle2, CreditCard, Loader2, Sparkles } from "lucide-react";
import { Button, ButtonLink } from "@/components/ui/Button";
import { PLANS, type PlanId } from "@/lib/plans";
import { cn } from "@/lib/utils";
import { openBilling } from "./PlanCards";

export interface BillingCardProps {
  plan: PlanId;
  status: string | null;
  hasBillingAccount: boolean;
  periodEnd: string | null;
  cancelAtPeriodEnd: boolean;
  billingEnabled: boolean;
  usage: {
    blueprints: { used: number; limit: number };
    builds: { used: number; limit: number };
  };
  /** Just back from a successful Stripe Checkout. */
  checkoutSuccess: boolean;
}

// The server doesn't know the visitor's time zone or language, so the page
// first shows the date in UTC (matching the server's HTML), then switches to
// the visitor's own local date once it's running in their browser.
function formatDate(iso: string | null, local: boolean) {
  if (!iso) return null;
  return new Date(iso).toLocaleDateString(local ? undefined : "en-US", {
    month: "long",
    day: "numeric",
    year: "numeric",
    ...(local ? {} : { timeZone: "UTC" }),
  });
}

export function BillingCard(props: BillingCardProps) {
  const { plan, status, hasBillingAccount, periodEnd, cancelAtPeriodEnd, billingEnabled, usage } = props;
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const details = PLANS[plan];
  const hydrated = useHydrated();
  const date = formatDate(periodEnd, hydrated);

  // Stripe tells BuildBrief about a new plan a few seconds after Checkout
  // (by webhook), so refresh until it shows up.
  const [waiting, setWaiting] = useState(props.checkoutSuccess && plan === "free");
  const tries = useRef(0);
  useEffect(() => {
    if (!waiting) return;
    const id = setInterval(() => {
      tries.current += 1;
      router.refresh();
      if (tries.current >= 15) setWaiting(false);
    }, 2000);
    return () => clearInterval(id);
  }, [waiting, router]);
  if (waiting && plan !== "free") setWaiting(false);

  async function manage() {
    setBusy(true);
    setError(null);
    try {
      await openBilling("/api/billing/portal");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Couldn't open billing. Please try again.");
      setBusy(false);
    }
  }

  let statusLine: string;
  if (plan === "free") {
    statusLine = "You're on the free plan.";
  } else if (status === "past_due") {
    statusLine = "We couldn't take your last payment. Please update your card to keep your plan.";
  } else if (cancelAtPeriodEnd && date) {
    statusLine = `Your plan ends on ${date}. You can renew any time before then.`;
  } else if (date) {
    statusLine = `Renews on ${date}.`;
  } else {
    statusLine = "Your plan is active.";
  }

  return (
    <div id="billing" className="mt-6 scroll-mt-6 rounded-xl border border-border bg-surface p-6">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-sm font-semibold text-foreground">Plan &amp; billing</h2>
          <p className="mt-1.5 flex items-center gap-2 text-sm">
            <span
              className={cn(
                "rounded-full px-2 py-0.5 text-xs font-medium",
                plan === "free" ? "bg-background-elevated text-muted" : "accent-gradient text-white"
              )}
            >
              {details.name}
            </span>
            <span className={cn("text-muted", status === "past_due" && "text-warning")}>{statusLine}</span>
          </p>
        </div>
      </div>

      {props.checkoutSuccess && (
        <div className="mt-4 flex items-start gap-2 rounded-lg border border-success/30 bg-success/10 px-3.5 py-2.5 text-sm text-foreground">
          {waiting ? (
            <Loader2 className="mt-0.5 h-4 w-4 shrink-0 animate-spin text-success" />
          ) : (
            <CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0 text-success" />
          )}
          {waiting
            ? "Thanks! Your payment went through. Switching on your new plan…"
            : plan !== "free"
              ? `You're on ${details.name}. Thanks for supporting BuildBrief!`
              : "Thanks! Your plan will appear here in a moment. Refresh the page if it doesn't."}
        </div>
      )}

      <div className="mt-5 grid gap-4 sm:grid-cols-2">
        <UsageMeter label="Blueprints today" {...usage.blueprints} />
        <UsageMeter label="App builds today" {...usage.builds} />
      </div>
      <p className="mt-2 text-xs text-muted-foreground">Allowances refill on a rolling 24-hour basis.</p>

      <div className="mt-5 flex flex-wrap gap-2">
        {plan !== "pro_plus" && (
          <ButtonLink href="/pricing" size="md">
            <Sparkles className="h-4 w-4" />
            {plan === "free" ? "Upgrade" : "See Pro+"}
          </ButtonLink>
        )}
        {hasBillingAccount && billingEnabled && (
          <Button variant="secondary" onClick={manage} disabled={busy}>
            {busy ? <Loader2 className="h-4 w-4 animate-spin" /> : <CreditCard className="h-4 w-4" />}
            Manage billing
          </Button>
        )}
      </div>
      {error && (
        <p role="alert" className="mt-3 text-sm text-danger">
          {error}
        </p>
      )}
    </div>
  );
}

function UsageMeter({ label, used, limit }: { label: string; used: number; limit: number }) {
  const pct = Math.min(100, Math.round((used / Math.max(1, limit)) * 100));
  const full = used >= limit;
  return (
    <div>
      <div className="flex items-baseline justify-between text-sm">
        <span className="text-muted">{label}</span>
        <span className={cn("font-medium tabular-nums", full ? "text-warning" : "text-foreground")}>
          {Math.min(used, limit)} / {limit}
        </span>
      </div>
      <div
        className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-background-elevated"
        role="progressbar"
        aria-label={label}
        aria-valuemin={0}
        aria-valuemax={limit}
        aria-valuenow={Math.min(used, limit)}
      >
        <div
          className={cn("h-full rounded-full transition-all", full ? "bg-warning" : "accent-gradient")}
          style={{ width: `${pct}%` }}
        />
      </div>
    </div>
  );
}
