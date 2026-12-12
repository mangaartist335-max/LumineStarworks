import Link from "next/link";
import type { ComponentProps, ReactNode } from "react";
import { cn, isExternal } from "@/lib/cn";

type Variant = "primary" | "secondary" | "ghost" | "light";
type Size = "sm" | "md" | "lg";

const base =
  "group relative inline-flex items-center justify-center gap-2 rounded-full font-medium transition-[transform,background-color,box-shadow,border-color,color] duration-200 select-none focus-visible:outline-2 focus-visible:outline-offset-3 focus-visible:outline-lavender motion-safe:active:scale-[0.98]";

const variants: Record<Variant, string> = {
  primary:
    "bg-gradient-to-r from-electric-strong to-violet-strong text-white shadow-[0_0_0_1px_rgba(255,255,255,0.12)_inset,0_8px_30px_-8px_rgba(116,68,227,0.7)] hover:shadow-[0_0_0_1px_rgba(255,255,255,0.22)_inset,0_10px_40px_-6px_rgba(116,68,227,0.95)] hover:brightness-110",
  secondary:
    "border border-line-strong bg-white/[0.04] text-white hover:border-white/30 hover:bg-white/[0.08]",
  ghost: "text-silver hover:text-white hover:bg-white/[0.06]",
  light: "bg-white text-midnight hover:bg-white/90",
};

const sizes: Record<Size, string> = {
  sm: "h-9 px-4 text-sm",
  md: "h-11 px-5 text-sm",
  lg: "h-12 px-6 text-[15px]",
};

export function buttonClasses({ variant = "primary", size = "md", className }: { variant?: Variant; size?: Size; className?: string } = {}) {
  return cn(base, variants[variant], sizes[size], className);
}

type ButtonLinkProps = Omit<ComponentProps<"a">, "href"> & {
  href: string;
  variant?: Variant;
  size?: Size;
  children: ReactNode;
};

/** A link styled as a button. Internal links use next/link; external ones open in the same tab. */
export function ButtonLink({ href, variant, size, className, children, ...rest }: ButtonLinkProps) {
  const classes = buttonClasses({ variant, size, className });
  if (isExternal(href)) {
    return (
      <a href={href} className={classes} {...rest}>
        {children}
      </a>
    );
  }
  return (
    <Link href={href} className={classes} {...rest}>
      {children}
    </Link>
  );
}

/** A plain link that picks next/link for internal routes. */
export function SmartLink({ href, children, ...rest }: Omit<ComponentProps<"a">, "href"> & { href: string }) {
  if (isExternal(href)) {
    return (
      <a href={href} {...rest}>
        {children}
      </a>
    );
  }
  return (
    <Link href={href} {...rest}>
      {children}
    </Link>
  );
}
