import { ArrowRight, Download } from "lucide-react";
import { AnimatedBackground } from "@/components/AnimatedBackground";
import { LogoMark } from "@/components/Logo";
import { Reveal } from "@/components/motion/Reveal";
import { ButtonLink } from "@/components/ui/Button";
import { APP_LINKS } from "@/config/site";

/** The cinematic closing section with download and start-free actions. */
export function FinalCTA({ title = "Your next idea deserves to exist." }: { title?: string }) {
  return (
    <section className="relative isolate overflow-hidden border-t border-line" aria-labelledby="final-cta-title">
      <AnimatedBackground interactive={false} className="[transform:scaleY(-1)]" />
      <Reveal className="relative mx-auto flex max-w-3xl flex-col items-center px-4 py-28 text-center sm:px-6 sm:py-36">
        <div className="relative">
          <span className="animate-glow absolute inset-0 -z-10 rounded-3xl bg-violet/60 blur-2xl" aria-hidden="true" />
          <LogoMark className="h-16 w-16" />
        </div>
        <h2 id="final-cta-title" className="mt-8 text-4xl font-semibold tracking-[-0.035em] text-balance sm:text-6xl">
          <span className="text-brand-gradient">{title}</span>
        </h2>
        <p className="mt-5 max-w-xl text-silver sm:text-lg">Describe it, and you could be playing a prototype in a few minutes.</p>
        <div className="mt-9 flex flex-col gap-3 sm:flex-row">
          <ButtonLink href="/download" size="lg">
            <Download className="h-4 w-4" aria-hidden="true" />
            Download BuildBrief
          </ButtonLink>
          <ButtonLink href={APP_LINKS.signUp} variant="light" size="lg">
            Start free in your browser
            <ArrowRight className="h-4 w-4" aria-hidden="true" />
          </ButtonLink>
        </div>
      </Reveal>
    </section>
  );
}
