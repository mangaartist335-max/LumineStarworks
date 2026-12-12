"use client";

import { animate, inView, stagger } from "motion";
import { useEffect, useRef, type ReactNode } from "react";

const EASE = [0.21, 0.6, 0.35, 1] as const;

function prefersReducedMotion() {
  return typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

/**
 * Fades and lifts content in as it scrolls into view, using Motion.
 * The server renders content fully visible, so it reads fine without
 * JavaScript and for search engines. After load, only content still below the
 * fold is hidden and then revealed. Reduced motion: no animation at all.
 */
export function Reveal({ children, className, delay = 0, y = 18 }: { children: ReactNode; className?: string; delay?: number; y?: number }) {
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const el = ref.current;
    if (!el || prefersReducedMotion()) return;
    if (el.getBoundingClientRect().top < window.innerHeight * 0.92) return;
    el.style.opacity = "0";
    el.style.transform = `translateY(${y}px)`;
    return inView(
      el,
      () => {
        animate(el, { opacity: 1, transform: "translateY(0px)" }, { duration: 0.6, delay, ease: EASE });
      },
      { margin: "0px 0px -8% 0px" },
    );
  }, [delay, y]);
  return (
    <div ref={ref} className={className}>
      {children}
    </div>
  );
}

/** Reveals direct children one after another. */
export function Stagger({ children, className, gap = 0.08 }: { children: ReactNode; className?: string; gap?: number }) {
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const el = ref.current;
    if (!el || prefersReducedMotion()) return;
    if (el.getBoundingClientRect().top < window.innerHeight * 0.92) return;
    const items = Array.from(el.children) as HTMLElement[];
    items.forEach((item) => {
      item.style.opacity = "0";
      item.style.transform = "translateY(16px)";
    });
    return inView(
      el,
      () => {
        animate(items, { opacity: 1, transform: "translateY(0px)" }, { duration: 0.5, delay: stagger(gap), ease: EASE });
      },
      { margin: "0px 0px -8% 0px" },
    );
  }, [gap]);
  return (
    <div ref={ref} className={className}>
      {children}
    </div>
  );
}
