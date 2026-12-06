import {
  ArrowRight,
  Code2,
  Download,
  Gamepad2,
  ListChecks,
  Smartphone,
  Sparkles,
  Volume2,
  Wand2,
} from "lucide-react";
import Image from "next/image";
import Link from "next/link";
import { ButtonLink } from "@/components/ui/Button";
import { MarketingHeader } from "@/components/marketing/MarketingHeader";
import { SiteFooter } from "@/components/marketing/SiteFooter";
import { createClient } from "@/lib/supabase/server";
import { PLANS } from "@/lib/plans";

const YOU_GET = [
  { icon: ListChecks, label: "A clear plan: features, screens, user flow and a build checklist" },
  { icon: Gamepad2, label: "A working prototype you can play, built from that plan" },
  { icon: Wand2, label: "Automatic checks that catch and fix common errors" },
  { icon: Smartphone, label: "Phone and desktop preview, plus the BuildBrief phone app" },
  { icon: Volume2, label: "Sound effects built in, with a mute button" },
  { icon: Download, label: "Download the app file and export the plan" },
];

const STEPS = [
  {
    title: "Describe your idea",
    body: "Tell BuildBrief what you want in plain words: an app, a website, a game, anything. No tech knowledge needed.",
  },
  {
    title: "Get your plan",
    body: "Usually within a minute or two, you get the main features, the screens and how people will use it, all laid out clearly. Edit anything you like.",
  },
  {
    title: "Hit Build and play",
    body: "One click turns your plan into a working prototype with sound, right in your browser. Rebuild for a fresh take any time.",
  },
];

const BUBBLES = [
  { left: "12%", top: "62%", size: 34, color: "#f472b6" },
  { left: "38%", top: "40%", size: 46, color: "#60a5fa" },
  { left: "66%", top: "58%", size: 30, color: "#34d399" },
  { left: "56%", top: "22%", size: 38, color: "#fbbf24" },
  { left: "20%", top: "26%", size: 26, color: "#a78bfa" },
  { left: "74%", top: "34%", size: 22, color: "#f87171" },
];

