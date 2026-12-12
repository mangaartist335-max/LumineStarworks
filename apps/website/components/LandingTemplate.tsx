import { ArrowRight, Check, Download } from "lucide-react";
import Image from "next/image";
import Link from "next/link";
import { AnimatedBackground } from "@/components/AnimatedBackground";
import { AppPlayer } from "@/components/AppPlayer";
import { FAQSection } from "@/components/FAQSection";
import { FinalCTA } from "@/components/FinalCTA";
import { LandingTracker } from "@/components/LandingTracker";
import { TrackedButtonLink } from "@/components/TrackedLink";
import { WorkflowSection } from "@/components/WorkflowSection";
import { Reveal, Stagger } from "@/components/motion/Reveal";
import { Container, Eyebrow, SectionHeading } from "@/components/ui/Section";
import { SHOWCASE } from "@/config/examples";
import type { LandingPage } from "@/config/landing";
import { PLANS, formatPrice } from "@/config/pricing";
import { APP_LINKS } from "@/config/site";

/** Shared layout for the audience landing pages in config/landing.ts. */
export function LandingTemplate({ page }: { page: LandingPage }) {
  const featured = SHOWCASE.find((e) => e.id === page.featuredExample)!;
  const more = page.moreExamples.map((id) => SHOWCASE.find((e) => e.id === id)!).filter(Boolean);
  const free = PLANS[0];

  return (
    <>
      <LandingTracker page={page.slug} />
      <section className="relative isolate overflow-hidden" aria-labelledby="landing-title">
        <AnimatedBackground interactive={false} />
        <Container className="relative pt-16 pb-14 text-center sm:pt-24">
          <Eyebrow className="hero-rise [--d:0ms]">{page.eyebrow}</Eyebrow>
          <h1
            id="landing-title"
            className="hero-rise mx-auto mt-5 max-w-4xl text-4xl leading-[1.05] font-semibold tracking-[-0.04em] text-balance sm:text-6xl [--d:80ms]"
          >
            <span className="text-brand-gradient">{page.headline}</span>
          </h1>
          <p className="hero-rise mx-auto mt-6 max-w-2xl text-base text-pretty text-silver sm:text-lg [--d:160ms]">{page.lead}</p>
          <div className="hero-rise mt-9 flex flex-col items-center justify-center gap-3 sm:flex-row [--d:240ms]">
            <TrackedButtonLink href={APP_LINKS.signUp} size="lg" event="web_app_opened" eventProps={{ source: page.slug }}>
              Start free in your browser
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </TrackedButtonLink>
            <TrackedButtonLink href="/download" variant="secondary" size="lg" event="download_clicked" eventProps={{ source: page.slug }}>
              <Download className="h-4 w-4" aria-hidden="true" />
              Download BuildBrief
            </TrackedButtonLink>
          </div>
          <p className="hero-rise mt-5 text-sm text-silver [--d:300ms]">
            Free plan: {free.blueprintsPerDay} blueprints and {free.buildsPerDay} app builds a day. No card needed.
          </p>
        </Container>
      </section>

      <section className="pb-20" aria-labelledby="landing-demo">
        <Container>
          <Reveal>
            <h2 id="landing-demo" className="sr-only">
              Try an example
            </h2>
            <AppPlayer
              src={featured.sample}
              title={`${featured.name}: ${featured.kind}`}
              initialDevice={"phoneFirst" in featured && featured.phoneFirst ? "phone" : "desktop"}
              height={520}
              className="shadow-[0_40px_120px_-40px_rgba(116,68,227,0.55)]"
            />
            <p className="mt-3 text-center text-sm text-silver">
              A prebuilt example of what BuildBrief makes from a description like: “{featured.prompt}”
            </p>
          </Reveal>
        </Container>
      </section>

      <section className="py-20" aria-labelledby="use-cases">
        <Container>
          <SectionHeading id="use-cases" eyebrow="What people make" title="Made for ideas like yours" />
          <Stagger className="mt-12 grid gap-4 md:grid-cols-3">
            {page.useCases.map((item) => (
              <div key={item.title} className="rounded-2xl border border-line bg-surface p-6">
                <h3 className="text-lg font-semibold">{item.title}</h3>
                <p className="mt-2 text-sm text-silver">{item.body}</p>
              </div>
            ))}
          </Stagger>
          {more.length ? (
            <ul className="mt-10 grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
              {more.map((item) => (
                <li key={item.id} className="overflow-hidden rounded-2xl border border-line bg-surface">
                  <div className="relative aspect-[3/2] bg-navy">
                    <Image src={item.image} alt={`Screenshot of the ${item.name} example`} fill sizes="(min-width: 1024px) 400px, 100vw" className="object-cover object-top" />
                    <span className="absolute top-2 left-2 rounded-full bg-black/65 px-2.5 py-1 text-[11px] text-white">Illustrative example</span>
                  </div>
                  <div className="p-4">
                    <p className="text-xs text-lavender">{item.kind}</p>
                    <p className="mt-1 font-semibold">
                      <span aria-hidden="true">{item.emoji}</span> {item.name}
                    </p>
                  </div>
                </li>
              ))}
            </ul>
          ) : null}
          <p className="mt-6 text-center text-sm">
            <Link href="/showcase" className="text-white underline underline-offset-4">
              See every example in the showcase
            </Link>
          </p>
        </Container>
      </section>

      <section className="py-20" aria-labelledby="benefits">
        <Container>
          <SectionHeading id="benefits" eyebrow="Why BuildBrief" title="From a sentence to something real" />
          <Stagger className="mt-12 grid gap-4 md:grid-cols-3">
            {page.benefits.map((item) => (
              <div key={item.title} className="rounded-2xl border border-line bg-white/[0.02] p-6">
                <Check className="h-5 w-5 text-success" aria-hidden="true" />
                <h3 className="mt-3 font-semibold">{item.title}</h3>
                <p className="mt-2 text-sm text-silver">{item.body}</p>
              </div>
            ))}
          </Stagger>
        </Container>
      </section>

      <WorkflowSection />

      <section className="py-20" aria-labelledby="landing-pricing">
        <Container>
          <SectionHeading id="landing-pricing" eyebrow="Pricing" title="Start free. Upgrade when you need more." />
          <div className="mx-auto mt-10 grid max-w-4xl gap-4 sm:grid-cols-3">
            {PLANS.map((plan) => (
              <div key={plan.id} className="rounded-2xl border border-line bg-surface p-5 text-center">
                <p className="font-semibold">{plan.name}</p>
                <p className="mt-2 text-3xl font-semibold">
                  {formatPrice(plan.priceMonthly)}
                  <span className="text-sm font-normal text-silver"> / month</span>
                </p>
                <p className="mt-2 text-sm text-silver">
                  {plan.blueprintsPerDay} blueprints · {plan.buildsPerDay} app builds a day
                </p>
              </div>
            ))}
          </div>
          <p className="mt-6 text-center text-sm">
            <Link href="/pricing" className="text-white underline underline-offset-4">
              Compare plans
            </Link>
          </p>
        </Container>
      </section>

      <section className="py-20" aria-labelledby="landing-faq">
        <Container className="max-w-3xl">
          <SectionHeading id="landing-faq" eyebrow="Questions" title="Good to know" />
          <div className="mt-10">
            <FAQSection items={page.faq} />
          </div>
        </Container>
      </section>

      <FinalCTA />
    </>
  );
}
