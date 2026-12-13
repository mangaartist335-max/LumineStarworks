import type { Metadata } from "next";
import { PageHero } from "@/components/PageHero";
import { Reveal } from "@/components/motion/Reveal";
import { Container } from "@/components/ui/Section";
import { CHANGELOG } from "@/config/changelog";
import { cn } from "@/lib/cn";

export const metadata: Metadata = {
  title: "Changelog",
  description: "What's new in BuildBrief: new features, improvements and fixes.",
  alternates: { canonical: "/changelog" },
};

const TAG_STYLES = {
  New: "bg-violet/15 text-lavender",
  Improved: "bg-electric/15 text-[#a9bbff]",
  Fixed: "bg-success/15 text-success",
  Security: "bg-warning/15 text-warning",
} as const;

function formatDate(iso: string) {
  return new Date(`${iso}T00:00:00Z`).toLocaleDateString("en-US", { year: "numeric", month: "long", day: "numeric", timeZone: "UTC" });
}

export default function ChangelogPage() {
  return (
    <>
      <PageHero eyebrow="Changelog" title="What's new in BuildBrief" description="Every notable change to BuildBrief, newest first." />
      <section className="py-14 sm:py-20" aria-label="Release notes">
        <Container className="max-w-3xl">
          <ol className="relative space-y-12 border-l border-line pl-6 sm:pl-10">
            {CHANGELOG.map((entry) => (
              <li key={entry.date + entry.title} className="relative">
                <span
                  className="absolute top-1.5 -left-[29px] h-2.5 w-2.5 rounded-full bg-gradient-to-br from-electric to-violet ring-4 ring-midnight sm:-left-[45px]"
                  aria-hidden="true"
                />
                <Reveal>
                  <p className="flex flex-wrap items-center gap-3 text-sm text-silver">
                    <time dateTime={entry.date}>{formatDate(entry.date)}</time>
                    <span className={cn("rounded-full px-2.5 py-0.5 text-xs font-medium", TAG_STYLES[entry.tag])}>{entry.tag}</span>
                  </p>
                  <h2 className="mt-2 text-xl font-semibold tracking-tight">{entry.title}</h2>
                  <ul className="mt-3 list-disc space-y-1.5 pl-5 text-[15px] text-silver marker:text-lavender">
                    {entry.items.map((item) => (
                      <li key={item}>{item}</li>
                    ))}
                  </ul>
                </Reveal>
              </li>
            ))}
          </ol>
        </Container>
      </section>
    </>
  );
}
