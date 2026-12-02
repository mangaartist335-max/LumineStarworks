import type { Metadata } from "next";
import Link from "next/link";
import { MarketingHeader } from "@/components/marketing/MarketingHeader";
import { PlanCards } from "@/components/billing/PlanCards";
import { Logo } from "@/components/Logo";
import { createClient } from "@/lib/supabase/server";
import { getUserPlan, hasPremiumModel } from "@/lib/entitlements";
import { isBillingConfigured } from "@/lib/stripe";

export const metadata: Metadata = {
  title: "Pricing — BuildBrief",
  description: "Start free. Upgrade to Pro or Pro+ when you're building more.",
};

const FAQ = [
  {
    q: "What counts as a blueprint or an app build?",
    a: "Every new plan or regenerated plan is one blueprint. Every Build App, Rebuild or “Fix it for me” is one app build. Allowances refill on a rolling 24-hour basis.",
  },
  {
    q: "Can I cancel any time?",
    a: "Yes. Cancel from Settings → Plan & billing → Manage billing. You keep your plan until the end of the month you've paid for, then move back to Free. Your projects stay yours either way.",
  },
  {
    q: "Can I switch between Pro and Pro+?",
    a: "Yes, from Manage billing. Upgrades apply straight away and you're only charged the difference for the rest of the month.",
  },
  {
    q: "Does my plan work in the phone app?",
    a: "Yes. Your plan belongs to your account, so the same allowances apply on the website and in the BuildBrief app.",
  },
];

export default async function PricingPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const plan = user ? await getUserPlan(supabase, user.id) : null;
  const cancelled = params.checkout === "cancelled";

  return (
    <div className="flex min-h-full flex-col">
      <MarketingHeader isAuthed={!!user} />
      <main className="flex-1">
        <section className="bg-radial-glow border-b border-border py-16 sm:py-20">
          <div className="mx-auto max-w-5xl px-6">
            <div className="mx-auto max-w-2xl text-center">
              <h1 className="text-4xl font-semibold tracking-tight sm:text-5xl">
                Simple plans for every builder
              </h1>
              <p className="mt-4 text-lg text-muted">
                Start free. Upgrade when you&apos;re turning out more ideas.
              </p>
              {cancelled && (
                <p className="mx-auto mt-5 max-w-md rounded-lg border border-border bg-surface px-4 py-2.5 text-sm text-muted">
                  No worries, nothing was charged. Pick a plan whenever you&apos;re ready.
                </p>
              )}
            </div>
            <div className="mt-12">
              <PlanCards
                currentPlan={plan}
                isAuthed={!!user}
                billingEnabled={isBillingConfigured()}
                premiumModel={hasPremiumModel()}
              />
            </div>
            <p className="mt-6 text-center text-xs text-muted-foreground">
              Prices in US dollars. Plans renew monthly until cancelled. Secure payments by Stripe.
              By subscribing you agree to our <Link href="/terms" className="underline hover:text-foreground">Terms</Link>.
            </p>
          </div>
        </section>

        <section className="py-16">
          <div className="mx-auto max-w-3xl px-6">
            <h2 className="text-center text-2xl font-semibold tracking-tight">Questions</h2>
            <dl className="mt-8 space-y-4">
              {FAQ.map(({ q, a }) => (
                <div key={q} className="rounded-xl border border-border bg-surface p-5">
                  <dt className="font-medium text-foreground">{q}</dt>
                  <dd className="mt-1.5 text-sm text-muted">{a}</dd>
                </div>
              ))}
            </dl>
          </div>
        </section>
      </main>

      <footer className="border-t border-border py-8">
        <div className="mx-auto flex max-w-6xl flex-col items-center justify-between gap-4 px-6 text-sm text-muted-foreground sm:flex-row">
          <Logo wordmarkClassName="text-sm text-muted" />
          <nav className="flex gap-5">
            <Link href="/support" className="hover:text-foreground">Support</Link>
            <Link href="/privacy" className="hover:text-foreground">Privacy</Link>
            <Link href="/terms" className="hover:text-foreground">Terms</Link>
          </nav>
          <p>&copy; {new Date().getFullYear()} BuildBrief</p>
        </div>
      </footer>
    </div>
  );
}
