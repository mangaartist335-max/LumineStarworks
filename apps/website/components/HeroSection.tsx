import { ArrowRight, Download, MousePointerClick } from "lucide-react";
import { AnimatedBackground } from "@/components/AnimatedBackground";
import { ProductPreview } from "@/components/ProductPreview";
import { ButtonLink } from "@/components/ui/Button";
import { PLANS } from "@/config/pricing";
import { APP_LINKS, SITE } from "@/config/site";

/**
 * The opening experience. Entrance animations are pure CSS, so the hero is
 * readable before (and without) JavaScript and stays still with reduced motion.
 */
export function HeroSection() {
  const free = PLANS[0];
  return (
    <section className="relative isolate overflow-hidden" aria-labelledby="hero-title">
      <AnimatedBackground />
      <div className="relative mx-auto max-w-7xl px-4 pt-14 pb-20 sm:px-6 sm:pt-20">
        <div className="mx-auto max-w-4xl text-center">
          <p className="hero-rise inline-flex items-center gap-2 rounded-full border border-line-strong bg-white/[0.04] px-3.5 py-1.5 text-xs font-medium text-silver backdrop-blur [--d:0ms]">
            <span className="h-1.5 w-1.5 rounded-full bg-success shadow-[0_0_10px_2px_rgba(53,201,149,0.6)]" aria-hidden="true" />
            {SITE.tagline}
          </p>
          <h1
            id="hero-title"
            className="hero-rise mt-7 text-[2.6rem] leading-[1.02] font-semibold tracking-[-0.045em] text-balance sm:text-7xl lg:text-[5.4rem] [--d:80ms]"
          >
            <span className="text-brand-gradient">{SITE.headline}</span>
          </h1>
          <p className="hero-rise mx-auto mt-6 max-w-2xl text-base text-pretty text-silver sm:text-lg [--d:160ms]">
            Describe an app, website or game in your own words. BuildBrief turns it into a clear project blueprint, then builds an interactive
            prototype you can play, share and download. No coding required.
          </p>
          <div className="hero-rise mt-9 flex flex-col items-center justify-center gap-3 sm:flex-row [--d:240ms]">
            <ButtonLink href="/download" size="lg">
              <Download className="h-4 w-4" aria-hidden="true" />
              Download BuildBrief
            </ButtonLink>
            <ButtonLink href={APP_LINKS.home} variant="secondary" size="lg">
              Open Web App
              <ArrowRight className="h-4 w-4 transition-transform group-hover:translate-x-0.5" aria-hidden="true" />
            </ButtonLink>
            <ButtonLink href="#playground" variant="ghost" size="lg">
              <MousePointerClick className="h-4 w-4" aria-hidden="true" />
              Explore Interactive Demo
            </ButtonLink>
          </div>
          <p className="hero-rise mt-5 text-sm text-silver [--d:300ms]">
            Start free: {free.blueprintsPerDay} blueprints and {free.buildsPerDay} app builds a day. No card needed.
          </p>
        </div>
        <div className="hero-rise mt-16 [--d:380ms]">
          <ProductPreview />
        </div>
        <p className="mt-10 text-center font-mono text-[11px] tracking-[0.22em] text-silver uppercase">A {SITE.company} product</p>
      </div>
    </section>
  );
}
