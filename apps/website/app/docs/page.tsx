import type { Metadata } from "next";
import Link from "next/link";
import type { ReactNode } from "react";
import { PageHero } from "@/components/PageHero";
import { Container } from "@/components/ui/Section";
import { PLANS } from "@/config/pricing";
import { DocsSearch } from "@/components/DocsSearch";
import { APP_LINKS, SITE } from "@/config/site";

export const metadata: Metadata = {
  title: "Documentation",
  description: "How to use BuildBrief: describe an idea, read and edit your blueprint, build and play your app, fix errors, export files and manage your plan.",
  alternates: { canonical: "/docs" },
};

const [free, pro, proPlus] = PLANS;

const SECTIONS: { id: string; title: string; body: ReactNode }[] = [
  {
    id: "getting-started",
    title: "Getting started",
    body: (
      <>
        <p>
          BuildBrief runs in your browser, so there&apos;s nothing to install. Open{" "}
          <a href={APP_LINKS.signUp}>BuildBrief</a> and create a free account with your email and a password, then confirm your email from the
          link we send. You need to be 16 or older to create an account.
        </p>
        <p>
          After signing in you land on your dashboard, which lists your projects and their status: <em>Planning</em>, <em>Ready to build</em>,{" "}
          <em>Building</em> or <em>Completed</em>.
        </p>
      </>
    ),
  },
  {
    id: "describe",
    title: "Describe your idea",
    body: (
      <>
        <p>Select New project and fill in a short form:</p>
        <ul>
          <li>
            <strong>Name</strong> and <strong>What kind of thing is it?</strong> (for example Game, Website, Mobile App, Productivity App or Business
            App).
          </li>
          <li>
            <strong>Describe your idea</strong> in your own words: what it does, the main things people can do, and anything that makes it special.
          </li>
          <li>
            <strong>Who is it for?</strong> One line about the people who&apos;ll use it.
          </li>
          <li>
            <strong>Anything else?</strong> (optional) such as a style, dark mode or working offline.
          </li>
          <li>
            <strong>For developers</strong> (optional): a preferred technology, or leave it empty and BuildBrief chooses.
          </li>
        </ul>
        <p>
          Tip: specific beats long. &ldquo;Tap to jump over cacti, earn coins, unlock skins&rdquo; gives a better result than a page of general
          wishes. If a build keeps failing, try a shorter, simpler description.
        </p>
      </>
    ),
  },
  {
    id: "blueprint",
    title: "Your blueprint",
    body: (
      <>
        <p>
          BuildBrief&apos;s AI (Anthropic&apos;s Claude) writes your blueprint, usually within a minute or two. It includes the project overview, goal
          and audience, main features with priorities and ideas for later, every screen, the user flow, a tech stack and database plan, a
          two-day build plan with a checklist, and ready-made files for AI coding tools.
        </p>
        <p>
          You can rename your project and edit the plan as your idea changes. Regenerating a blueprint counts as one blueprint from your daily
          allowance. See a <a href={APP_LINKS.sampleBlueprint}>full sample blueprint</a>.
        </p>
      </>
    ),
  },
  {
    id: "build-and-play",
    title: "Build and play your app",
    body: (
      <>
        <p>
          Select <strong>Build App</strong> to turn your blueprint into a working prototype. It usually takes a minute or two. Then select{" "}
          <strong>Open my app</strong> to play it right in BuildBrief.
        </p>
        <ul>
          <li>Switch between phone and desktop size to see how it looks on each.</li>
          <li>Built apps include sound effects, with a mute button.</li>
          <li>Restart the app any time, or Rebuild for a fresh take (a rebuild counts as one app build).</li>
        </ul>
      </>
    ),
  },
  {
    id: "fix-it",
    title: "Fix errors with Fix it for me",
    body: (
      <>
        <p>
          While your app is built, BuildBrief runs automatic checks that catch and fix common errors. If your app still runs into a problem, you&apos;ll
          see <strong>Fix it for me</strong>. BuildBrief repairs the app, usually in about a minute. Each fix counts as one app build.
        </p>
      </>
    ),
  },
  {
    id: "export",
    title: "Download and export",
    body: (
      <>
        <ul>
          <li>
            <strong>Download the app</strong> as a single HTML file you can open in any browser or share.
          </li>
          <li>
            <strong>Download the plan</strong> as a Markdown file (<code>your-project-buildbrief.md</code>).
          </li>
          <li>
            Download <code>CLAUDE.md</code> and <code>AGENTS.md</code> to continue building with AI coding tools.
          </li>
        </ul>
        <p>Exporting and downloading are unlimited on every plan.</p>
      </>
    ),
  },
  {
    id: "devices",
    title: "Use BuildBrief on any device",
    body: (
      <>
        <p>
          Your account works everywhere: projects, blueprints, built apps and checklist progress sync automatically. You can install the web app
          for quick access: in Edge or Chrome select <strong>Install app</strong>; in Safari on a Mac choose <strong>File → Add to Dock</strong>; on
          iPhone and iPad tap <strong>Share → Add to Home Screen</strong>; on Android tap <strong>⋮ → Add to Home screen</strong>.
        </p>
        <p>
          A native Android app is being prepared, and a downloadable Windows installer isn&apos;t released yet. The <Link href="/download">Download
          page</Link> always shows what&apos;s available.
        </p>
      </>
    ),
  },
  {
    id: "windows",
    title: "BuildBrief for Windows",
    body: (
      <>
        <p>
          BuildBrief for Windows is available as early access from the <Link href="/download">Download page</Link>, with its version, size
          and checksum. It isn&apos;t code-signed yet, so your browser may stop the download at first (choose Download suspicious file or
          Keep in its downloads list), and Windows may show &ldquo;Windows protected your PC&rdquo;: select More info, then Run anyway. A signed version will arrive as an update. You can also install BuildBrief from Microsoft Edge or Google Chrome (select
          Install app).
        </p>
        <h3>Requirements</h3>
        <ul>
          <li>Windows 10 or Windows 11, 64-bit, and an internet connection.</li>
          <li>The Microsoft Edge WebView2 Runtime. It&apos;s built into Windows 11, and setup installs it from Microsoft if it&apos;s missing.</li>
        </ul>
        <h3>Installing</h3>
        <p>
          Open the downloaded <code>BuildBrief-Setup</code> file and follow the wizard: accept the terms, choose a folder and your shortcuts,
          then select Install. It installs just for you, so it doesn&apos;t need administrator rights.
        </p>
        <h3>Updating</h3>
        <p>
          BuildBrief checks for updates when it starts (you can turn this off in Settings → Updates) and asks before installing. Updates are
          checked against BuildBrief&apos;s signing key first.
        </p>
        <h3>Uninstalling</h3>
        <p>
          Open Windows Settings → Apps → Installed apps, find BuildBrief and select Uninstall. Your projects stay in your account, and
          files you exported stay in your exports folder.
        </p>
      </>
    ),
  },
  {
    id: "plans",
    title: "Plans and daily allowances",
    body: (
      <>
        <p>
          Every plan has a daily allowance that refills on a rolling 24-hour basis: Free includes {free.blueprintsPerDay} blueprints and{" "}
          {free.buildsPerDay} app builds, Pro {pro.blueprintsPerDay} and {pro.buildsPerDay}, and Pro+ {proPlus.blueprintsPerDay} and{" "}
          {proPlus.buildsPerDay}. A new or regenerated blueprint counts as one blueprint; Build App, Rebuild and Fix it for me each count as one app
          build. Everything else is unlimited.
        </p>
        <p>
          Upgrade, switch or cancel in the app under Settings → Plan &amp; billing → Manage billing. See <Link href="/pricing">Pricing</Link>.
        </p>
      </>
    ),
  },
  {
    id: "account",
    title: "Your account and data",
    body: (
      <>
        <ul>
          <li>
            <strong>Forgot your password?</strong> Tap &ldquo;Forgot password?&rdquo; on the sign-in screen for a reset link.
          </li>
          <li>
            <strong>Get a copy of your data:</strong> Settings → Your data → Download my data.
          </li>
          <li>
            <strong>Delete your account:</strong> Settings → Delete account. This permanently deletes your account and projects, and cancels any plan.
          </li>
        </ul>
        <p>
          Your ideas stay private to your account. They&apos;re sent to Anthropic only to generate your results and aren&apos;t used to train its models.
          Read the <a href={APP_LINKS.privacy}>Privacy Policy</a>.
        </p>
      </>
    ),
  },
  {
    id: "help",
    title: "Still stuck?",
    body: (
      <p>
        Visit the <Link href="/support">help center</Link> or email <a href={`mailto:${SITE.supportEmail}`}>{SITE.supportEmail}</a>.
      </p>
    ),
  },
];

