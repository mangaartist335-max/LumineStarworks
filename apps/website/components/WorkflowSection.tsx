"use client";

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { Check, Gamepad2, MessageSquareText, ScrollText } from "lucide-react";
import Image from "next/image";
import { useId, useRef, useState } from "react";
import { cn } from "@/lib/cn";

const STEPS = [
  {
    id: "describe",
    number: "01",
    title: "Describe",
    lead: "Explain what you want to create.",
    body: "Tell BuildBrief about your app, website or game in plain words: what it does and who it's for. No tech knowledge needed.",
    icon: MessageSquareText,
    image: "/screens/desktop-new-project.webp",
    alt: "The New project form in BuildBrief with an idea written in plain words.",
  },
  {
    id: "plan",
    number: "02",
    title: "Plan",
    lead: "Turn the idea into a structured blueprint.",
    body: "Usually within a minute or two, you get the main features, the screens, how people use it and a step-by-step build checklist. Edit anything.",
    icon: ScrollText,
    image: "/screens/desktop-blueprint.webp",
    alt: "A finished BuildBrief blueprint with progress, overview and an Open my app button.",
  },
  {
    id: "play",
    number: "03",
    title: "Play",
    lead: "Experience and refine the result.",
    body: "Select Build App to get a working prototype with sound. Play it at phone or desktop size, rebuild for a fresh take, fix errors and download it.",
    icon: Gamepad2,
    image: "/screens/desktop-play-your-app.webp",
    alt: "A built game playing in BuildBrief's player.",
  },
];

/** The three-step workflow as an accessible tab sequence (mouse, touch, arrow keys). */
export function WorkflowSection() {
  const [active, setActive] = useState(0);
  const reduce = useReducedMotion();
  const baseId = useId();
  const tabsRef = useRef<(HTMLButtonElement | null)[]>([]);

  const select = (index: number, focus = false) => {
    const next = (index + STEPS.length) % STEPS.length;
    setActive(next);
    if (focus) tabsRef.current[next]?.focus();
  };

  const step = STEPS[active];

  return (
    <div className="grid items-start gap-8 lg:grid-cols-[0.9fr_1.1fr] lg:gap-12">
      <div
        role="tablist"
        aria-label="How BuildBrief works"
        aria-orientation="vertical"
        className="relative flex flex-col gap-3"
        onKeyDown={(event) => {
          if (event.key === "ArrowDown" || event.key === "ArrowRight") {
            event.preventDefault();
            select(active + 1, true);
          } else if (event.key === "ArrowUp" || event.key === "ArrowLeft") {
            event.preventDefault();
            select(active - 1, true);
          } else if (event.key === "Home") {
            event.preventDefault();
            select(0, true);
          } else if (event.key === "End") {
            event.preventDefault();
            select(STEPS.length - 1, true);
          }
        }}
      >
        <span className="absolute top-8 bottom-8 left-[27px] w-px bg-white/10" aria-hidden="true" />
        <motion.span
          className="absolute top-8 left-[27px] w-px origin-top bg-gradient-to-b from-electric to-violet"
          style={{ height: "calc(100% - 4rem)" }}
          animate={{ scaleY: active / (STEPS.length - 1) }}
          transition={{ duration: reduce ? 0 : 0.5, ease: [0.21, 0.6, 0.35, 1] }}
          aria-hidden="true"
        />
        {STEPS.map((s, i) => {
          const selected = i === active;
          const done = i < active;
          const Icon = s.icon;
          return (
            <button
              key={s.id}
              ref={(el) => {
                tabsRef.current[i] = el;
              }}
              id={`${baseId}-tab-${s.id}`}
              role="tab"
              type="button"
              aria-selected={selected}
              aria-controls={`${baseId}-panel`}
              tabIndex={selected ? 0 : -1}
              onClick={() => select(i)}
              className={cn(
                "relative flex gap-4 rounded-2xl border p-4 text-left transition-colors",
                selected ? "border-line-strong bg-white/[0.05]" : "border-transparent hover:bg-white/[0.03]",
              )}
            >
              <span
                className={cn(
                  "relative z-10 flex h-6 w-6 shrink-0 translate-x-0.5 items-center justify-center rounded-full border text-[10px] font-semibold transition-colors",
                  selected
                    ? "border-transparent bg-gradient-to-br from-electric-strong to-violet-strong text-white"
                    : done
                      ? "border-success/50 bg-midnight text-success"
                      : "border-line-strong bg-midnight text-silver",
                )}
              >
                {done ? <Check className="h-3 w-3" aria-hidden="true" /> : i + 1}
              </span>
              <span className="min-w-0">
                <span className="flex items-center gap-2">
                  <span className="font-mono text-xs text-lavender">{s.number}</span>
                  <span className="text-lg font-semibold tracking-tight">{s.title}</span>
                  <Icon className={cn("h-4 w-4", selected ? "text-lavender" : "text-silver")} aria-hidden="true" />
                </span>
                <span className="mt-1 block text-sm text-white/90">{s.lead}</span>
                <span className={cn("mt-1 block text-sm text-silver", !selected && "max-lg:hidden")}>{s.body}</span>
              </span>
            </button>
          );
        })}
      </div>

      <div id={`${baseId}-panel`} role="tabpanel" aria-labelledby={`${baseId}-tab-${step.id}`} className="relative">
        <div className="absolute inset-x-0 -inset-y-6 -z-10 rounded-[2rem] bg-[radial-gradient(50%_50%_at_50%_50%,rgba(116,68,227,0.3),transparent)] blur-2xl" aria-hidden="true" />
        <div className="glow-border relative aspect-[16/10] overflow-hidden rounded-2xl bg-navy">
          <AnimatePresence initial={false} mode="popLayout">
            <motion.div
              key={step.id}
              className="absolute inset-0"
              initial={reduce ? { opacity: 0 } : { opacity: 0, x: 30 }}
              animate={{ opacity: 1, x: 0 }}
              exit={reduce ? { opacity: 0 } : { opacity: 0, x: -30 }}
              transition={{ duration: 0.45, ease: [0.21, 0.6, 0.35, 1] }}
            >
              <Image src={step.image} alt={step.alt} fill sizes="(min-width: 1024px) 600px, 100vw" className="object-cover object-top" />
            </motion.div>
          </AnimatePresence>
        </div>
        <p className="mt-3 text-center text-xs text-silver">
          Step {active + 1} of {STEPS.length}: {step.title}
        </p>
      </div>
    </div>
  );
}