export default async function Home() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  return (
    <div className="flex min-h-full flex-col">
      <MarketingHeader isAuthed={!!user} />
      <main id="main" className="flex-1">

      {/* Hero */}
      <section className="relative overflow-hidden border-b border-border bg-radial-glow">
        <div className="absolute inset-0 bg-grid [mask-image:radial-gradient(ellipse_60%_50%_at_50%_0%,black_20%,transparent_80%)]" />
        <div className="relative mx-auto max-w-4xl px-6 pt-24 pb-16 text-center">
          <div className="animate-fade-up mx-auto mb-6 inline-flex items-center gap-2 rounded-full border border-border bg-surface px-3.5 py-1.5 text-xs font-medium text-muted">
            <Sparkles className="h-3.5 w-3.5 text-accent" />
            Describe it. Play it.
          </div>
          <h1 className="animate-fade-up text-4xl font-semibold tracking-tight text-gradient sm:text-6xl [animation-delay:80ms]">
            Turn your idea into a working app.
          </h1>
          <p className="animate-fade-up mx-auto mt-6 max-w-2xl text-balance text-lg text-muted [animation-delay:150ms]">
            Describe an app, website or game in your own words. BuildBrief&apos;s
            AI plans it out, then builds a working prototype you can play with,
            share and download.
          </p>
          <div className="animate-fade-up mt-9 flex flex-col items-center justify-center gap-3 sm:flex-row [animation-delay:220ms]">
            <ButtonLink href={user ? "/projects/new" : "/auth/sign-up"} size="lg">
              {user ? "Start a project" : "Start free"}
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </ButtonLink>
            <ButtonLink href="/sample" variant="secondary" size="lg">
              See a sample blueprint
            </ButtonLink>
          </div>
          <p className="animate-fade-up mt-4 text-sm text-muted [animation-delay:260ms]">
            Free plan: {PLANS.free.blueprintsPerDay} blueprints and {PLANS.free.buildsPerDay} app
            builds a day. No card needed.
          </p>
        </div>

        {/* Idea -> app visual (an illustration; real screenshots are further down) */}
        <div className="relative mx-auto max-w-4xl px-6 pb-24" aria-hidden="true">
          <div className="grid items-center gap-6 md:grid-cols-[1fr_auto_1fr]">
            <div className="animate-fade-up rounded-xl border border-border bg-surface p-5 text-left shadow-xl [animation-delay:280ms]">
              <p className="mb-3 text-xs font-medium uppercase tracking-wide text-muted-foreground">
                Your idea
              </p>
              <p className="text-sm leading-relaxed text-foreground">
                &ldquo;A relaxing game where colourful bubbles float up and
                you pop them for points. Golden bubbles give bonus points,
                and it gets a little faster over time.&rdquo;
              </p>
            </div>

            <ArrowRight className="mx-auto h-5 w-5 rotate-90 text-muted-foreground md:rotate-0" />

            <div className="animate-fade-up mx-auto w-full max-w-[240px] [animation-delay:340ms]">
              <div className="rounded-[2rem] border-[6px] border-neutral-800 bg-gradient-to-b from-sky-200 to-indigo-200 shadow-2xl">
                <div className="relative aspect-[9/16] overflow-hidden rounded-[1.6rem]">
                  <div className="flex items-center justify-between px-4 pt-4 text-[11px] font-semibold text-indigo-900">
                    <span>Bubble Pop</span>
                    <span>⭐ 1,240</span>
                  </div>
                  {BUBBLES.map((b, i) => (
                    <span
                      key={i}
                      className="absolute rounded-full shadow-inner"
                      style={{
                        left: b.left,
                        top: b.top,
                        width: b.size,
                        height: b.size,
                        background: `radial-gradient(circle at 30% 30%, white, ${b.color} 55%)`,
                        opacity: 0.9,
                      }}
                    />
                  ))}
                  <div className="absolute inset-x-4 bottom-4 rounded-full bg-white/80 py-1.5 text-center text-[11px] font-semibold text-indigo-900">
                    Tap to pop! 🫧
                  </div>
                </div>
              </div>
              <p className="mt-3 text-center text-xs text-muted-foreground">
                Illustration of a built game
              </p>
            </div>
          </div>
        </div>
      </section>

      {/* How it works */}
      <section id="how-it-works" className="border-b border-border py-24">
        <div className="mx-auto max-w-5xl px-6">
          <h2 className="text-center text-3xl font-semibold tracking-tight">
            How it works
          </h2>
          <p className="mx-auto mt-3 max-w-lg text-center text-muted">
            Three steps from &ldquo;what if&hellip;&rdquo; to something you can actually use.
          </p>
          <div className="mt-14 grid gap-8 md:grid-cols-3">
            {STEPS.map((step, i) => (
              <div key={step.title} className="relative">
                <div className="mb-4 flex h-9 w-9 items-center justify-center rounded-lg border border-border-strong bg-surface text-sm font-semibold text-accent">
                  {i + 1}
                </div>
                <h3 className="text-base font-semibold">{step.title}</h3>
                <p className="mt-2 text-sm leading-relaxed text-muted">
                  {step.body}
                </p>
              </div>
            ))}
          </div>
        </div>
      </section>

      {/* What you get */}
      <section id="features" className="scroll-mt-16 border-b border-border py-24">
        <div className="mx-auto max-w-5xl px-6">
          <h2 className="text-center text-3xl font-semibold tracking-tight">
            What you get
          </h2>
          <p className="mx-auto mt-3 max-w-lg text-center text-muted">
            One idea in: a plan and a working prototype out.
          </p>
          <div className="mt-12 grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
            {YOU_GET.map(({ icon: Icon, label }) => (
              <div
                key={label}
                className="flex items-center gap-3 rounded-lg border border-border bg-surface px-4 py-3.5 transition-colors hover:border-border-strong"
              >
                <div className="flex h-8 w-8 shrink-0 items-center justify-center rounded-md bg-background-elevated text-accent">
                  <Icon className="h-4 w-4" aria-hidden="true" />
                </div>
                <span className="text-sm text-foreground">{label}</span>
              </div>
            ))}
          </div>
          <p className="mx-auto mt-10 flex max-w-xl items-start justify-center gap-2 text-center text-sm text-muted">
            <Code2 className="mt-0.5 h-4 w-4 shrink-0 text-accent" aria-hidden="true" />
            Are you a developer? Every project also includes a full technical
            plan and ready-made files for AI coding tools, tucked away until
            you need them.
          </p>
        </div>
      </section>

      {/* Real screenshots */}
      <section className="border-b border-border py-24" aria-labelledby="screens-heading">
        <div className="mx-auto max-w-5xl px-6">
          <h2 id="screens-heading" className="text-center text-3xl font-semibold tracking-tight">
            See it in action
          </h2>
          <p className="mx-auto mt-3 max-w-lg text-center text-muted">
            Real screens from the BuildBrief phone app.
          </p>
          <div className="mt-12 grid items-start gap-8 sm:grid-cols-2">
            <figure className="mx-auto max-w-[270px]">
              <Image
                src="/screenshots/blueprint.webp"
                alt="A Bubble Pop Garden project in BuildBrief showing its build progress, an Open my app button, and the plan's 'What it is', 'The goal' and 'Who it's for' sections."
                width={540}
                height={997}
                className="rounded-2xl border border-border shadow-2xl"
              />
              <figcaption className="mt-3 text-center text-sm text-muted">A generated blueprint</figcaption>
            </figure>
            <figure className="mx-auto max-w-[270px]">
              <Image
                src="/screenshots/built-app.webp"
                alt="The Bubble Pop Garden game that BuildBrief built, running on a phone with a score, lives and level counter and floating bubbles."
                width={540}
                height={997}
                className="rounded-2xl border border-border shadow-2xl"
              />
              <figcaption className="mt-3 text-center text-sm text-muted">The prototype it built</figcaption>
            </figure>
          </div>
        </div>
      </section>

      {/* Straight answers */}
      <section className="border-b border-border py-24" aria-labelledby="faq-heading">
        <div className="mx-auto max-w-3xl px-6">
          <h2 id="faq-heading" className="text-center text-3xl font-semibold tracking-tight">
            Good to know
          </h2>
          <dl className="mt-10 space-y-4">
            {[
              {
                q: "Is it really AI?",
                a: "Yes. Blueprints and apps are generated by Anthropic's Claude from what you describe. Results differ every time, and AI can make mistakes, so check anything important.",
              },
              {
                q: "Is the app ready to launch?",
                a: "It's a working prototype: great for trying an idea, showing friends or handing to a developer. Real launches need testing, security and polish; your blueprint includes a plan and files for that.",
              },
              {
                q: "What does it cost?",
                a: `Free gives you ${PLANS.free.blueprintsPerDay} blueprints and ${PLANS.free.buildsPerDay} app builds a day. Pro and Pro+ are monthly plans with higher limits, and you can cancel any time.`,
              },
              {
                q: "What happens to my ideas?",
                a: "They stay private to your account. They're sent to our AI provider only to generate your results, and can't be used to train its models. You can download or delete everything at any time.",
              },
            ].map((item) => (
              <div key={item.q} className="rounded-xl border border-border bg-surface p-5">
                <dt className="font-medium">{item.q}</dt>
                <dd className="mt-1.5 text-sm text-muted">{item.a}</dd>
              </div>
            ))}
          </dl>
          <p className="mt-6 text-center text-sm text-muted">
            More answers on the <Link href="/pricing" className="text-accent underline">Pricing</Link> and{" "}
            <Link href="/support" className="text-accent underline">Support</Link> pages.
          </p>
        </div>
      </section>

      {/* Final CTA */}
      <section className="bg-radial-glow py-24">
        <div className="mx-auto max-w-2xl px-6 text-center">
          <h2 className="text-3xl font-semibold tracking-tight">
            Your next idea deserves to exist.
          </h2>
          <p className="mt-3 text-muted">
            Describe it, and you could be playing a prototype in a few minutes.
          </p>
          <div className="mt-8">
            <ButtonLink href={user ? "/projects/new" : "/auth/sign-up"} size="lg">
              {user ? "Start a project" : "Start free"}
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </ButtonLink>
          </div>
        </div>
      </section>
      </main>

      <SiteFooter />
    </div>
  );
}
