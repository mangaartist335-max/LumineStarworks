import Link from "next/link";
import { Menu } from "lucide-react";
import { Logo } from "@/components/Logo";
import { ButtonLink } from "@/components/ui/Button";

const NAV = [
  { href: "/#features", label: "Features" },
  { href: "/sample", label: "Sample blueprint" },
  { href: "/pricing", label: "Pricing" },
  { href: "/support", label: "Support" },
];

export function MarketingHeader({ isAuthed }: { isAuthed: boolean }) {
  return (
    <header className="sticky top-0 z-40 border-b border-border bg-background/80 backdrop-blur-md">
      <div className="mx-auto flex h-16 max-w-6xl items-center justify-between gap-3 px-4 sm:px-6">
        <Link href="/" className="flex items-center" aria-label="BuildBrief home">
          <Logo wordmarkClassName="text-[15px]" />
        </Link>
        <nav aria-label="Main" className="hidden items-center gap-7 text-sm text-muted md:flex">
          {NAV.map((item) => (
            <Link key={item.href} href={item.href} className="transition-colors hover:text-foreground">
              {item.label}
            </Link>
          ))}
        </nav>
        <div className="flex items-center gap-1.5 sm:gap-3">
          {isAuthed ? (
            <ButtonLink href="/dashboard" size="sm">
              Go to dashboard
            </ButtonLink>
          ) : (
            <>
              {/* Shown on phones too (from 360px wide), so returning customers
                  don't have to open the menu to sign in. */}
              <ButtonLink href="/auth/sign-in" variant="ghost" size="sm" className="hidden px-2.5 min-[360px]:inline-flex sm:px-3">
                Sign in
              </ButtonLink>
              <ButtonLink href="/auth/sign-up" size="sm">
                Start free
              </ButtonLink>
            </>
          )}
          {/* Small screens: the same links in a simple disclosure menu. */}
          <details className="relative md:hidden">
            <summary
              className="flex h-8 w-8 cursor-pointer list-none items-center justify-center rounded-md text-muted hover:bg-surface hover:text-foreground [&::-webkit-details-marker]:hidden"
              aria-label="Menu"
            >
              <Menu className="h-5 w-5" aria-hidden="true" />
            </summary>
            <nav
              aria-label="Main"
              className="absolute right-0 mt-2 w-52 rounded-lg border border-border-strong bg-surface p-1.5 shadow-xl"
            >
              {NAV.map((item) => (
                <Link
                  key={item.href}
                  href={item.href}
                  className="block rounded-md px-3 py-2 text-sm text-foreground hover:bg-surface-hover"
                >
                  {item.label}
                </Link>
              ))}
              {!isAuthed && (
                <Link
                  href="/auth/sign-in"
                  className="block rounded-md px-3 py-2 text-sm text-foreground hover:bg-surface-hover"
                >
                  Sign in
                </Link>
              )}
            </nav>
          </details>
        </div>
      </div>
    </header>
  );
}
