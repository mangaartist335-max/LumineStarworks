import { Download, FileCode2, FileText, Gamepad2, ListChecks, Monitor, ShieldCheck, Smartphone, Volume2, Wand2 } from "lucide-react";
import Image from "next/image";
import type { ReactNode } from "react";
import { FixItDemo } from "@/components/FixItDemo";
import { Reveal, Stagger } from "@/components/motion/Reveal";
import { cn } from "@/lib/cn";

function Card({ children, className }: { children: ReactNode; className?: string }) {
  return (
    <div
      className={cn(
        "glow-border group relative overflow-hidden rounded-3xl bg-gradient-to-b from-surface-2 to-navy p-6 transition-transform duration-500 motion-safe:hover:-translate-y-1",
        className,
      )}
    >
      {children}
    </div>
  );
}

function CardTitle({ icon, title, children }: { icon: ReactNode; title: string; children: ReactNode }) {
  return (
    <div className="relative">
      <span className="flex h-9 w-9 items-center justify-center rounded-xl bg-white/[0.06] text-lavender">{icon}</span>
      <h3 className="mt-4 text-lg font-semibold tracking-tight">{title}</h3>
      <p className="mt-1.5 max-w-md text-sm text-silver">{children}</p>
    </div>
  );
}

/** Homepage feature bento: verified BuildBrief capabilities with real screens or faithful demonstrations. */
export function FeatureShowcase() {
  return (
    <Stagger className="grid gap-4 md:grid-cols-6">
      <Card className="md:col-span-4">
        <CardTitle icon={<ListChecks className="h-4.5 w-4.5" aria-hidden="true" />} title="A clear blueprint for every idea">
          Main features with priorities, screens, the user flow, a tech stack and a two-day build checklist. Edit anything you like.
        </CardTitle>
        <div className="relative mt-6 -mr-6 -mb-6 overflow-hidden rounded-tl-2xl border-t border-l border-line">
          <Image
            src="/screens/desktop-sample-blueprint.webp"
            alt="BuildBrief's sample blueprint page listing a project overview, goal, audience and features."
            width={1600}
            height={900}
            sizes="(min-width: 768px) 640px, 100vw"
            className="w-full transition-transform duration-700 motion-safe:group-hover:scale-[1.02]"
          />
        </div>
      </Card>

      <Card className="md:col-span-2">
        <CardTitle icon={<Smartphone className="h-4.5 w-4.5" aria-hidden="true" />} title="On your phone, too">
          Use BuildBrief in your phone&apos;s browser today. The BuildBrief phone app shown here is being prepared for app stores.
        </CardTitle>
        <div className="relative mx-auto mt-6 w-44 -mb-14 rounded-[1.8rem] border-[5px] border-[#1c1f2e] shadow-2xl">
          <Image
            src="/screens/phone-home.webp"
            alt="The BuildBrief phone app's home screen with recent projects."
            width={540}
            height={960}
            sizes="176px"
            className="rounded-[1.4rem]"
          />
        </div>
      </Card>

      <Card className="md:col-span-3">
        <CardTitle icon={<Gamepad2 className="h-4.5 w-4.5" aria-hidden="true" />} title="Play it right away">
          One click on Build App turns your plan into a working prototype with sound, playable in your browser at phone or desktop size.
        </CardTitle>
        <div className="relative mt-6 overflow-hidden rounded-2xl border border-line">
          <Image
            src="/screens/desktop-play-your-app.webp"
            alt="A built Bubble Pop game playing inside BuildBrief's app player."
            width={1600}
            height={900}
            sizes="(min-width: 768px) 480px, 100vw"
            className="w-full"
          />
          <div className="absolute right-3 bottom-3 flex gap-1.5 rounded-full bg-black/60 p-1 backdrop-blur" aria-hidden="true">
            <span className="flex h-7 w-8 items-center justify-center rounded-full bg-white/15">
              <Smartphone className="h-3.5 w-3.5" />
            </span>
            <span className="flex h-7 w-8 items-center justify-center rounded-full">
              <Monitor className="h-3.5 w-3.5" />
            </span>
            <span className="flex h-7 w-8 items-center justify-center rounded-full">
              <Volume2 className="h-3.5 w-3.5" />
            </span>
          </div>
        </div>
      </Card>

      <Card className="md:col-span-3">
        <CardTitle icon={<Wand2 className="h-4.5 w-4.5" aria-hidden="true" />} title="Fix it for me">
          Automatic checks catch common errors while your app is built. If something still breaks, BuildBrief can repair it in about a minute.
        </CardTitle>
        <FixItDemo />
      </Card>

      <Card className="md:col-span-2">
        <CardTitle icon={<Download className="h-4.5 w-4.5" aria-hidden="true" />} title="Take it with you">
          Download your app as a single file and export the plan.
        </CardTitle>
        <ul className="mt-6 space-y-2" aria-label="Files you can download">
          {[
            { name: "bubble-pop.html", note: "The app", icon: Gamepad2 },
            { name: "bubble-pop-buildbrief.md", note: "The blueprint", icon: FileText },
            { name: "CLAUDE.md · AGENTS.md", note: "For AI coding tools", icon: FileCode2 },
          ].map(({ name, note, icon: Icon }) => (
            <li key={name} className="flex items-center gap-3 rounded-xl border border-line bg-midnight/50 px-3 py-2.5">
              <Icon className="h-4 w-4 text-lavender" aria-hidden="true" />
              <span className="min-w-0 flex-1 truncate font-mono text-xs">{name}</span>
              <span className="text-xs text-silver">{note}</span>
            </li>
          ))}
        </ul>
      </Card>

      <Card className="md:col-span-4">
        <div className="grid items-center gap-6 sm:grid-cols-[1fr_auto]">
          <CardTitle icon={<ShieldCheck className="h-4.5 w-4.5" aria-hidden="true" />} title="Private, honest and yours">
            Projects stay private to your account. Ideas are sent to Anthropic&apos;s Claude only to generate your results and aren&apos;t used to train
            its models. Download or delete everything any time.
          </CardTitle>
          <Reveal className="hidden sm:block" delay={0.1}>
            <div className="flex h-28 w-28 items-center justify-center rounded-full bg-[radial-gradient(closest-side,rgba(53,201,149,0.25),transparent)]">
              <ShieldCheck className="h-12 w-12 text-success" aria-hidden="true" />
            </div>
          </Reveal>
        </div>
      </Card>
    </Stagger>
  );
}
