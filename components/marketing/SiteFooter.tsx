import Link from "next/link";
import { Logo } from "@/components/Logo";
import { CookiePreferencesButton } from "@/components/legal/CookieConsent";
import { SITE } from "@/lib/site";

const COLUMNS: { title: string; links: { href: string; label: string }[] }[] = [
  {
    title: "Product",
    links: [
      { href: "/#features", label: "Features" },
      { href: "/sample", label: "Sample blueprint" },
      { href: "/pricing", label: "Pricing" },
      { href: "/dashboard", label: "Dashboard" },
    ],
  },
  {
    title: "Company",
    links: [
      { href: "/about", label: "About BuildBrief" },
      { href: "/about#lumine-starworks", label: SITE.company },
      { href: "/support#contact", label: "Contact" },
      { href: "/support", label: "Support" },
    ],
  },
  {
    title: "Legal",
    links: [
      { href: "/privacy", label: "Privacy Policy" },
      { href: "/terms", label: "Terms of Service" },
      { href: "/refunds", label: "Refund Policy" },
      { href: "/cookies", label: "Cookie Policy" },
    ],
  },
];

const linkClass = "text-muted transition-colors hover:text-foreground";

/** The site-wide footer used on every public page. */
export function SiteFooter() {
  return (
    <footer className="border-t border-border py-12" aria-labelledby="site-footer-heading">
      <h2 id="site-footer-heading" className="sr-only">
        Site links
      </h2>
      <div className="mx-auto grid max-w-6xl gap-10 px-6 sm:grid-cols-2 lg:grid-cols-[1.4fr_1fr_1fr_1fr]">
        <div>
          <Logo wordmarkClassName="text-[15px]" />
          <p className="mt-3 max-w-xs text-sm text-muted">
            Turns your idea into a clear plan and a working prototype. Made by {SITE.company}.
          </p>
          <p className="mt-3 text-sm">
            <a href={`mailto:${SITE.supportEmail}`} className={linkClass}>
              {SITE.supportEmail}
            </a>
          </p>
        </div>
        {COLUMNS.map((column) => (
          <nav key={column.title} aria-label={column.title}>
            <p className="text-sm font-semibold text-foreground">{column.title}</p>
            <ul className="mt-3 space-y-2 text-sm">
              {column.links.map((link) => (
                <li key={link.href}>
                  <Link href={link.href} className={linkClass}>
                    {link.label}
                  </Link>
                </li>
              ))}
              {column.title === "Legal" && (
                <li>
                  <CookiePreferencesButton className={`${linkClass} text-left`} />
                </li>
              )}
            </ul>
          </nav>
        ))}
      </div>
      <p className="mx-auto mt-10 max-w-6xl px-6 text-xs text-muted">
        &copy; {new Date().getFullYear()} {SITE.company}. All rights reserved. BuildBrief is a product of{" "}
        {SITE.company}.
      </p>
    </footer>
  );
}
