import { Check, Minus } from "lucide-react";
import type { Metadata } from "next";
import { FAQSection } from "@/components/FAQSection";
import { PageHero } from "@/components/PageHero";
import { PricingTable } from "@/components/PricingTable";
import { Reveal } from "@/components/motion/Reveal";
import { Container, SectionHeading } from "@/components/ui/Section";
import { PLANS, PRICING_FAQ, formatPrice } from "@/config/pricing";
import { APP_LINKS } from "@/config/site";

export const metadata: Metadata = {
  title: "Pricing",
  description: "Start free with 5 blueprints and 5 app builds a day. Pro is $9.99 a month and Pro+ is $20 a month, with higher daily allowances.",
  alternates: { canonical: "/pricing" },
};

type Cell = string | boolean;

const ROWS: { label: string; values: (plan: (typeof PLANS)[number]) => Cell }[] = [
  { label: "Price", values: (p) => `${formatPrice(p.priceMonthly)} / month` },
  { label: "Blueprints a day (new or regenerated)", values: (p) => String(p.blueprintsPerDay) },
  { label: "App builds or fixes a day (Build App, Rebuild, Fix it for me)", values: (p) => String(p.buildsPerDay) },
  { label: "Editing blueprints", values: () => "Unlimited" },
  { label: "Playing your apps", values: () => "Unlimited" },
  { label: "Exporting and downloading", values: () => "Unlimited" },
  { label: "Works on computers, phones and tablets", values: () => true },
  { label: "BuildBrief phone app (coming to app stores)", values: () => true },
  { label: "Download my data and delete my account", values: () => true },
  { label: "Card required", values: (p) => p.priceMonthly > 0 },
  { label: "Cancel any time", values: (p) => (p.priceMonthly > 0 ? true : "Nothing to cancel") },
];

function CellValue({ value }: { value: Cell }) {
  if (value === true) return <Check className="mx-auto h-4 w-4 text-success" aria-label="Yes" />;
  if (value === false) return <Minus className="mx-auto h-4 w-4 text-silver" aria-label="No" />;
  return <span>{value}</span>;
}

export default function PricingPage() {
  return (
    <>
      <PageHero
        eyebrow="Pricing"
        title="Simple plans for every builder"
        description="Start free, no card needed. Upgrade inside BuildBrief when you're building more, and cancel any time."
      />
      <section className="py-16 sm:py-20" aria-label="Plans">
        <Container>
          <PricingTable headingLevel="h2" />
        </Container>
      </section>

      <section className="border-t border-line py-20 sm:py-24" aria-labelledby="compare-title">
        <Container>
          <SectionHeading id="compare-title" eyebrow="Compare" title="Compare plans" />
          <Reveal className="mt-10">
            <div tabIndex={0} role="region" aria-labelledby="compare-title" className="overflow-x-auto rounded-3xl border border-line">
            <table className="w-full min-w-[560px] text-sm">
              <caption className="sr-only">Comparison of the Free, Pro and Pro+ plans</caption>
              <thead>
                <tr className="border-b border-line bg-white/[0.03]">
                  <th scope="col" className="px-4 py-4 text-left font-medium text-silver">
                    Feature
                  </th>
                  {PLANS.map((p) => (
                    <th key={p.id} scope="col" className="px-4 py-4 text-center font-semibold">
                      {p.name}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {ROWS.map((row) => (
                  <tr key={row.label} className="border-b border-line last:border-0">
                    <th scope="row" className="px-4 py-3.5 text-left font-normal text-white/90">
                      {row.label}
                    </th>
                    {PLANS.map((p) => (
                      <td key={p.id} className="px-4 py-3.5 text-center">
                        <CellValue value={row.values(p)} />
                      </td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
            </div>
          </Reveal>
          <p className="mt-4 text-center text-xs text-silver">
            Allowances refill on a rolling 24-hour basis. See the{" "}
            <a href={APP_LINKS.terms} className="underline underline-offset-4 hover:text-white">
              Terms
            </a>{" "}
            and{" "}
            <a href={APP_LINKS.refunds} className="underline underline-offset-4 hover:text-white">
              Refund Policy
            </a>
            .
          </p>
        </Container>
      </section>

      <section className="border-t border-line py-20 sm:py-24" aria-labelledby="pricing-faq-title">
        <Container className="max-w-3xl">
          <SectionHeading id="pricing-faq-title" eyebrow="Questions" title="Pricing FAQ" />
          <Reveal className="mt-10">
            <FAQSection items={PRICING_FAQ} />
          </Reveal>
        </Container>
      </section>
    </>
  );
}
