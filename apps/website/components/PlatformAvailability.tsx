import { ArrowRight, Globe, Laptop, Monitor, Smartphone, Tablet } from "lucide-react";
import Link from "next/link";
import { Stagger } from "@/components/motion/Reveal";
import { getPlatforms, type PlatformEntry } from "@/config/platforms";
import { cn } from "@/lib/cn";

const ICONS = { windows: Monitor, macos: Laptop, web: Globe, android: Smartphone, ios: Tablet } as const;

export function statusLabel(entry: PlatformEntry): { text: string; tone: "ok" | "soon" | "web" } {
  if (entry.id === "web") return { text: "Available now", tone: "ok" };
  if (entry.release) return { text: "Download available", tone: "ok" };
  if (entry.nativeStatus === "coming-soon") return { text: "Web app now · native app coming", tone: "soon" };
  return { text: "Web app", tone: "web" };
}

export const TONE_CLASSES = {
  ok: "bg-success/15 text-success",
  soon: "bg-warning/15 text-warning",
  web: "bg-electric/15 text-[#a9bbff]",
} as const;

/** Where BuildBrief works today. Only the web app (and any validated installer) is advertised as available. */
export async function PlatformAvailability() {
  const platforms = await getPlatforms();
  return (
    <Stagger className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
      {platforms.map((entry) => {
        const Icon = ICONS[entry.id];
        const status = statusLabel(entry);
        return (
          <Link
            key={entry.id}
            href={`/download?platform=${entry.id}`}
            className="group flex h-full flex-col rounded-2xl border border-line bg-surface p-5 transition-colors hover:border-line-strong hover:bg-surface-2"
          >
            <Icon className="h-6 w-6 text-lavender" aria-hidden="true" />
            <h3 className="mt-4 font-semibold">{entry.label}</h3>
            <span className={cn("mt-2 inline-flex w-fit rounded-full px-2.5 py-0.5 text-[11px] font-medium", TONE_CLASSES[status.tone])}>{status.text}</span>
            <p className="mt-3 flex-1 text-sm text-silver">{entry.summary}</p>
            <span className="mt-4 inline-flex items-center gap-1 text-sm text-white">
              Get started
              <ArrowRight className="h-3.5 w-3.5 transition-transform motion-safe:group-hover:translate-x-0.5" aria-hidden="true" />
            </span>
          </Link>
        );
      })}
    </Stagger>
  );
}
