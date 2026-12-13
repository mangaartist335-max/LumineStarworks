"use client";

import { AnimatePresence, motion, useReducedMotion, useScroll, useTransform } from "motion/react";
import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { cn } from "@/lib/cn";

const STATES = [
  {
    id: "describe",
    label: "Describe",
    path: "/projects/new",
    src: "/screens/desktop-new-project.webp",
    alt: "BuildBrief's New project screen with a project name, type, who it's for and the idea described in plain words.",
  },
  {
    id: "plan",
    label: "Plan",
    path: "/projects/bubble-pop",
    src: "/screens/desktop-blueprint.webp",
    alt: "A BuildBrief blueprint for Bubble Pop showing build progress, an Open my app button and the plan's overview sections.",
  },
  {
    id: "play",
    label: "Play",
    path: "/projects/bubble-pop/play",
    src: "/screens/desktop-play-your-app.webp",
    alt: "The Bubble Pop game that BuildBrief built, playing in BuildBrief's app player with phone and desktop preview buttons.",
  },
];

/**
 * The hero's product showcase: real BuildBrief screens in a browser frame,
 * cycling through Describe → Plan → Play. Visitors can pick a state; hovering
 * or focusing pauses the cycle, and reduced motion turns it off entirely.
 */
export function ProductPreview() {
  const [index, setIndex] = useState(0);
  const [paused, setPaused] = useState(false);
  const [pinned, setPinned] = useState(false);
  const reduce = useReducedMotion();
  const frameRef = useRef<HTMLDivElement>(null);
  const { scrollYProgress } = useScroll({ target: frameRef, offset: ["start end", "center center"] });
  const rotateX = useTransform(scrollYProgress, [0, 1], [14, 0]);
  const scale = useTransform(scrollYProgress, [0, 1], [0.94, 1]);

  useEffect(() => {
    if (reduce || paused || pinned) return;
    const timer = window.setInterval(() => setIndex((i) => (i + 1) % STATES.length), 4200);
    return () => window.clearInterval(timer);
  }, [reduce, paused, pinned]);

  const state = STATES[index];

  return (
    <div
      className="relative mx-auto w-full max-w-5xl [perspective:1800px]"
      onPointerEnter={() => setPaused(true)}
      onPointerLeave={() => setPaused(false)}
      onFocusCapture={() => setPaused(true)}
      onBlurCapture={() => setPaused(false)}
    >
      <div className="absolute -inset-x-10 -top-10 bottom-0 -z-10 rounded-[3rem] bg-[radial-gradient(50%_50%_at_50%_40%,rgba(116,68,227,0.45),rgba(68,98,219,0.15)_55%,transparent)] blur-2xl" aria-hidden="true" />
      <motion.div
        ref={frameRef}
        style={reduce ? undefined : { rotateX, scale, transformOrigin: "50% 0%" }}
        className="glow-border overflow-hidden rounded-2xl bg-navy shadow-[0_50px_120px_-30px_rgba(0,0,0,0.8)]"
      >
        <div className="flex items-center gap-3 border-b border-line bg-midnight/80 px-3 py-2.5 sm:px-4">
          <span className="flex gap-1.5" aria-hidden="true">
            <span className="h-2.5 w-2.5 rounded-full bg-[#ff5f57]/80" />
            <span className="h-2.5 w-2.5 rounded-full bg-[#febc2e]/80" />
            <span className="h-2.5 w-2.5 rounded-full bg-[#28c840]/80" />
          </span>
          <div className="mx-auto hidden min-w-0 max-w-sm flex-1 truncate rounded-md bg-white/[0.05] px-3 py-1 text-center font-mono text-[11px] text-silver sm:block">
            buildbrief{state.path}
          </div>
          <div className="ml-auto flex rounded-full bg-white/[0.05] p-0.5 sm:ml-0" role="group" aria-label="Product preview">
            {STATES.map((s, i) => (
              <button
                key={s.id}
                type="button"
                aria-pressed={i === index}
                onClick={() => {
                  setIndex(i);
                  setPinned(true);
                }}
                className={cn(
                  "relative rounded-full px-3 py-1 text-xs font-medium transition-colors",
                  i === index ? "text-white" : "text-silver hover:text-white",
                )}
              >
                {i === index ? (
                  <motion.span layoutId="preview-pill" className="absolute inset-0 -z-10 rounded-full bg-white/[0.12]" transition={{ type: "spring", stiffness: 400, damping: 34 }} />
                ) : null}
                {i + 1}. {s.label}
              </button>
            ))}
          </div>
        </div>
        <div className="relative aspect-[16/9] bg-midnight">
          <AnimatePresence initial={false} mode="popLayout">
            <motion.div
              key={state.id}
              className="absolute inset-0"
              initial={reduce ? { opacity: 0 } : { opacity: 0, scale: 1.02, filter: "blur(6px)" }}
              animate={{ opacity: 1, scale: 1, filter: "blur(0px)" }}
              exit={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.99, filter: "blur(4px)" }}
              transition={{ duration: 0.55, ease: [0.21, 0.6, 0.35, 1] }}
            >
              <Image
                src={state.src}
                alt={state.alt}
                fill
                loading="eager"
                fetchPriority={index === 0 ? "high" : "auto"}
                sizes="(min-width: 1024px) 1024px, 100vw"
                className="object-cover object-top"
              />
            </motion.div>
          </AnimatePresence>
        </div>
      </motion.div>
      <p className="mt-3 text-center text-xs text-silver">Real BuildBrief screens, shown with example projects.</p>
    </div>
  );
}
