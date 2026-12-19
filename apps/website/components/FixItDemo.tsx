"use client";

import { AnimatePresence, motion } from "motion/react";
import { AlertTriangle, CheckCircle2, Loader2, Wand2 } from "lucide-react";
import { useEffect, useState } from "react";

type Phase = "error" | "fixing" | "fixed";

/**
 * A small, faithful demonstration of BuildBrief's "Fix it for me" flow, using
 * the same wording as the app. It's an illustration: nothing is repaired here.
 */
export function FixItDemo() {
  const [phase, setPhase] = useState<Phase>("error");

  useEffect(() => {
    if (phase !== "fixing") return;
    const timer = window.setTimeout(() => setPhase("fixed"), 1400);
    return () => window.clearTimeout(timer);
  }, [phase]);

  return (
    <div className="mt-6 rounded-2xl border border-line bg-midnight/60 p-4" aria-live="polite">
      <AnimatePresence mode="wait" initial={false}>
        {phase === "error" ? (
          <motion.div key="error" initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: -6 }} transition={{ duration: 0.2 }}>
            <p className="flex items-center gap-2 text-sm font-medium text-warning">
              <AlertTriangle className="h-4 w-4" aria-hidden="true" />
              Your app hit an error
            </p>
            <p className="mt-1 text-sm text-silver">BuildBrief can fix it for you in about a minute.</p>
            <button
              type="button"
              onClick={() => setPhase("fixing")}
              className="mt-3 inline-flex items-center gap-2 rounded-full bg-gradient-to-r from-electric-strong to-violet-strong px-4 py-2 text-sm font-medium text-white"
            >
              <Wand2 className="h-4 w-4" aria-hidden="true" />
              Fix it for me
            </button>
          </motion.div>
        ) : null}
        {phase === "fixing" ? (
          <motion.p key="fixing" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} className="flex items-center gap-2 py-4 text-sm">
            <Loader2 className="h-4 w-4 motion-safe:animate-spin" aria-hidden="true" />
            Fixing the app…
          </motion.p>
        ) : null}
        {phase === "fixed" ? (
          <motion.div key="fixed" initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }} transition={{ duration: 0.2 }}>
            <p className="flex items-center gap-2 text-sm font-medium text-success">
              <CheckCircle2 className="h-4 w-4" aria-hidden="true" />
              Fixed. Your app is ready to play again.
            </p>
            <button type="button" onClick={() => setPhase("error")} className="mt-3 text-sm text-silver underline underline-offset-4 hover:text-white">
              Replay demo
            </button>
          </motion.div>
        ) : null}
      </AnimatePresence>
      <p className="mt-3 border-t border-line pt-3 text-[11px] text-silver">Illustration of the Fix it for me flow. In BuildBrief, each fix counts as one app build.</p>
    </div>
  );
}
