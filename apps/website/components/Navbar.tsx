"use client";

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { AppWindow, BookOpen, Briefcase, ChevronDown, Code2, Gamepad2, Globe, History, LifeBuoy, Menu, Palette, Sparkles, X, type LucideIcon } from "lucide-react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useCallback, useEffect, useId, useRef, useState } from "react";
import { Logo } from "@/components/Logo";
import { ButtonLink } from "@/components/ui/Button";
import { APP_LINKS } from "@/config/site";
import { cn } from "@/lib/cn";

interface MenuItem {
  href: string;
  label: string;
  description: string;
  icon: LucideIcon;
}

const PRODUCT: MenuItem[] = [
  { href: "/features", label: "Features", description: "Everything BuildBrief does", icon: Sparkles },
  { href: "/create-apps", label: "Create apps", description: "From idea to a working app", icon: AppWindow },
  { href: "/create-websites", label: "Create websites", description: "Portfolios, shops and landing pages", icon: Globe },
  { href: "/create-games", label: "Create games", description: "Playable browser games", icon: Gamepad2 },
  { href: "/for-developers", label: "For developers", description: "Blueprints for AI coding tools", icon: Code2 },
  { href: "/for-creators", label: "For creators", description: "Try ideas without code", icon: Palette },
  { href: "/for-businesses", label: "For businesses", description: "Prototype tools for your team", icon: Briefcase },
];

const PRIMARY = [
  { href: "/playground", label: "Playground" },
  { href: "/showcase", label: "Showcase" },
  { href: "/pricing", label: "Pricing" },
];

const RESOURCES: MenuItem[] = [
  { href: "/docs", label: "Documentation", description: "Guides for every step", icon: BookOpen },
  { href: "/changelog", label: "Changelog", description: "What's new in BuildBrief", icon: History },
  { href: "/support", label: "Support", description: "Help, installation and contact", icon: LifeBuoy },
];

function isActive(pathname: string, href: string) {
  return pathname === href || pathname.startsWith(`${href}/`);
}

export function Navbar() {
  const pathname = usePathname() || "/";
  const [scrolled, setScrolled] = useState(false);

  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 8);
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => window.removeEventListener("scroll", onScroll);
  }, []);

  return (
    <header
      className={cn(
        "sticky top-0 z-40 w-full transition-[background-color,border-color,backdrop-filter] duration-300",
        scrolled ? "border-b border-line bg-midnight/75 backdrop-blur-xl" : "border-b border-transparent bg-transparent",
      )}
    >
      <nav aria-label="Main" className="mx-auto flex h-16 w-full max-w-7xl items-center gap-2 px-4 sm:px-6">
        <Link href="/" className="mr-2 shrink-0 rounded-lg" aria-label="BuildBrief home">
          <Logo />
        </Link>

        <ul className="hidden items-center gap-1 lg:flex">
          <li>
            <DropdownMenu label="Product" items={PRODUCT} wide active={PRODUCT.some((r) => isActive(pathname, r.href))} />
          </li>
          {PRIMARY.map((item) => (
            <li key={item.href}>
              <NavLink href={item.href} label={item.label} active={isActive(pathname, item.href)} />
            </li>
          ))}
          <li>
            <DropdownMenu label="Resources" items={RESOURCES} active={RESOURCES.some((r) => isActive(pathname, r.href))} />
          </li>
          <li>
            <NavLink href="/download" label="Download" active={isActive(pathname, "/download")} />
          </li>
        </ul>

        <div className="ml-auto flex items-center gap-2">
          <span className="hidden sm:block lg:hidden">
            <ButtonLink href="/download" variant="secondary" size="sm">
              Download
            </ButtonLink>
          </span>
          <ButtonLink href={APP_LINKS.home} size="sm" className="px-3.5 sm:px-4">
            Open App
          </ButtonLink>
          <MobileMenu pathname={pathname} />
        </div>
      </nav>
    </header>
  );
}

function NavLink({ href, label, active }: { href: string; label: string; active: boolean }) {
  return (
    <Link
      href={href}
      aria-current={active ? "page" : undefined}
      className={cn(
        "relative block rounded-full px-3.5 py-2 text-sm transition-colors",
        active ? "text-white" : "text-silver hover:text-white",
      )}
    >
      {active ? (
        <motion.span
          layoutId="nav-active"
          className="absolute inset-0 -z-10 rounded-full bg-white/[0.07] ring-1 ring-white/10"
          transition={{ type: "spring", stiffness: 380, damping: 32 }}
        />
      ) : null}
      {label}
    </Link>
  );
}

