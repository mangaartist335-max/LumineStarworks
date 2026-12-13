"use client";

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { ArrowLeft, ArrowRight, Check, ChevronDown, ClipboardCopy, Info, Play, RotateCcw, Sparkles, Wand2 } from "lucide-react";
import { useEffect, useId, useRef, useState } from "react";
import { AppPlayer } from "@/components/AppPlayer";
import { buttonClasses } from "@/components/ui/Button";
import { APP_LINKS } from "@/config/site";
import { EXAMPLES, type Example } from "@/config/examples";
import { track } from "@/lib/analytics";
import { cn } from "@/lib/cn";

type Stage = 1 | 2 | 3;

const STAGES: { id: Stage; label: string; hint: string }[] = [
  { id: 1, label: "Describe", hint: "Pick or edit an idea" },
  { id: 2, label: "Plan", hint: "See its blueprint" },
  { id: 3, label: "Play", hint: "Try the app" },
];

const PRIORITY_STYLES: Record<string, string> = {
  High: "bg-electric/15 text-[#a9bbff]",
  Medium: "bg-violet/15 text-lavender",
  Low: "bg-white/10 text-silver",
};

/**
 * The public Describe → Plan → Play demo. It only ever shows prebuilt
 * examples: nothing typed here is sent anywhere, and the page says so.
 */
