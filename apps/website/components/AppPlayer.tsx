"use client";

import { Monitor, RotateCcw, Smartphone } from "lucide-react";
import { useState } from "react";
import { cn } from "@/lib/cn";

/**
 * Plays a self-contained example app the way BuildBrief plays built apps: in a
 * sandboxed frame (scripts only — no access to this site, cookies or other
 * windows), with phone and desktop sizes and a restart button.
 */
export function AppPlayer({
  src,
  title,
  initialDevice = "desktop",
  height = 540,
  className,
}: {
  src: string;
  title: string;
  initialDevice?: "phone" | "desktop";
  height?: number;
  className?: string;
}) {
  const [device, setDevice] = useState(initialDevice);
  const [run, setRun] = useState(0);

  return (
    <div className={cn("overflow-hidden rounded-2xl border border-line bg-navy", className)}>
      <div className="flex flex-wrap items-center gap-2 border-b border-line px-3 py-2">
        <span className="flex gap-1.5 pr-1" aria-hidden="true">
          <span className="h-2.5 w-2.5 rounded-full bg-white/15" />
          <span className="h-2.5 w-2.5 rounded-full bg-white/15" />
          <span className="h-2.5 w-2.5 rounded-full bg-white/15" />
        </span>
        <p className="min-w-0 flex-1 truncate text-sm font-medium">{title}</p>
        <span className="rounded-full bg-lavender/10 px-2.5 py-0.5 text-[11px] font-medium text-lavender">Prebuilt example</span>
        <div className="flex items-center rounded-full bg-white/[0.05] p-0.5" role="group" aria-label="Preview size">
          <DeviceButton active={device === "phone"} onClick={() => setDevice("phone")} label="Phone">
            <Smartphone className="h-4 w-4" aria-hidden="true" />
          </DeviceButton>
          <DeviceButton active={device === "desktop"} onClick={() => setDevice("desktop")} label="Desktop">
            <Monitor className="h-4 w-4" aria-hidden="true" />
          </DeviceButton>
        </div>
        <button
          type="button"
          onClick={() => setRun((n) => n + 1)}
          aria-label="Restart the app"
          title="Restart the app"
          className="flex h-8 w-8 items-center justify-center rounded-full text-silver transition-colors hover:bg-white/[0.07] hover:text-white"
        >
          <RotateCcw className="h-4 w-4" aria-hidden="true" />
        </button>
      </div>
      <div className="flex justify-center bg-[radial-gradient(60%_80%_at_50%_0%,rgba(141,92,243,0.12),transparent)] p-3 sm:p-4">
        <div
          className={cn(
            "w-full overflow-hidden bg-white shadow-2xl shadow-black/40 transition-[max-width,border-radius] duration-500",
            device === "phone" ? "max-w-[380px] rounded-[1.6rem] ring-8 ring-[#1c1f2e]" : "max-w-full rounded-xl",
          )}
        >
          <iframe
            key={run}
            src={src}
            title={`${title} — example app`}
            sandbox="allow-scripts"
            loading="lazy"
            referrerPolicy="no-referrer"
            className="block w-full border-0 bg-white"
            style={{ height: device === "phone" ? Math.min(height + 120, 700) : height }}
          />
        </div>
      </div>
    </div>
  );
}

function DeviceButton({ active, onClick, label, children }: { active: boolean; onClick: () => void; label: string; children: React.ReactNode }) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={active}
      aria-label={label}
      title={label}
      className={cn(
        "flex h-7 w-8 items-center justify-center rounded-full transition-colors",
        active ? "bg-white/[0.12] text-white" : "text-silver hover:text-white",
      )}
    >
      {children}
    </button>
  );
}
