import { Check, Code2, Download, FileCode2, Gamepad2, ListChecks, Pencil, Smartphone, Sparkles, Volume2, Wand2 } from "lucide-react";
import type { Metadata } from "next";
import Image from "next/image";
import type { ReactNode } from "react";
import { FeatureShowcase } from "@/components/FeatureShowcase";
import { FinalCTA } from "@/components/FinalCTA";
import { PageHero } from "@/components/PageHero";
import { Reveal, Stagger } from "@/components/motion/Reveal";
import { ButtonLink } from "@/components/ui/Button";
import { Container, Eyebrow, SectionHeading } from "@/components/ui/Section";
import { APP_LINKS } from "@/config/site";
import { cn } from "@/lib/cn";

export const metadata: Metadata = {
  title: "Features",
  description:
    "AI-written project blueprints, one-click working prototypes, automatic error checks with Fix it for me, phone and desktop previews, exports, and a phone app on the way.",
  alternates: { canonical: "/features" },
};

const BLUEPRINT_PARTS = [
  "Project overview, goal and who it's for",
  "Main features with priorities, plus ideas for later",
  "Every screen with its components and interactions",
  "The user flow, step by step",
  "Suggested tech stack and database plan",
  "Project structure and UI components",
  "A two-day build plan and definition of done",
  "Architecture, API, testing and deployment notes",
  "A prompt and CLAUDE.md / AGENTS.md files for AI coding tools",
];

function Split({
  eyebrow,
  title,
  children,
  image,
  imageAlt,
  reverse,
  phone,
}: {
  eyebrow: string;
  title: string;
  children: ReactNode;
  image: string;
  imageAlt: string;
  reverse?: boolean;
  phone?: boolean;
}) {
  return (
    <div className={cn("grid items-center gap-10 lg:grid-cols-2 lg:gap-16", reverse && "lg:[&>*:first-child]:order-2")}>
      <Reveal>
        <Eyebrow>{eyebrow}</Eyebrow>
        <h2 className="mt-4 text-3xl font-semibold tracking-[-0.03em] text-balance sm:text-4xl">{title}</h2>
        <div className="mt-5 space-y-4 text-silver">{children}</div>
      </Reveal>
      <Reveal delay={0.1} className="relative">
        <div className="absolute inset-x-0 -inset-y-8 -z-10 rounded-[2rem] bg-[radial-gradient(50%_50%_at_50%_50%,rgba(116,68,227,0.28),transparent)] blur-2xl" aria-hidden="true" />
        {phone ? (
          <div className="mx-auto w-64 rounded-[2.2rem] border-[6px] border-[#1c1f2e] shadow-2xl">
            <Image src={image} alt={imageAlt} width={540} height={960} sizes="256px" className="rounded-[1.8rem]" />
          </div>
        ) : (
          <div className="glow-border overflow-hidden rounded-2xl bg-navy shadow-2xl">
            <Image src={image} alt={imageAlt} width={1600} height={900} sizes="(min-width: 1024px) 560px, 100vw" className="w-full" />
          </div>
        )}
      </Reveal>
    </div>
  );
}

function Bullets({ items }: { items: { icon: typeof Check; text: string }[] }) {
  return (
    <ul className="space-y-3">
      {items.map(({ icon: Icon, text }) => (
        <li key={text} className="flex gap-3 text-[15px] text-white/90">
          <Icon className="mt-0.5 h-5 w-5 shrink-0 text-lavender" aria-hidden="true" />
          {text}
        </li>
      ))}
    </ul>
  );
}

