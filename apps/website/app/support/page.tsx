import { BookOpen, Download, Mail, MessageCircleQuestion } from "lucide-react";
import type { Metadata } from "next";
import Link from "next/link";
import { FAQSection } from "@/components/FAQSection";
import { PageHero } from "@/components/PageHero";
import { Reveal, Stagger } from "@/components/motion/Reveal";
import { Container, SectionHeading } from "@/components/ui/Section";
import { SUPPORT_FAQ } from "@/config/faq";
import { getPlatforms } from "@/config/platforms";
import { APP_LINKS, SITE } from "@/config/site";

export const metadata: Metadata = {
  title: "Support",
  description: "Help with BuildBrief: installation on every platform, common questions, your account and data, and how to contact us.",
  alternates: { canonical: "/support" },
};

export default async function SupportPage() {
  const platforms = await getPlatforms();
  return (
    <>
      <PageHero eyebrow="Help center" title="How can we help?" description="Answers to common questions, installation help for every device, and a real person on email.">
        <form action="/docs" method="get" role="search" className="mx-auto mt-8 flex max-w-lg gap-2">
          <label htmlFor="help-search" className="sr-only">
            Search the guide
          </label>
          <input
            id="help-search"
            name="q"
            type="search"
            required
            placeholder="Search the guide, e.g. export or password"
            className="min-w-0 flex-1 rounded-full border border-line-strong bg-white/[0.04] px-4 py-2.5 text-sm text-white placeholder:text-silver/80"
          />
          <button type="submit" className="rounded-full bg-white px-5 text-sm font-medium text-midnight hover:bg-white/90">
            Search
          </button>
        </form>
      </PageHero>

      <section className="py-14 sm:py-16" aria-label="Ways to get help">
        <Container>
          <Stagger className="grid gap-4 sm:grid-cols-3">
            <a href={`mailto:${SITE.supportEmail}`} className="rounded-2xl border border-line bg-surface p-5 transition-colors hover:border-line-strong">
              <Mail className="h-5 w-5 text-lavender" aria-hidden="true" />
              <p className="mt-3 font-semibold">Email us</p>
              <p className="mt-1 text-sm break-all text-silver">{SITE.supportEmail}</p>
            </a>
            <Link href="/docs" className="rounded-2xl border border-line bg-surface p-5 transition-colors hover:border-line-strong">
              <BookOpen className="h-5 w-5 text-lavender" aria-hidden="true" />
              <p className="mt-3 font-semibold">Read the guide</p>
              <p className="mt-1 text-sm text-silver">From your first idea to a finished prototype.</p>
            </Link>
            <Link href="/download" className="rounded-2xl border border-line bg-surface p-5 transition-colors hover:border-line-strong">
              <Download className="h-5 w-5 text-lavender" aria-hidden="true" />
              <p className="mt-3 font-semibold">Download center</p>
              <p className="mt-1 text-sm text-silver">What&apos;s available on each platform.</p>
            </Link>
          </Stagger>
        </Container>
      </section>

      <section id="installation" className="border-t border-line py-20" aria-labelledby="install-title">
        <Container>
          <SectionHeading id="install-title" eyebrow="Installation" title="Install BuildBrief on your device" description="BuildBrief runs in your browser. Installing it gives it its own window or home-screen icon." />
          <Stagger className="mt-12 grid gap-4 md:grid-cols-2 lg:grid-cols-3">
            {platforms.map((p) => (
              <div key={p.id} className="rounded-2xl border border-line bg-surface p-5">
                <h3 className="font-semibold">{p.label}</h3>
                <ol className="mt-3 list-decimal space-y-1.5 pl-5 text-sm text-silver">
                  {p.webSteps.map((step) => (
                    <li key={step}>{step}</li>
                  ))}
                </ol>
                <p className="mt-3 text-xs text-silver">{p.nativeNote}</p>
              </div>
            ))}
          </Stagger>
          <Reveal className="mt-6 rounded-2xl border border-line bg-white/[0.02] p-5 text-sm text-silver">
            <p>
              <span className="font-medium text-white">Don&apos;t see Install app?</span> Make sure you&apos;re using a current version of Edge, Chrome or
              Safari, and that you&apos;re on the BuildBrief app itself ({APP_LINKS.home.replace("https://", "")}). In Firefox on a computer, use
              BuildBrief in a normal tab.
            </p>
          </Reveal>
        </Container>
      </section>

      <section className="border-t border-line py-20" aria-labelledby="support-faq-title">
        <Container className="max-w-3xl">
          <SectionHeading id="support-faq-title" eyebrow="FAQ" title="Common questions" />
          <Reveal className="mt-10">
            <FAQSection items={SUPPORT_FAQ} />
          </Reveal>
          <div className="mt-8 flex gap-3 rounded-2xl border border-line bg-surface p-5 text-sm text-silver">
            <MessageCircleQuestion className="mt-0.5 h-5 w-5 shrink-0 text-lavender" aria-hidden="true" />
            <p>
              Still need help? Email <a href={`mailto:${SITE.supportEmail}`} className="text-white underline underline-offset-4">{SITE.supportEmail}</a>{" "}
              with what you were doing and what you saw. Legal details are in the{" "}
              <a href={APP_LINKS.privacy} className="text-white underline underline-offset-4">
                Privacy Policy
              </a>{" "}
              and{" "}
              <a href={APP_LINKS.terms} className="text-white underline underline-offset-4">
                Terms
              </a>
              .
            </p>
          </div>
        </Container>
      </section>
    </>
  );
}
