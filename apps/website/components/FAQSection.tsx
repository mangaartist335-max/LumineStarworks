import { Plus } from "lucide-react";
import type { ReactNode } from "react";

export interface FaqItem {
  q: string;
  a: ReactNode;
}

/** Expandable questions using native <details>, so they work with keyboard, touch and no JavaScript. */
export function FAQSection({ items, headingLevel = "h3" }: { items: FaqItem[]; headingLevel?: "h2" | "h3" }) {
  const Heading = headingLevel;
  return (
    <div className="divide-y divide-line rounded-3xl border border-line bg-surface/60">
      {items.map((item) => (
        <details key={item.q} className="group px-5 sm:px-6">
          <summary className="flex items-center justify-between gap-4 py-5 text-left">
            <Heading className="text-[15px] font-medium sm:text-base">{item.q}</Heading>
            <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-white/[0.06] transition-transform duration-300 group-open:rotate-45">
              <Plus className="h-4 w-4" aria-hidden="true" />
            </span>
          </summary>
          <div className="pb-5 text-sm leading-relaxed text-silver">{item.a}</div>
        </details>
      ))}
    </div>
  );
}
