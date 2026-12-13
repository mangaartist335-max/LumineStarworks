"use client";

import { useEffect, useRef } from "react";
import { cn } from "@/lib/cn";

// Light waves that bend toward a glowing horizon, like a lens. Deterministic
// geometry (no randomness) so the server and browser render the same thing.
const TOP = Array.from({ length: 9 }, (_, i) => {
  const y = 96 + i * 30;
  return { d: `M -120 ${y} Q 720 ${y + 150 + i * 10} 1560 ${y}`, o: 0.18 + i * 0.05, delay: i * -0.9 };
});
const BOTTOM = Array.from({ length: 9 }, (_, i) => {
  const y = 760 - i * 30;
  return { d: `M -120 ${y} Q 720 ${y - 150 - i * 10} 1560 ${y}`, o: 0.18 + i * 0.05, delay: i * -0.9 - 0.45 };
});
const STARS = [
  [8, 22], [16, 64], [23, 38], [31, 78], [38, 18], [46, 70], [54, 30], [61, 84],
  [68, 24], [74, 58], [82, 16], [88, 72], [93, 40], [12, 86], [50, 10], [78, 90],
];

/**
 * The animated hero background: slow light waves, a breathing violet glow,
 * faint stars and a soft spotlight that follows the cursor on devices with a
 * mouse. Everything is decorative (aria-hidden) and stops moving when the
 * visitor prefers reduced motion.
 */
export function AnimatedBackground({ className, interactive = true }: { className?: string; interactive?: boolean }) {
  const ref = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const el = ref.current;
    const host = el?.parentElement;
    if (!interactive || !el || !host) return;
    const fine = window.matchMedia("(pointer: fine)").matches;
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    if (!fine || reduce) return;
    let frame = 0;
    const move = (event: PointerEvent) => {
      cancelAnimationFrame(frame);
      frame = requestAnimationFrame(() => {
        const rect = host.getBoundingClientRect();
        el.style.setProperty("--mx", `${event.clientX - rect.left}px`);
        el.style.setProperty("--my", `${event.clientY - rect.top}px`);
        el.style.setProperty("--spot", "1");
      });
    };
    const leave = () => el.style.setProperty("--spot", "0");
    host.addEventListener("pointermove", move, { passive: true });
    host.addEventListener("pointerleave", leave);
    return () => {
      cancelAnimationFrame(frame);
      host.removeEventListener("pointermove", move);
      host.removeEventListener("pointerleave", leave);
    };
  }, [interactive]);

  return (
    <div ref={ref} aria-hidden="true" className={cn("pointer-events-none absolute inset-0 overflow-hidden", className)}>
      <div className="absolute inset-0 bg-[radial-gradient(90%_60%_at_50%_-10%,rgba(85,121,239,0.22),transparent_62%)]" />
      <div className="animate-glow absolute top-[30%] left-1/2 h-[420px] w-[min(900px,140vw)] -translate-x-1/2 -translate-y-1/2 rounded-full bg-[radial-gradient(closest-side,rgba(141,92,243,0.5),rgba(85,121,239,0.14)_55%,transparent)] blur-2xl" />
      <svg
        className="absolute inset-x-0 top-0 h-[min(820px,100%)] w-full"
        viewBox="0 0 1440 860"
        preserveAspectRatio="xMidYMid slice"
        fill="none"
      >
        <defs>
          <linearGradient id="wave-stroke" x1="0" y1="0" x2="1440" y2="0" gradientUnits="userSpaceOnUse">
            <stop offset="0" stopColor="#8D5CF3" stopOpacity="0" />
            <stop offset="0.25" stopColor="#A99AF8" stopOpacity="0.9" />
            <stop offset="0.5" stopColor="#8D5CF3" />
            <stop offset="0.75" stopColor="#5579EF" stopOpacity="0.9" />
            <stop offset="1" stopColor="#5579EF" stopOpacity="0" />
          </linearGradient>
        </defs>
        {[...TOP, ...BOTTOM].map((wave, i) => (
          <g key={i} className="animate-wave" style={{ animationDelay: `${wave.delay}s`, animationDuration: `${9 + (i % 4)}s` }}>
            <path d={wave.d} stroke="url(#wave-stroke)" strokeWidth="1.1" opacity={Math.min(wave.o, 0.6)} />
          </g>
        ))}
      </svg>
      {STARS.map(([left, top], i) => (
        <span
          key={i}
          className="animate-twinkle absolute h-[2px] w-[2px] rounded-full bg-white"
          style={{ left: `${left}%`, top: `${top}%`, animationDelay: `${(i * 0.37) % 4}s` }}
        />
      ))}
      <div
        className="absolute inset-0 transition-opacity duration-700"
        style={{
          opacity: "var(--spot, 0)",
          background: "radial-gradient(440px circle at var(--mx, 50%) var(--my, 30%), rgba(169,154,248,0.13), transparent 62%)",
        }}
      />
      <div className="absolute inset-x-0 bottom-0 h-48 bg-gradient-to-b from-transparent to-midnight" />
    </div>
  );
}
