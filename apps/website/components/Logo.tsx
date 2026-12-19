import { cn } from "@/lib/cn";

/** The official BuildBrief mark (the same "B" as the app), in brand colors. */
export function LogoMark({ className, title }: { className?: string; title?: string }) {
  return (
    <svg
      viewBox="0 0 32 32"
      fill="none"
      className={cn("h-7 w-7 shrink-0", className)}
      role={title ? "img" : undefined}
      aria-hidden={title ? undefined : true}
      aria-label={title}
    >
      <defs>
        <linearGradient id="bb-mark" x1="0" y1="0" x2="32" y2="32" gradientUnits="userSpaceOnUse">
          <stop offset="0%" stopColor="#5579EF" />
          <stop offset="100%" stopColor="#8D5CF3" />
        </linearGradient>
      </defs>
      <rect width="32" height="32" rx="9" fill="url(#bb-mark)" />
      <path
        d="M10 21V11h5.2c2 0 3.4 1.1 3.4 2.9 0 1.2-.6 2-1.6 2.4 1.2.4 2 1.4 2 2.8 0 2-1.5 3-3.6 3H10Zm2.6-2.1h2.5c1 0 1.5-.4 1.5-1.2s-.5-1.2-1.5-1.2h-2.5v2.4Zm0-4.4h2.2c.9 0 1.4-.4 1.4-1.1s-.5-1.1-1.4-1.1h-2.2v2.2Z"
        fill="white"
      />
    </svg>
  );
}

export function Logo({ className }: { className?: string }) {
  return (
    <span className={cn("inline-flex items-center gap-2.5", className)}>
      <LogoMark />
      <span className="text-[15px] font-semibold tracking-tight">BuildBrief</span>
    </span>
  );
}