export default function DocsPage() {
  return (
    <>
      <PageHero eyebrow="Documentation" title="BuildBrief guide" description="Everything you need, from your first idea to a finished prototype." />
      <section className="py-14 sm:py-20" aria-label="Guide">
        <Container wide className="grid gap-10 lg:grid-cols-[220px_1fr] lg:gap-16">
          <nav aria-label="On this page" className="lg:sticky lg:top-24 lg:self-start">
            <DocsSearch />
            <p className="mt-6 text-xs font-medium tracking-wide text-silver uppercase">On this page</p>
            <ol className="mt-3 flex flex-wrap gap-2 lg:flex-col lg:gap-1">
              {SECTIONS.map((s) => (
                <li key={s.id} data-doc-link={s.id}>
                  <a
                    href={`#${s.id}`}
                    className="block rounded-lg px-2.5 py-1.5 text-sm text-silver transition-colors hover:bg-white/[0.05] hover:text-white max-lg:border max-lg:border-line"
                  >
                    {s.title}
                  </a>
                </li>
              ))}
            </ol>
          </nav>
          <div className="min-w-0 space-y-14" id="doc-sections">
            {SECTIONS.map((s) => (
              <article key={s.id} id={s.id} data-doc-section aria-labelledby={`${s.id}-title`} className="scroll-mt-24">
                <h2 id={`${s.id}-title`} className="text-2xl font-semibold tracking-tight">
                  {s.title}
                </h2>
                <div className="prose-docs mt-4 max-w-3xl space-y-4 text-[15px] leading-relaxed text-silver">{s.body}</div>
              </article>
            ))}
          </div>
        </Container>
      </section>
    </>
  );
}
