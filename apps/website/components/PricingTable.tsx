import { ArrowRight, Check, Infinity as InfinityIcon } from "lucide-react";
import { Stagger } from "@/components/motion/Reveal";
import { ButtonLink } from "@/components/ui/Button";
import { PLANS, UNLIMITED_ON_EVERY_PLAN, formatPrice } from "@/config/pricing";
import { APP_LINKS } from "@/config/site";
import { cn } from "@/lib/cn";

/**
 * Plan cards with verified prices and allowances. Every action goes to the
 * BuildBrief app's existing sign-up or checkout flow; nothing is sold here.
 */
export function PricingTable({ headingLevel = "h3" }: { headingLevel?: "h2" | "h3" }) {
  const Heading = headingLevel;
  return (
    <div>
      <Stagger className="grid gap-4 lg:grid-cols-3">
        {PLANS.map((plan) => (
          <div
            key={plan.id}
            className={cn(
              "relative flex flex-col rounded-3xl p-6 sm:p-7",
              plan.featured
                ? "glow-border bg-gradient-to-b from-[#1b1840] to-navy shadow-[0_30px_80px_-30px_rgba(116,68,227,0.7)]"
                : "border border-line bg-surface",
            )}
          >
            {plan.featured ? (
              <span className="absolute -top-3 left-6 rounded-full bg-gradient-to-r from-electric-strong to-violet-strong px-3 py-1 text-xs font-medium text-white">
                Most popular
              </span>
            ) : null}
            <Heading className="text-lg font-semibold">{plan.name}</Heading>
            <p className="mt-1 text-sm text-silver">{plan.tagline}</p>
            <p className="mt-6 flex items-end gap-1.5">
              <span className="text-5xl font-semibold tracking-tight">{formatPrice(plan.priceMonthly)}</span>
              <span className="pb-1.5 text-sm text-silver">USD / month</span>
            </p>
            <dl className="mt-6 grid grid-cols-2 gap-3 border-y border-line py-5">
              <div>
                <dd className="text-2xl font-semibold">{plan.blueprintsPerDay}</dd>
                <dt className="text-xs text-silver">blueprints a day</dt>
              </div>
              <div>
                <dd className="text-2xl font-semibold">{plan.buildsPerDay}</dd>
                <dt className="text-xs text-silver">app builds or fixes a day</dt>
              </div>
            </dl>
            <ul className="mt-5 flex-1 space-y-2.5 text-sm">
              {plan.id !== "free" ? (
                <li className="flex gap-2.5">
                  <Check className="mt-0.5 h-4 w-4 shrink-0 text-success" aria-hidden="true" />
                  Everything in {plan.id === "pro" ? "Free" : "Pro"}
                </li>
              ) : null}
              <li className="flex gap-2.5">
                <Check className="mt-0.5 h-4 w-4 shrink-0 text-success" aria-hidden="true" />
                Works in your browser on any device
              </li>
              <li className="flex gap-2.5">
                <Check className="mt-0.5 h-4 w-4 shrink-0 text-success" aria-hidden="true" />
                Allowances refill over 24 hours
              </li>
              {plan.id !== "free" ? (
                <li className="flex gap-2.5">
                  <Check className="mt-0.5 h-4 w-4 shrink-0 text-success" aria-hidden="true" />
                  Cancel any time from Manage billing
                </li>
              ) : (
                <li className="flex gap-2.5">
                  <Check className="mt-0.5 h-4 w-4 shrink-0 text-success" aria-hidden="true" />
                  No card needed
                </li>
              )}
            </ul>
            <ButtonLink
              href={plan.id === "free" ? APP_LINKS.signUp : APP_LINKS.pricing}
              variant={plan.featured ? "primary" : "secondary"}
              size="lg"
              className="mt-7 w-full"
              aria-label={plan.id === "free" ? "Start free" : `Get ${plan.name} in the BuildBrief app`}
            >
              {plan.id === "free" ? "Start free" : `Get ${plan.name}`}
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </ButtonLink>
          </div>
        ))}
      </Stagger>
      <div className="mt-6 flex flex-col items-center gap-3 rounded-2xl border border-line bg-white/[0.02] px-5 py-4 text-center sm:flex-row sm:justify-center sm:text-left">
        <InfinityIcon className="h-5 w-5 shrink-0 text-lavender" aria-hidden="true" />
        <p className="text-sm text-silver">
          <span className="text-white">Unlimited on every plan:</span> {UNLIMITED_ON_EVERY_PLAN.map((item) => item.charAt(0).toLowerCase() + item.slice(1)).join(", ")}.
        </p>
      </div>
      <p className="mt-4 text-center text-xs text-silver">
        Paid plans are bought securely inside the BuildBrief app. Prices in US dollars; any taxes are shown at checkout.
      </p>
    </div>
  );
}
