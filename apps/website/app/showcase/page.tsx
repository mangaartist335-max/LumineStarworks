import type { Metadata } from "next";
import { FinalCTA } from "@/components/FinalCTA";
import { PageHero } from "@/components/PageHero";
import { ProjectGallery } from "@/components/ProjectGallery";
import { Container } from "@/components/ui/Section";

export const metadata: Metadata = {
  title: "Showcase",
  description: "Play example apps, games and websites of the kind BuildBrief builds: a fitness dashboard, arcade games, a portfolio site, productivity tools and more.",
  alternates: { canonical: "/showcase" },
};

export default function ShowcasePage() {
  return (
    <>
      <PageHero
        eyebrow="Built with BuildBrief"
        title="Explore what an idea can become"
        description="Filter by category and open any project to play it. These are illustrative examples made for this website, each a single self-contained app like the ones BuildBrief builds."
      />
      <section className="py-16 sm:py-20" aria-label="Example projects">
        <Container wide>
          <ProjectGallery cardHeading="h2" eagerImages />
          <p className="mx-auto mt-10 max-w-2xl text-center text-xs text-silver">
            No customer projects are shown here. As people share what they&apos;ve made with BuildBrief (with their permission), verified projects can
            be added alongside these examples.
          </p>
        </Container>
      </section>
      <FinalCTA title="What will you build first?" />
    </>
  );
}