export function InteractivePlayground({ headingLevel = "h3" }: { headingLevel?: "h2" | "h3" }) {
  const [stage, setStage] = useState<Stage>(1);
  const [reached, setReached] = useState<Stage>(1);
  const [exampleId, setExampleId] = useState(EXAMPLES[0].id);
  const [drafts, setDrafts] = useState<Record<string, string>>(() => Object.fromEntries(EXAMPLES.map((e) => [e.id, e.prompt])));
  const [planning, setPlanning] = useState(false);
  const [edited, setEdited] = useState(false);
  const reduce = useReducedMotion();
  const panelRef = useRef<HTMLDivElement>(null);
  const rootRef = useRef<HTMLDivElement>(null);
  const ideaId = useId();
  const Heading = headingLevel;

  const example = EXAMPLES.find((e) => e.id === exampleId) ?? EXAMPLES[0];
  const draft = drafts[example.id] ?? example.prompt;

  const go = (next: Stage) => {
    setStage(next);
    if (next === 3) track("demo_completed", { example: example.id });
    setReached((r) => (next > r ? next : r));
    requestAnimationFrame(() => {
      const panel = rootRef.current;
      panelRef.current?.focus({ preventScroll: true });
      if (!panel) return;
      // Keep the new step in view (the demo is taller than many screens).
      const top = panel.getBoundingClientRect().top;
      if (top < 0 || top > window.innerHeight * 0.5) {
        panel.scrollIntoView({ block: "start", behavior: reduce ? "auto" : "smooth" });
      }
    });
  };

  const generate = () => {
    track("playground_opened", { source: typeof window === "undefined" ? "" : window.location.pathname });
    setEdited(draft.trim() !== example.prompt.trim());
    setPlanning(true);
    go(2);
  };

  useEffect(() => {
    if (!planning) return;
    const timer = window.setTimeout(() => setPlanning(false), reduce ? 0 : 1100);
    return () => window.clearTimeout(timer);
  }, [planning, reduce]);

  const choose = (next: Example) => {
    track("example_selected", { example: next.id });
    setExampleId(next.id);
    setStage(1);
    setReached(1);
  };

  const restart = () => {
    setDrafts(Object.fromEntries(EXAMPLES.map((e) => [e.id, e.prompt])));
    setEdited(false);
    go(1);
    setReached(1);
  };

  return (
    <div ref={rootRef} className="glass glow-border scroll-mt-24 overflow-hidden rounded-3xl shadow-[0_40px_120px_-40px_rgba(116,68,227,0.55)]">
      {/* Stepper */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-b border-line px-4 py-3 sm:px-6">
        <nav aria-label="Demo steps">
          <ol className="flex items-center gap-1 sm:gap-2">
            {STAGES.map((s, i) => {
              const current = stage === s.id;
              const enabled = s.id <= reached && !(s.id > 1 && planning);
              return (
                <li key={s.id} className="flex items-center gap-1 sm:gap-2">
                  {i > 0 ? <span className={cn("h-px w-4 sm:w-8", s.id <= reached ? "bg-lavender/60" : "bg-white/10")} aria-hidden="true" /> : null}
                  <button
                    type="button"
                    onClick={() => enabled && go(s.id)}
                    disabled={!enabled}
                    aria-current={current ? "step" : undefined}
                    className={cn(
                      "flex items-center gap-2 rounded-full px-2.5 py-1.5 text-sm transition-colors sm:px-3",
                      current ? "bg-white/[0.09] text-white" : enabled ? "text-silver hover:text-white" : "cursor-not-allowed text-white/35",
                    )}
                  >
                    <span
                      className={cn(
                        "flex h-5 w-5 items-center justify-center rounded-full text-[11px] font-semibold",
                        current ? "bg-gradient-to-br from-electric-strong to-violet-strong text-white" : s.id < reached || (s.id <= reached && !current) ? "bg-success/20 text-success" : "bg-white/10",
                      )}
                    >
                      {s.id < reached && !current ? <Check className="h-3 w-3" aria-hidden="true" /> : s.id}
                    </span>
                    {s.label}
                  </button>
                </li>
              );
            })}
          </ol>
        </nav>
        <button type="button" onClick={restart} className={buttonClasses({ variant: "ghost", size: "sm", className: "gap-1.5" })}>
          <RotateCcw className="h-3.5 w-3.5" aria-hidden="true" />
          Restart demo
        </button>
      </div>

      <div ref={panelRef} tabIndex={-1} className="outline-none" aria-live="polite">
        <AnimatePresence mode="wait" initial={false}>
          {stage === 1 ? (
            <motion.div
              key="describe"
              initial={reduce ? { opacity: 0 } : { opacity: 0, x: -16 }}
              animate={{ opacity: 1, x: 0 }}
              exit={reduce ? { opacity: 0 } : { opacity: 0, x: -16 }}
              transition={{ duration: 0.25 }}
              className="grid gap-6 p-4 sm:p-6 lg:grid-cols-[1.1fr_1fr]"
            >
              <div>
                <Heading className="text-lg font-semibold">1. Describe your idea</Heading>
                <p className="mt-1 text-sm text-silver">Choose an example to start from. You can edit the words too.</p>
                <div className="mt-4 grid grid-cols-2 gap-2 sm:grid-cols-3" role="group" aria-label="Example ideas">
                  {EXAMPLES.map((e) => {
                    const selected = e.id === example.id;
                    return (
                      <button
                        key={e.id}
                        type="button"
                        aria-pressed={selected}
                        onClick={() => choose(e)}
                        className={cn(
                          "group rounded-2xl border p-3 text-left transition-[border-color,background-color,transform] motion-safe:hover:-translate-y-0.5",
                          selected ? "border-lavender/60 bg-violet/10" : "border-line bg-white/[0.03] hover:border-line-strong hover:bg-white/[0.05]",
                        )}
                      >
                        <span className="text-xl" aria-hidden="true">
                          {e.emoji}
                        </span>
                        <span className="mt-2 block text-sm font-medium">{e.kind}</span>
                        <span className="block text-xs text-silver">{e.name}</span>
                      </button>
                    );
                  })}
                </div>
              </div>
              <div className="flex flex-col">
                <label htmlFor={ideaId} className="text-sm font-medium">
                  Your idea
                </label>
                <div className="mt-2 flex flex-1 flex-col rounded-2xl border border-line-strong bg-midnight/60 p-3 focus-within:border-lavender/60">
                  <textarea
                    id={ideaId}
                    value={draft}
                    onChange={(event) => setDrafts((d) => ({ ...d, [example.id]: event.target.value }))}
                    rows={6}
                    maxLength={600}
                    className="min-h-36 flex-1 resize-none bg-transparent text-[15px] leading-relaxed text-white placeholder:text-silver focus:outline-none"
                  />
                  <div className="mt-3 flex flex-wrap items-center justify-between gap-3">
                    <p className="flex items-center gap-1.5 text-xs text-silver">
                      <Info className="h-3.5 w-3.5 shrink-0" aria-hidden="true" />
                      Demo only: nothing you type leaves this page.
                    </p>
                    <button type="button" onClick={generate} disabled={!draft.trim()} className={buttonClasses({ size: "md", className: "disabled:opacity-50" })}>
                      <Sparkles className="h-4 w-4" aria-hidden="true" />
                      Generate blueprint
                    </button>
                  </div>
                </div>
              </div>
            </motion.div>
          ) : null}

          {stage === 2 ? (
            <motion.div
              key="plan"
              initial={reduce ? { opacity: 0 } : { opacity: 0, x: 16 }}
              animate={{ opacity: 1, x: 0 }}
              exit={reduce ? { opacity: 0 } : { opacity: 0, x: -16 }}
              transition={{ duration: 0.25 }}
              className="p-4 sm:p-6"
            >
              {planning ? (
                <PlanningState name={example.name} />
              ) : (
                <BlueprintView example={example} edited={edited} draft={draft} Heading={Heading} onBack={() => go(1)} onBuild={() => go(3)} />
              )}
            </motion.div>
          ) : null}

          {stage === 3 ? (
            <motion.div
              key="play"
              initial={reduce ? { opacity: 0 } : { opacity: 0, x: 16 }}
              animate={{ opacity: 1, x: 0 }}
              exit={reduce ? { opacity: 0 } : { opacity: 0, x: 16 }}
              transition={{ duration: 0.25 }}
              className="p-4 sm:p-6"
            >
              <div className="mb-4 flex flex-wrap items-end justify-between gap-3">
                <div>
                  <Heading className="text-lg font-semibold">3. Play {example.name}</Heading>
                  <p className="mt-1 text-sm text-silver">A prebuilt example of the kind of app BuildBrief builds from a blueprint. Click inside to play.</p>
                </div>
                <div className="flex flex-wrap gap-2">
                  <button type="button" onClick={() => go(2)} className={buttonClasses({ variant: "secondary", size: "sm" })}>
                    <ArrowLeft className="h-3.5 w-3.5" aria-hidden="true" />
                    Blueprint
                  </button>
                  <button type="button" onClick={restart} className={buttonClasses({ variant: "secondary", size: "sm" })}>
                    Try another example
                  </button>
                </div>
              </div>
              <AppPlayer src={example.sample} title={example.name} initialDevice={example.phoneFirst ? "phone" : "desktop"} height={500} />
              <div className="mt-5 flex flex-col items-start justify-between gap-3 rounded-2xl border border-line bg-white/[0.03] p-4 sm:flex-row sm:items-center">
                <p className="text-sm text-silver">
                  <span className="font-medium text-white">Ready to build your own?</span> Describe it in BuildBrief and play it in a few minutes. The Free plan
                  needs no card.
                </p>
                <a href={APP_LINKS.signUp} className={buttonClasses({ size: "sm", className: "shrink-0" })}>
                  Start free
                  <ArrowRight className="h-3.5 w-3.5" aria-hidden="true" />
                </a>
              </div>
            </motion.div>
          ) : null}
        </AnimatePresence>
      </div>
    </div>
  );
}

function PlanningState({ name }: { name: string }) {
  return (
    <div className="flex min-h-80 flex-col items-center justify-center gap-4 text-center" role="status">
      <div className="relative h-14 w-14">
        <span className="absolute inset-0 rounded-2xl bg-gradient-to-br from-electric to-violet opacity-70 blur-xl motion-safe:animate-pulse" />
        <span className="relative flex h-14 w-14 items-center justify-center rounded-2xl bg-gradient-to-br from-electric-strong to-violet-strong">
          <Wand2 className="h-6 w-6 motion-safe:animate-pulse" aria-hidden="true" />
        </span>
      </div>
      <p className="text-base font-medium">Opening the {name} example blueprint…</p>
      <p className="max-w-sm text-sm text-silver">In BuildBrief, writing a real blueprint from your idea usually takes a minute or two.</p>
    </div>
  );
}

function BlueprintView({
  example,
  edited,
  draft,
  Heading,
  onBack,
  onBuild,
}: {
  example: Example;
  edited: boolean;
  draft: string;
  Heading: "h2" | "h3";
  onBack: () => void;
  onBuild: () => void;
}) {
  const reduce = useReducedMotion();
  const [copied, setCopied] = useState(false);
  const bp = example.blueprint;
  const Sub = Heading === "h2" ? "h3" : "h4";
  const section = (i: number) =>
    reduce
      ? {}
      : {
          initial: { opacity: 0, y: 12 },
          animate: { opacity: 1, y: 0 },
          transition: { duration: 0.4, delay: 0.08 * i, ease: [0.21, 0.6, 0.35, 1] as const },
        };

  const copyAndOpen = async () => {
    try {
      await navigator.clipboard.writeText(draft);
      setCopied(true);
    } catch {
      setCopied(false);
    }
  };

  return (
    <div>
      <div className="mb-5 flex flex-wrap items-start justify-between gap-3">
        <div>
          <p className="font-mono text-[11px] tracking-[0.18em] text-lavender uppercase">Example project blueprint</p>
          <Heading className="mt-1 text-2xl font-semibold tracking-tight">{example.name}</Heading>
          <p className="text-sm text-silver">{example.kind}</p>
        </div>
        <div className="flex flex-wrap gap-2">
          <button type="button" onClick={onBack} className={buttonClasses({ variant: "secondary", size: "sm" })}>
            <ArrowLeft className="h-3.5 w-3.5" aria-hidden="true" />
            Back
          </button>
          <button type="button" onClick={onBuild} className={buttonClasses({ size: "sm" })}>
            <Play className="h-3.5 w-3.5" aria-hidden="true" />
            Build app
          </button>
        </div>
      </div>

      {edited ? (
        <div className="mb-5 rounded-2xl border border-warning/30 bg-warning/[0.07] p-4 text-sm">
          <p className="text-white">
            You changed the idea. This demo can&apos;t write new blueprints, so it&apos;s showing the prebuilt <strong>{example.name}</strong> example. Your text
            stayed on this page.
          </p>
          <div className="mt-3 flex flex-wrap items-center gap-2">
            <button type="button" onClick={copyAndOpen} className={buttonClasses({ variant: "secondary", size: "sm" })}>
              <ClipboardCopy className="h-3.5 w-3.5" aria-hidden="true" />
              {copied ? "Copied your idea" : "Copy my idea"}
            </button>
            <a href={APP_LINKS.newProject} className={buttonClasses({ size: "sm" })}>
              Build it for real in BuildBrief
              <ArrowRight className="h-3.5 w-3.5" aria-hidden="true" />
            </a>
          </div>
        </div>
      ) : null}

      <div className="grid gap-4 lg:grid-cols-2">
        <motion.section {...section(0)} className="rounded-2xl border border-line bg-white/[0.03] p-4 lg:col-span-2">
          <Sub className="text-sm font-semibold text-lavender">Overview</Sub>
          <p className="mt-2 text-[15px] leading-relaxed">{bp.overview}</p>
          <dl className="mt-4 grid gap-3 text-sm sm:grid-cols-2">
            <div>
              <dt className="text-silver">The goal</dt>
              <dd className="mt-0.5">{bp.goal}</dd>
            </div>
            <div>
              <dt className="text-silver">Who it&apos;s for</dt>
              <dd className="mt-0.5">{bp.audience}</dd>
            </div>
          </dl>
        </motion.section>

        <motion.section {...section(1)} className="rounded-2xl border border-line bg-white/[0.03] p-4">
          <Sub className="text-sm font-semibold text-lavender">Main features</Sub>
          <ul className="mt-3 space-y-3">
            {bp.features.map((f) => (
              <li key={f.name} className="flex gap-3">
                <Check className="mt-0.5 h-4 w-4 shrink-0 text-success" aria-hidden="true" />
                <div className="min-w-0">
                  <p className="flex flex-wrap items-center gap-2 text-sm font-medium">
                    {f.name}
                    <span className={cn("rounded-full px-2 py-0.5 text-[10px] font-semibold", PRIORITY_STYLES[f.priority])}>{f.priority}</span>
                  </p>
                  <p className="text-sm text-silver">{f.description}</p>
                </div>
              </li>
            ))}
          </ul>
        </motion.section>

        <div className="grid gap-4">
          <motion.section {...section(2)} className="rounded-2xl border border-line bg-white/[0.03] p-4">
            <Sub className="text-sm font-semibold text-lavender">Screens</Sub>
            <div className="mt-2 divide-y divide-line">
              {bp.screens.map((s) => (
                <details key={s.name} className="group py-2">
                  <summary className="flex items-center justify-between gap-3 rounded-md py-1 text-sm font-medium">
                    {s.name}
                    <ChevronDown className="h-4 w-4 text-silver transition-transform group-open:rotate-180" aria-hidden="true" />
                  </summary>
                  <div className="pt-1 pb-2 text-sm text-silver">
                    <p>{s.purpose}</p>
                    <ul className="mt-2 flex flex-wrap gap-1.5">
                      {s.components.map((c) => (
                        <li key={c} className="rounded-full bg-white/[0.06] px-2.5 py-0.5 text-xs text-white/90">
                          {c}
                        </li>
                      ))}
                    </ul>
                  </div>
                </details>
              ))}
            </div>
          </motion.section>

          <motion.section {...section(3)} className="rounded-2xl border border-line bg-white/[0.03] p-4">
            <Sub className="text-sm font-semibold text-lavender">Tech stack</Sub>
            <dl className="mt-2 grid grid-cols-[auto_1fr] gap-x-4 gap-y-1.5 text-sm">
              {bp.techStack.map((t) => (
                <div key={t.label} className="contents">
                  <dt className="text-silver">{t.label}</dt>
                  <dd>{t.value}</dd>
                </div>
              ))}
            </dl>
          </motion.section>
        </div>

        <motion.section {...section(4)} className="rounded-2xl border border-line bg-white/[0.03] p-4 lg:col-span-2">
          <Sub className="text-sm font-semibold text-lavender">Two-day build plan</Sub>
          <ol className="mt-3 grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
            {bp.buildPlan.map((step, i) => (
              <li key={step.label} className="relative rounded-xl bg-midnight/50 p-3">
                <p className="flex items-center gap-2 text-xs font-medium text-silver">
                  <span className="flex h-5 w-5 items-center justify-center rounded-full bg-white/10 text-[10px] text-white">{i + 1}</span>
                  {step.label}
                </p>
                <ul className="mt-2 space-y-1 text-sm">
                  {step.tasks.map((t) => (
                    <li key={t}>{t}</li>
                  ))}
                </ul>
              </li>
            ))}
          </ol>
          <p className="mt-4 text-xs text-silver">
            A full BuildBrief blueprint also includes the user flow, database plan, architecture and API notes, testing and deployment plans, and
            ready-made files for AI coding tools.
          </p>
        </motion.section>
      </div>
    </div>
  );
}
