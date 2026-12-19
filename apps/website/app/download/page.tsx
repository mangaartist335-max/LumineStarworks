import { ArrowRight, ChevronDown, ShieldCheck, Zap } from "lucide-react";
import type { Metadata } from "next";
import Image from "next/image";
import { DownloadCenter } from "@/components/DownloadCenter";
import { PageHero } from "@/components/PageHero";
import { buttonClasses } from "@/components/ui/Button";
import { Container } from "@/components/ui/Section";
import { getPlatforms } from "@/config/platforms";
import { APP_URL, SITE } from "@/config/site";

export const metadata: Metadata = {
  title: "Download",
  description: "Get BuildBrief on Windows, Mac, Android, iPhone and iPad, or use it right away in your browser.",
  alternates: { canonical: "/download" },
};

// The screens of the BuildBrief setup wizard (apps/desktop/installer). Shown
// as what to expect; nothing here claims an installer is published.
const PLANNED_INSTALL_STEPS = [
  "Welcome to BuildBrief",
  "Terms of Service",
  "Choose where to install",
  "Choose your shortcuts",
  "Ready to install",
  "Installing BuildBrief",
  "BuildBrief is ready",
];

export default async function DownloadPage() {
  const platforms = await getPlatforms();
  const windows = platforms.find((p) => p.id === "windows");

  return (
    <>
      <PageHero
        eyebrow="Download center"
        title="Get BuildBrief"
        description="Your next creation starts here. BuildBrief works in your browser on every device, and you can install it like an app on your computer or phone."
      />
      <section className="py-14 sm:py-20" aria-label="Downloads">
        <Container>
          <div className="glass glow-border mx-auto mb-8 flex max-w-3xl flex-col items-start gap-4 rounded-3xl p-5 sm:flex-row sm:items-center sm:p-6" data-testid="one-click-install">
            <span className="flex h-11 w-11 shrink-0 items-center justify-center rounded-2xl bg-gradient-to-br from-electric to-violet">
              <Zap className="h-5 w-5 text-white" aria-hidden="true" />
            </span>
            <div className="flex-1">
              <h2 className="text-lg font-semibold">Fastest: install in one click</h2>
              <p className="mt-1 text-sm text-silver">
                Works on Windows, Mac, Android, iPhone and iPad. No installer file and no security warnings. BuildBrief gets its own icon and window.
              </p>
            </div>
            <a href={`${APP_URL}/install`} className={buttonClasses({ size: "md" })}>
              Install BuildBrief
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </a>
          </div>

          <DownloadCenter platforms={platforms} appUrl={APP_URL} supportEmail={SITE.supportEmail} />

          {!windows?.release ? (
            <details className="group mx-auto mt-8 max-w-3xl rounded-2xl border border-line bg-surface/60 px-5">
              <summary className="flex items-center justify-between gap-4 py-4 text-sm font-medium">
                How installing on Windows will work once the desktop app is released
                <ChevronDown className="h-4 w-4 shrink-0 text-silver transition-transform group-open:rotate-180" aria-hidden="true" />
              </summary>
              <div className="pb-5 text-sm text-silver">
                <p>The BuildBrief setup wizard, by {SITE.company}, takes you through:</p>
                <ol className="mt-3 grid gap-2 sm:grid-cols-2">
                  {PLANNED_INSTALL_STEPS.map((step, i) => (
                    <li key={step} className="flex items-center gap-3 rounded-xl bg-white/[0.03] px-3 py-2 text-white/90">
                      <span className="flex h-5 w-5 items-center justify-center rounded-full bg-white/10 text-[10px]">{i + 1}</span>
                      {step}
                    </li>
                  ))}
                </ol>
                <div className="mt-4 grid gap-3 sm:grid-cols-2">
                  {[
                    ["/install/wizard-1-welcome.webp", "The setup wizard's welcome screen"],
                    ["/install/wizard-5-ready.webp", "The Ready to install summary screen"],
                  ].map(([src, alt]) => (
                    <Image key={src} src={src} alt={alt} width={497} height={333} className="w-full rounded-xl border border-line" sizes="(min-width: 640px) 360px, 100vw" />
                  ))}
                </div>
                <p className="mt-3">Screens from the BuildBrief setup wizard, which is ready for testing. This describes an upcoming release. Until it&apos;s published here, use BuildBrief in Edge or Chrome and select Install app.</p>
              </div>
            </details>
          ) : null}

          <div className="mx-auto mt-8 flex max-w-3xl gap-3 rounded-2xl border border-line bg-white/[0.02] p-4 text-sm text-silver">
            <ShieldCheck className="mt-0.5 h-5 w-5 shrink-0 text-success" aria-hidden="true" />
            <p>
              Only download BuildBrief from this page. Every installer listed here shows its version, size and SHA-256 checksum so you can check the
              file is genuine. Your account and projects are the same on every platform.
            </p>
          </div>
        </Container>
      </section>
    </>
  );
}