function DropdownMenu({ label, items, active, wide = false }: { label: string; items: MenuItem[]; active: boolean; wide?: boolean }) {
  const [open, setOpen] = useState(false);
  const wrapRef = useRef<HTMLDivElement>(null);
  const buttonRef = useRef<HTMLButtonElement>(null);
  const panelId = useId();
  const reduce = useReducedMotion();
  const pathname = usePathname();
  const [lastPath, setLastPath] = useState(pathname);
  if (lastPath !== pathname) {
    // Close the menu after navigating (adjusting state during render).
    setLastPath(pathname);
    setOpen(false);
  }

  const close = useCallback((returnFocus: boolean) => {
    setOpen(false);
    if (returnFocus) buttonRef.current?.focus();
  }, []);

  useEffect(() => {
    if (!open) return;
    const onPointer = (event: PointerEvent) => {
      if (!wrapRef.current?.contains(event.target as Node)) setOpen(false);
    };
    document.addEventListener("pointerdown", onPointer);
    return () => document.removeEventListener("pointerdown", onPointer);
  }, [open]);

  const links = () => Array.from(wrapRef.current?.querySelectorAll<HTMLAnchorElement>("[data-menu-link]") ?? []);

  const onKeyDown = (event: React.KeyboardEvent) => {
    if (event.key === "Escape" && open) {
      event.preventDefault();
      close(true);
      return;
    }
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault();
      if (!open) {
        setOpen(true);
        requestAnimationFrame(() => links()[event.key === "ArrowDown" ? 0 : links().length - 1]?.focus());
        return;
      }
      const items = links();
      const index = items.indexOf(document.activeElement as HTMLAnchorElement);
      const next = event.key === "ArrowDown" ? (index + 1) % items.length : (index - 1 + items.length) % items.length;
      items[next]?.focus();
    }
  };

  return (
    <div
      ref={wrapRef}
      className="relative"
      onKeyDown={onKeyDown}
      onBlur={(event) => {
        if (open && !wrapRef.current?.contains(event.relatedTarget as Node)) setOpen(false);
      }}
    >
      <button
        ref={buttonRef}
        type="button"
        aria-expanded={open}
        aria-controls={panelId}
        onClick={() => setOpen((v) => !v)}
        className={cn(
          "relative flex items-center gap-1 rounded-full px-3.5 py-2 text-sm transition-colors",
          active || open ? "text-white" : "text-silver hover:text-white",
        )}
      >
        {active ? (
          <motion.span
            layoutId="nav-active"
            className="absolute inset-0 -z-10 rounded-full bg-white/[0.07] ring-1 ring-white/10"
            transition={{ type: "spring", stiffness: 380, damping: 32 }}
          />
        ) : null}
        {label}
        <ChevronDown className={cn("h-3.5 w-3.5 transition-transform", open && "rotate-180")} aria-hidden="true" />
      </button>
      <AnimatePresence>
        {open ? (
          <motion.div
            id={panelId}
            initial={reduce ? { opacity: 0 } : { opacity: 0, y: -6, scale: 0.98 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={reduce ? { opacity: 0 } : { opacity: 0, y: -6, scale: 0.98 }}
            transition={{ duration: 0.16 }}
            className={cn(
              "glass glow-border absolute top-full left-1/2 mt-2 -translate-x-1/2 rounded-2xl p-2 shadow-2xl shadow-black/50",
              wide ? "w-[34rem]" : "w-80",
            )}
          >
            <ul className={cn(wide && "grid grid-cols-2")}>
              {items.map(({ href, label: itemLabel, description, icon: Icon }) => (
                <li key={href}>
                  <Link
                    href={href}
                    data-menu-link
                    className="flex items-start gap-3 rounded-xl p-3 transition-colors hover:bg-white/[0.06] focus-visible:bg-white/[0.06]"
                  >
                    <span className="mt-0.5 flex h-8 w-8 shrink-0 items-center justify-center rounded-lg bg-white/[0.06] text-lavender">
                      <Icon className="h-4 w-4" aria-hidden="true" />
                    </span>
                    <span>
                      <span className="block text-sm font-medium text-white">{itemLabel}</span>
                      <span className="block text-xs text-silver">{description}</span>
                    </span>
                  </Link>
                </li>
              ))}
            </ul>
          </motion.div>
        ) : null}
      </AnimatePresence>
    </div>
  );
}

function MobileMenu({ pathname }: { pathname: string }) {
  const [open, setOpen] = useState(false);
  const triggerRef = useRef<HTMLButtonElement>(null);
  const panelRef = useRef<HTMLDivElement>(null);
  const reduce = useReducedMotion();
  const titleId = useId();

  const [lastPath, setLastPath] = useState(pathname);
  if (lastPath !== pathname) {
    setLastPath(pathname);
    setOpen(false);
  }

  const close = useCallback(() => {
    setOpen(false);
    requestAnimationFrame(() => triggerRef.current?.focus());
  }, []);

  useEffect(() => {
    if (!open) return;
    const root = document.documentElement;
    const previous = root.style.overflow;
    root.style.overflow = "hidden";
    requestAnimationFrame(() => panelRef.current?.querySelector<HTMLElement>("button, a")?.focus());
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") {
        event.preventDefault();
        close();
      }
      if (event.key === "Tab" && panelRef.current) {
        const focusable = Array.from(panelRef.current.querySelectorAll<HTMLElement>("a, button"));
        const first = focusable[0];
        const last = focusable[focusable.length - 1];
        if (event.shiftKey && document.activeElement === first) {
          event.preventDefault();
          last?.focus();
        } else if (!event.shiftKey && document.activeElement === last) {
          event.preventDefault();
          first?.focus();
        }
      }
    };
    document.addEventListener("keydown", onKey);
    return () => {
      root.style.overflow = previous;
      document.removeEventListener("keydown", onKey);
    };
  }, [open, close]);

  const items = [
    ...PRODUCT.map(({ href, label }) => ({ href, label })),
    ...PRIMARY,
    ...RESOURCES.map(({ href, label }) => ({ href, label })),
    { href: "/download", label: "Download" },
  ];

  return (
    <>
      <button
        ref={triggerRef}
        type="button"
        aria-expanded={open}
        aria-haspopup="dialog"
        aria-label="Open menu"
        onClick={() => setOpen(true)}
        className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-silver transition-colors hover:bg-white/[0.06] hover:text-white lg:hidden"
      >
        <Menu className="h-5 w-5" aria-hidden="true" />
      </button>
      <AnimatePresence>
        {open ? (
          <div className="fixed inset-0 z-50 lg:hidden">
            <motion.div
              className="absolute inset-0 bg-black/60 backdrop-blur-sm"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              onClick={close}
            />
            <motion.div
              ref={panelRef}
              role="dialog"
              aria-modal="true"
              aria-labelledby={titleId}
              className="absolute inset-y-0 right-0 flex w-[min(22rem,100%)] flex-col border-l border-line bg-navy p-5 shadow-2xl"
              initial={reduce ? { opacity: 0 } : { x: "100%" }}
              animate={reduce ? { opacity: 1 } : { x: 0 }}
              exit={reduce ? { opacity: 0 } : { x: "100%" }}
              transition={{ type: "spring", stiffness: 340, damping: 36 }}
            >
              <div className="flex items-center justify-between">
                <h2 id={titleId} className="text-sm font-medium text-silver">
                  Menu
                </h2>
                <button
                  type="button"
                  onClick={close}
                  aria-label="Close menu"
                  className="flex h-9 w-9 items-center justify-center rounded-full text-silver hover:bg-white/[0.06] hover:text-white"
                >
                  <X className="h-5 w-5" aria-hidden="true" />
                </button>
              </div>
              <ul className="mt-6 space-y-1">
                {items.map((item) => (
                  <li key={item.href}>
                    <Link
                      href={item.href}
                      onClick={() => setOpen(false)}
                      aria-current={isActive(pathname, item.href) ? "page" : undefined}
                      className={cn(
                        "block rounded-xl px-3 py-3 text-base transition-colors",
                        isActive(pathname, item.href) ? "bg-white/[0.07] text-white" : "text-silver hover:bg-white/[0.05] hover:text-white",
                      )}
                    >
                      {item.label}
                    </Link>
                  </li>
                ))}
              </ul>
              <div className="mt-auto grid gap-2 pt-6">
                <ButtonLink href={APP_LINKS.home} size="lg">
                  Open BuildBrief
                </ButtonLink>
                <ButtonLink href={APP_LINKS.signUp} variant="secondary" size="lg">
                  Start free
                </ButtonLink>
              </div>
            </motion.div>
          </div>
        ) : null}
      </AnimatePresence>
    </>
  );
}