export default function FeaturesPage() {
  return (
    <>
      <PageHero
        eyebrow="Features"
        title="Everything between an idea and a working app"
        description="BuildBrief plans your idea with AI, builds a playable prototype from that plan, and keeps it all organised across the web and your phone."
      >
        <div className="flex flex-col justify-center gap-3 sm:flex-row">
          <ButtonLink href={APP_LINKS.signUp} size="lg">
            Start free
          </ButtonLink>
          <ButtonLink href="/playground" variant="secondary" size="lg">
            Try the playground
          </ButtonLink>
        </div>
      </PageHero>

      <section className="py-24 sm:py-28" aria-label="Feature details">
        <Container wide className="space-y-28 sm:space-y-36">
          <Split
            eyebrow="AI-powered project planning"
            title="A structured blueprint, written from your own words"
            image="/screens/desktop-blueprint.webp"
            imageAlt="A BuildBrief blueprint showing progress through planning, ready to build, building and completed."
          >
            <p>
              Describe your idea: what it is, who it&apos;s for, anything you already know. BuildBrief&apos;s AI (Anthropic&apos;s Claude) writes a
              complete project blueprint, usually within a minute or two.
            </p>
            <ul className="grid gap-2 text-sm sm:grid-cols-2">
              {BLUEPRINT_PARTS.map((part) => (
                <li key={part} className="flex gap-2 text-white/90">
                  <Check className="mt-0.5 h-4 w-4 shrink-0 text-success" aria-hidden="true" />
                  {part}
                </li>
              ))}
            </ul>
          </Split>

          <Split
            reverse
            eyebrow="Interactive application creation"
            title="One click from plan to playable prototype"
            image="/screens/desktop-play-your-app.webp"
            imageAlt="A built game playing inside BuildBrief, with phone and desktop preview, restart and download buttons."
          >
            <Bullets
              items={[
                { icon: Gamepad2, text: "Build App turns your blueprint into a working single-file app you can play right away." },
                { icon: Smartphone, text: "Preview it at phone or desktop size, and restart it any time." },
                { icon: Volume2, text: "Sound effects are built in, with a mute button." },
                { icon: Sparkles, text: "Rebuild for a fresh take whenever you like." },
              ]}
            />
          </Split>

          <Split
            eyebrow="AI-assisted improvements"
            title="Automatic checks, and Fix it for me"
            image="/screens/desktop-dashboard.webp"
            imageAlt="The BuildBrief dashboard listing projects with their status."
          >
            <Bullets
              items={[
                { icon: Wand2, text: "While an app is built, BuildBrief runs automatic checks that catch and fix common errors." },
                { icon: Wand2, text: "If your app still hits an error, Fix it for me repairs it, usually in about a minute." },
                { icon: Pencil, text: "Edit your blueprint and rename projects as your idea evolves." },
                { icon: ListChecks, text: "Track progress from planning to completed with a build checklist." },
              ]}
            />
          </Split>

          <Split
            reverse
            phone
            eyebrow="Project organisation"
            title="Your projects, on the web and on your phone"
            image="/screens/phone-project.webp"
            imageAlt="A project open in the BuildBrief phone app with Overview, Build App, Features and Tasks tabs."
          >
            <p>
              Your projects, blueprints, built apps and checklist progress belong to your account, so they&apos;re there on any device you sign in
              on. The BuildBrief phone app shown here is being prepared for app stores and syncs with the website.
            </p>
            <Bullets
              items={[
                { icon: Smartphone, text: "The phone app adds ready-made templates to start projects from." },
                { icon: ListChecks, text: "Pick up where you left off on any device." },
              ]}
            />
          </Split>

          <Split
            eyebrow="Project exporting"
            title="Take your work anywhere"
            image="/screens/desktop-sample-blueprint.webp"
            imageAlt="BuildBrief's sample blueprint page."
          >
            <Bullets
              items={[
                { icon: Download, text: "Download your built app as a single HTML file to keep or share." },
                { icon: Download, text: "Export the full blueprint as a Markdown file." },
                { icon: FileCode2, text: "Download ready-made CLAUDE.md and AGENTS.md files for AI coding tools." },
                { icon: Code2, text: "Hand the plan to a developer to turn your prototype into a production app." },
              ]}
            />
          </Split>
        </Container>
      </section>

      <section className="border-t border-line py-24 sm:py-28" aria-labelledby="glance-title">
        <Container wide>
          <SectionHeading id="glance-title" eyebrow="At a glance" title="The whole toolkit" />
          <div className="mt-14">
            <FeatureShowcase />
          </div>
        </Container>
      </section>

      <section className="border-t border-line py-20" aria-labelledby="honest-title">
        <Container className="max-w-3xl">
          <Reveal className="rounded-3xl border border-line bg-surface p-6 sm:p-8">
            <h2 id="honest-title" className="text-xl font-semibold">
              Good to know
            </h2>
            <Stagger className="mt-4 space-y-3 text-sm text-silver">
              <p>Built apps are prototypes: great for trying an idea or showing it to others. A real launch needs testing, security and polish.</p>
              <p>AI results differ every time and can contain mistakes, so check anything important.</p>
              <p>There&apos;s no built-in code editor; developers can download the app file and the AI coding files to keep going.</p>
            </Stagger>
          </Reveal>
        </Container>
      </section>

      <FinalCTA />
    </>
  );
}
