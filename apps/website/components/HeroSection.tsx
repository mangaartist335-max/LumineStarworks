import { ArrowRight, Download, FileText, Lightbulb, MousePointerClick, Play } from "lucide-react";
import { AnimatedBackground } from "@/components/AnimatedBackground";
import { ProductPreview } from "@/components/ProductPreview";
import { TrackedButtonLink } from "@/components/TrackedLink";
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
            Create apps, websites and games in a workspace that turns your idea into a structured blueprint, then into an interactive prototype you
            can play, share and download. No coding required.
          </p>
          <div className="hero-rise mt-9 flex flex-col items-center justify-center gap-3 sm:flex-row [--d:240ms]">
            <TrackedButtonLink href="/download" size="lg" event="download_clicked" eventProps={{ source: "hero" }}>
              <Download className="h-4 w-4" aria-hidden="true" />
              Download BuildBrief
            </TrackedButtonLink>
            <TrackedButtonLink href={APP_LINKS.home} variant="secondary" size="lg" event="web_app_opened" eventProps={{ source: "hero" }}>
              Open Web App
              <ArrowRight className="h-4 w-4 transition-transform group-hover:translate-x-0.5" aria-hidden="true" />
            </TrackedButtonLink>
            <ButtonLink href="#playground" variant="ghost" size="lg">
              <MousePointerClick className="h-4 w-4" aria-hidden="true" />
              Experience BuildBrief
            </ButtonLink>
          </div>
          <p className="hero-rise mt-5 text-sm text-silver [--d:300ms]">
            Start free: {free.blueprintsPerDay} blueprints and {free.buildsPerDay} app builds a day. No card needed.
          </p>
        </div>
        <div className="hero-rise relative mt-16 [--d:380ms]">
          <ProductPreview />
          <JourneyCards />
        </div>
        <p className="mt-10 text-center font-mono text-[11px] tracking-[0.22em] text-silver uppercase">A {SITE.company} product</p>
      </div>
    </section>
  );
}

/** Idea → blueprint → app, floating beside the product on large screens. Decorative. */
function JourneyCards() {
  const cards = [
    { icon: Lightbulb, label: "Your idea", text: "“A shop for my candles”", position: "-left-6 top-[18%] xl:-left-16", delay: "0s" },
    { icon: FileText, label: "Blueprint", text: "Features · screens · build plan", position: "-right-6 top-[38%] xl:-right-16", delay: "-2s" },
    { icon: Play, label: "Playable app", text: "Ready to share and download", position: "-left-4 bottom-[12%] xl:-left-12", delay: "-4s" },
  ];
  return (
    <div aria-hidden="true" className="pointer-events-none absolute inset-0 hidden lg:block">
      {cards.map(({ icon: Icon, label, text, position, delay }) => (
        <div
          key={label}
          style={{ animationDelay: delay }}
          className={`glass glow-border absolute ${position} flex items-center gap-3 rounded-2xl px-4 py-3 shadow-2xl shadow-black/40 motion-safe:animate-[float-slow_9s_ease-in-out_infinite]`}
        >
          <span className="flex h-8 w-8 items-center justify-center rounded-xl bg-gradient-to-br from-electric to-violet">
            <Icon className="h-4 w-4 text-white" />
          </span>
          <span>
            <span className="block font-mono text-[10px] tracking-[0.18em] text-lavender uppercase">{label}</span>
            <span className="block text-sm text-white">{text}</span>
          </span>
        </div>
      ))}
    </div>
  );
}
