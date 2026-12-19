import { ArrowLeft } from "lucide-react";
import { AnimatedBackground } from "@/components/AnimatedBackground";
import { ButtonLink } from "@/components/ui/Button";
import { APP_LINKS } from "@/config/site";

export default function NotFound() {
  return (
    <section className="relative isolate overflow-hidden">
      <AnimatedBackground interactive={false} />
      <div className="relative mx-auto flex min-h-[70vh] max-w-xl flex-col items-center justify-center px-4 py-24 text-center">
        <p className="font-mono text-sm tracking-[0.2em] text-lavender">404</p>
        <h1 className="mt-4 text-4xl font-semibold tracking-tight sm:text-5xl">This page isn&apos;t here.</h1>
        <p className="mt-4 text-silver">The link may be old, or the page may have moved.</p>
        <div className="mt-8 flex flex-col gap-3 sm:flex-row">
          <ButtonLink href="/" size="lg">
            <ArrowLeft className="h-4 w-4" aria-hidden="true" />
            Back to the homepage
          </ButtonLink>
          <ButtonLink href={APP_LINKS.home} variant="secondary" size="lg">
            Open BuildBrief
          </ButtonLink>
        </div>
      </div>
    </section>
  );
}
