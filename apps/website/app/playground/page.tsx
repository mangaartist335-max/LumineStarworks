import type { Metadata } from "next";
import { InteractivePlayground } from "@/components/InteractivePlayground";
import { PageHero } from "@/components/PageHero";
import { Container } from "@/components/ui/Section";

export const metadata: Metadata = {
  title: "Playground",
  description: "Try BuildBrief's Describe → Plan → Play workflow with prebuilt example apps, games and websites. No account needed.",
  alternates: { canonical: "/playground" },
};

export default function PlaygroundPage() {
  return (
    <>
      <PageHero
        eyebrow="Interactive playground"
        title="Describe it. Plan it. Play it."
        description="Choose an example idea, explore the blueprint BuildBrief would write for it, then play the app. Everything here is a prebuilt example, so it's instant and nothing you type leaves the page."
      />
      <section className="py-16 sm:py-20" aria-label="Playground">
        <Container wide>
          <InteractivePlayground headingLevel="h2" />
          <div className="mt-10 grid gap-4 text-sm text-silver sm:grid-cols-3">
            <p className="rounded-2xl border border-line bg-surface p-4">
              <span className="block font-medium text-white">Prebuilt examples</span>
              The blueprints and apps here were made for this website to show what BuildBrief produces.
            </p>
            <p className="rounded-2xl border border-line bg-surface p-4">
              <span className="block font-medium text-white">Real BuildBrief is personal</span>
              In the app, your own words become a new blueprint (usually in a minute or two) and a new app.
            </p>
            <p className="rounded-2xl border border-line bg-surface p-4">
              <span className="block font-medium text-white">Sandboxed and safe</span>
              Example apps run in a locked-down frame that can&apos;t reach this site, your cookies or the internet.
            </p>
          </div>
        </Container>
      </section>
    </>
  );
}
