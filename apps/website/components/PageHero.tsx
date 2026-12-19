import type { ReactNode } from "react";
import { AnimatedBackground } from "@/components/AnimatedBackground";
import { Eyebrow } from "@/components/ui/Section";

/** The opening band of inner pages: eyebrow, a large h1 and a short description. */
export function PageHero({ eyebrow, title, description, children }: { eyebrow: string; title: ReactNode; description?: ReactNode; children?: ReactNode }) {
  return (
    <section className="relative isolate overflow-hidden border-b border-line">
      <AnimatedBackground className="opacity-70" />
      <div className="relative mx-auto max-w-4xl px-4 pt-16 pb-16 text-center sm:px-6 sm:pt-24 sm:pb-20">
        <Eyebrow className="hero-rise">{eyebrow}</Eyebrow>
        <h1 className="hero-rise mt-5 text-4xl font-semibold tracking-[-0.04em] text-balance sm:text-6xl [--d:80ms]">
          <span className="text-brand-gradient">{title}</span>
        </h1>
        {description ? <p className="hero-rise mx-auto mt-5 max-w-2xl text-base text-pretty text-silver sm:text-lg [--d:160ms]">{description}</p> : null}
        {children ? <div className="hero-rise mt-8 [--d:240ms]">{children}</div> : null}
      </div>
    </section>
  );
}
