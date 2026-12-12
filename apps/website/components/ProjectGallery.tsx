"use client";

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { Play, X } from "lucide-react";
import Image from "next/image";
import { useEffect, useRef, useState } from "react";
import { AppPlayer } from "@/components/AppPlayer";
import { SHOWCASE, SHOWCASE_CATEGORIES, type ExampleCategory } from "@/config/examples";
import { cn } from "@/lib/cn";

type Item = (typeof SHOWCASE)[number];

/**
 * Gallery of example projects with category filters and a preview dialog that
 * plays each app in a sandbox. Every item is clearly marked as an
 * illustrative example made for this website.
 */
export function ProjectGallery({
  limit,
  showFilters = true,
  cardHeading = "h3",
  eagerImages = false,
}: {
  limit?: number;
  showFilters?: boolean;
  /** h2 when the gallery is the page's main content, h3 inside a homepage section. */
  cardHeading?: "h2" | "h3";
  /** Load the first row right away when the gallery opens the page. */
  eagerImages?: boolean;
}) {
  const CardHeading = cardHeading;
  const [filter, setFilter] = useState<ExampleCategory | "All">("All");
  const [open, setOpen] = useState<Item | null>(null);
  const reduce = useReducedMotion();
  const items = SHOWCASE.filter((item) => filter === "All" || item.category === filter).slice(0, limit);

  return (
    <div>
      {showFilters ? (
        <div className="mb-6 flex flex-wrap justify-center gap-2" role="group" aria-label="Filter projects by category">
          {(["All", ...SHOWCASE_CATEGORIES] as const).map((category) => {
            const count = category === "All" ? SHOWCASE.length : SHOWCASE.filter((i) => i.category === category).length;
            return (
              <button
                key={category}
                type="button"
                aria-pressed={filter === category}
                onClick={() => setFilter(category)}
                className={cn(
                  "rounded-full border px-4 py-1.5 text-sm transition-colors",
                  filter === category ? "border-transparent bg-white text-midnight" : "border-line-strong text-silver hover:border-white/30 hover:text-white",
                )}
              >
                {category} <span className={cn("ml-1 text-xs", filter === category ? "text-midnight/60" : "text-silver/70")}>{count}</span>
              </button>
            );
          })}
        </div>
      ) : null}

      <motion.ul layout={!reduce} className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <AnimatePresence initial={false}>
          {items.map((item, index) => (
            <motion.li
              key={item.id}
              layout={!reduce}
              initial={reduce ? false : { opacity: 0, scale: 0.97 }}
              animate={{ opacity: 1, scale: 1 }}
              exit={reduce ? { opacity: 0 } : { opacity: 0, scale: 0.97 }}
              transition={{ duration: 0.25 }}
              className="group overflow-hidden rounded-2xl border border-line bg-surface transition-colors hover:border-line-strong"
            >
              <div className="relative aspect-[3/2] overflow-hidden bg-navy">
                <Image
                  src={item.image}
                  alt={`Screenshot of the ${item.name} example app`}
                  fill
                  sizes="(min-width: 1024px) 300px, (min-width: 640px) 50vw, 100vw"
                  loading={eagerImages && index < 4 ? "eager" : "lazy"}
                  fetchPriority={eagerImages && index === 0 ? "high" : "auto"}
                  className="object-cover object-top transition-transform duration-500 motion-safe:group-hover:scale-[1.04]"
                />
                <span className="absolute top-2 left-2 rounded-full bg-black/65 px-2.5 py-1 text-[11px] text-white backdrop-blur">Illustrative example</span>
              </div>
              <div className="p-4">
                <p className="text-xs text-lavender">{item.category}</p>
                <CardHeading className="mt-1 flex items-center gap-2 font-semibold">
                  <span aria-hidden="true">{item.emoji}</span>
                  {item.name}
                </CardHeading>
                <p className="mt-1 line-clamp-2 text-sm text-silver">{item.prompt}</p>
                <button
                  type="button"
                  onClick={() => setOpen(item)}
                  className="mt-3 inline-flex items-center gap-1.5 rounded-full bg-white/[0.07] px-3 py-1.5 text-sm font-medium transition-colors hover:bg-white/[0.12]"
                  aria-label={`Preview ${item.name}`}
                >
                  <Play className="h-3.5 w-3.5" aria-hidden="true" />
                  Preview
                </button>
              </div>
            </motion.li>
          ))}
        </AnimatePresence>
      </motion.ul>

      <PreviewDialog item={open} onClose={() => setOpen(null)} />
    </div>
  );
}

function PreviewDialog({ item, onClose }: { item: Item | null; onClose: () => void }) {
  const ref = useRef<HTMLDialogElement>(null);
  const lastFocus = useRef<HTMLElement | null>(null);

  useEffect(() => {
    const dialog = ref.current;
    if (!dialog) return;
    if (item && !dialog.open) {
      lastFocus.current = document.activeElement as HTMLElement;
      dialog.showModal();
    } else if (!item && dialog.open) {
      dialog.close();
    }
  }, [item]);

  return (
    <dialog
      ref={ref}
      onClose={() => {
        onClose();
        lastFocus.current?.focus();
      }}
      onClick={(event) => {
        if (event.target === ref.current) ref.current?.close();
      }}
      aria-labelledby="preview-title"
      className="m-auto w-[min(1000px,calc(100vw-1.5rem))] max-w-none rounded-3xl border border-line-strong bg-midnight p-0 text-white backdrop:bg-black/70 backdrop:backdrop-blur-sm"
    >
      {item ? (
        <div className="p-4 sm:p-6">
          <div className="mb-4 flex items-start justify-between gap-4">
            <div>
              <p className="text-xs text-lavender">
                {item.category} · {item.kind}
              </p>
              <h2 id="preview-title" className="mt-1 text-xl font-semibold">
                {item.name}
              </h2>
              <p className="mt-2 max-w-2xl text-sm text-silver">
                <span className="text-white">The idea: </span>
                {item.prompt}
              </p>
            </div>
            <button
              type="button"
              onClick={() => ref.current?.close()}
              aria-label="Close preview"
              className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-white/[0.07] hover:bg-white/[0.12]"
            >
              <X className="h-4 w-4" aria-hidden="true" />
            </button>
          </div>
          <AppPlayer src={item.sample} title={item.name} height={480} initialDevice={item.id === "comet-dash" ? "phone" : "desktop"} />
          <p className="mt-3 text-xs text-silver">
            An illustrative example of the kind of single-file app BuildBrief builds, made for this website. It runs in a sandbox and can&apos;t access
            anything else on your device.
          </p>
        </div>
      ) : null}
    </dialog>
  );
}
