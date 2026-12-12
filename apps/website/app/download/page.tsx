import { ChevronDown, ShieldCheck } from "lucide-react";
import type { Metadata } from "next";
import { DownloadCenter } from "@/components/DownloadCenter";
import { PageHero } from "@/components/PageHero";
import { Container } from "@/components/ui/Section";
import { getPlatforms } from "@/config/platforms";
import { APP_URL, SITE } from "@/config/site";

export const metadata: Metadata = {
  title: "Download",
  description: "Get BuildBrief on Windows, Mac, Android, iPhone and iPad, or use it right away in your browser.",
  alternates: { canonical: "/download" },
};

// Planned stages for the future Windows installer (see HANDOFF.md). Shown
// clearly as planned; nothing here claims an installer exists.
const PLANNED_INSTALL_STEPS = [
  "Welcome to BuildBrief",
  "License agreement",
  "Choose where to install",
  "Shortcut preferences",
  "Installing BuildBrief",
  "Installation complete",
  "Launch BuildBrief and sign in",
];

export default function DownloadPage() {
  const platforms = getPlatforms();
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
          <DownloadCenter platforms={platforms} appUrl={APP_URL} supportEmail={SITE.supportEmail} />

          {!windows?.release ? (
            <details className="group mx-auto mt-8 max-w-3xl rounded-2xl border border-line bg-surface/60 px-5">
              <summary className="flex items-center justify-between gap-4 py-4 text-sm font-medium">
                How installing on Windows will work once the desktop app is released
                <ChevronDown className="h-4 w-4 shrink-0 text-silver transition-transform group-open:rotate-180" aria-hidden="true" />
              </summary>
              <div className="pb-5 text-sm text-silver">
                <p>The planned BuildBrief setup wizard, branded by {SITE.company}, will take you through:</p>
                <ol className="mt-3 grid gap-2 sm:grid-cols-2">
                  {PLANNED_INSTALL_STEPS.map((step, i) => (
                    <li key={step} className="flex items-center gap-3 rounded-xl bg-white/[0.03] px-3 py-2 text-white/90">
                      <span className="flex h-5 w-5 items-center justify-center rounded-full bg-white/10 text-[10px]">{i + 1}</span>
                      {step}
                    </li>
                  ))}
                </ol>
                <p className="mt-3">This describes a planned release. Until it&apos;s published here, use BuildBrief in Edge or Chrome and select Install app.</p>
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
