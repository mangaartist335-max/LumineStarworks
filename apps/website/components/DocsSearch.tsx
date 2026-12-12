"use client";

import { Search } from "lucide-react";
import { useEffect, useState } from "react";

/**
 * Filters the guide's sections as you type (everything stays visible without
 * JavaScript). Reads ?q= so the Support page search can link here.
 */
export function DocsSearch() {
  const [query, setQuery] = useState("");
  const [shown, setShown] = useState<number | null>(null);

  useEffect(() => {
    const initial = new URLSearchParams(window.location.search).get("q");
    // eslint-disable-next-line react-hooks/set-state-in-effect -- reads the URL once after mount
    if (initial) setQuery(initial);
  }, []);

  useEffect(() => {
    const words = query.toLowerCase().split(/\s+/).filter(Boolean);
    let count = 0;
    document.querySelectorAll<HTMLElement>("[data-doc-section]").forEach((section) => {
      const match = words.every((w) => (section.textContent ?? "").toLowerCase().includes(w));
      section.hidden = !match;
      document.querySelector<HTMLElement>(`[data-doc-link="${section.id}"]`)?.toggleAttribute("hidden", !match);
      if (match) count += 1;
    });
    // eslint-disable-next-line react-hooks/set-state-in-effect -- result count comes from the DOM
    setShown(words.length ? count : null);
  }, [query]);

  return (
    <div>
      <label htmlFor="docs-search" className="text-xs font-medium tracking-wide text-silver uppercase">
        Search the guide
      </label>
      <div className="relative mt-2">
        <Search className="pointer-events-none absolute top-1/2 left-3 h-4 w-4 -translate-y-1/2 text-silver" aria-hidden="true" />
        <input
          id="docs-search"
          type="search"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="e.g. export, password"
          className="w-full rounded-xl border border-line-strong bg-white/[0.04] py-2 pr-3 pl-9 text-sm text-white placeholder:text-silver/80"
        />
      </div>
      <p role="status" className="mt-2 min-h-[1.25rem] text-xs text-silver">
        {shown === null ? "" : shown === 0 ? "No sections match. Try another word, or email support." : `${shown} section${shown === 1 ? "" : "s"} found`}
      </p>
    </div>
  );
}
