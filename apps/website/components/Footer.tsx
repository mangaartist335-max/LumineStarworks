import Link from "next/link";
import { LogoMark } from "@/components/Logo";
import { SmartLink } from "@/components/ui/Button";
import { APP_LINKS, SITE } from "@/config/site";

const COLUMNS = [
  {
    title: "Product",
    links: [
      { href: "/features", label: "Features" },
      { href: "/playground", label: "Playground" },
      { href: "/showcase", label: "Showcase" },
      { href: "/pricing", label: "Pricing" },
      { href: "/download", label: "Download" },
    ],
  },
  {
    title: "Resources",
    links: [
      { href: "/docs", label: "Documentation" },
      { href: "/docs#getting-started", label: "Getting started" },
      { href: "/changelog", label: "Changelog" },
      { href: APP_LINKS.sampleBlueprint, label: "Sample blueprint" },
    ],
  },
  {
    title: "Support",
    links: [
      { href: "/support", label: "Help center" },
      { href: "/support#installation", label: "Installation help" },
      { href: `mailto:${SITE.supportEmail}`, label: "Contact" },
    ],
  },
  {
    title: "Company & legal",
    links: [
      { href: APP_LINKS.about, label: SITE.company },
      { href: APP_LINKS.privacy, label: "Privacy Policy" },
      { href: APP_LINKS.terms, label: "Terms of Service" },
      { href: APP_LINKS.terms, label: "Software license" },
      { href: APP_LINKS.refunds, label: "Refund Policy" },
      { href: APP_LINKS.cookies, label: "Cookies" },
    ],
  },
];

export function Footer() {
  return (
    <footer className="relative border-t border-line bg-midnight">
      <div className="mx-auto grid w-full max-w-7xl gap-10 px-4 py-14 sm:px-6 sm:grid-cols-2 lg:grid-cols-[1.4fr_repeat(4,1fr)]">
        <div>
          <Link href="/" className="inline-flex items-center gap-2.5 rounded-lg" aria-label="BuildBrief home">
            <LogoMark />
            <span className="text-[15px] font-semibold tracking-tight">BuildBrief</span>
          </Link>
          <p className="mt-4 max-w-xs text-sm text-silver">{SITE.tagline} From your first idea to a working prototype.</p>
          <p className="mt-6 text-sm text-silver">
            Questions?{" "}
            <a href={`mailto:${SITE.supportEmail}`} className="text-white underline decoration-white/30 underline-offset-4 hover:decoration-white">
              {SITE.supportEmail}
            </a>
          </p>
        </div>
        {COLUMNS.map((column) => (
          <div key={column.title}>
            <h2 className="text-sm font-medium text-white">{column.title}</h2>
            <ul className="mt-4 space-y-2.5">
              {column.links.map((link) => (
                <li key={link.label}>
                  <SmartLink href={link.href} className="text-sm text-silver transition-colors hover:text-white">
                    {link.label}
                  </SmartLink>
                </li>
              ))}
            </ul>
          </div>
        ))}
      </div>
      <div className="border-t border-line">
        <div className="mx-auto flex w-full max-w-7xl flex-col gap-2 px-4 py-6 text-xs text-silver sm:flex-row sm:items-center sm:justify-between sm:px-6">
          <p>
            A <span className="text-white">{SITE.company}</span> product. © {new Date().getFullYear()} {SITE.company}.
          </p>
          <p>BuildBrief uses AI (Anthropic&apos;s Claude) to write blueprints and build apps. AI can make mistakes.</p>
        </div>
      </div>
    </footer>
  );
}
