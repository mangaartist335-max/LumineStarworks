import { ArrowRight } from "lucide-react";
import Link from "next/link";
import { FAQSection } from "@/components/FAQSection";
import { FeatureShowcase } from "@/components/FeatureShowcase";
import { FinalCTA } from "@/components/FinalCTA";
import { HeroSection } from "@/components/HeroSection";
import { StructuredData } from "@/components/StructuredData";
import { InteractivePlayground } from "@/components/InteractivePlayground";
import { PlatformAvailability } from "@/components/PlatformAvailability";
import { PricingTable } from "@/components/PricingTable";
import { ProjectGallery } from "@/components/ProjectGallery";
import { WorkflowSection } from "@/components/WorkflowSection";
import { Reveal } from "@/components/motion/Reveal";
import { Container, SectionHeading } from "@/components/ui/Section";
import { HOME_FAQ } from "@/config/faq";
import { APP_LINKS } from "@/config/site";

export default function HomePage() {
  return (
    <>
      <StructuredData />
      <HeroSection />

      <section id="playground" className="relative border-t border-line py-24 sm:py-32" aria-labelledby="playground-title">
        <div className="bg-dots absolute inset-0 -z-10 [mask-image:radial-gradient(60%_50%_at_50%_0%,black,transparent)]" aria-hidden="true" />
        <Container wide>
          <SectionHeading
            id="playground-title"
            eyebrow="Interactive playground"
            title="Try the Describe → Plan → Play workflow"
            description="Pick an example idea, open its blueprint, then play the app. No account needed. Everything here is a prebuilt example."
          />
          <Reveal className="mt-12">
            <InteractivePlayground />
          </Reveal>
        </Container>
      </section>

      <section id="features" className="border-t border-line py-24 sm:py-32" aria-labelledby="features-title">
        <Container wide>
          <SectionHeading
            id="features-title"
            eyebrow="What you get"
            title="One idea in. A plan and a working prototype out."
            description="Everything BuildBrief does today, shown with real screens from the product."
          />
          <div className="mt-14">
            <FeatureShowcase />
          </div>
          <Reveal className="mt-8 text-center">
            <Link href="/features" className="inline-flex items-center gap-1.5 text-sm text-lavender hover:text-white">
              See every feature
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </Link>
          </Reveal>
        </Container>
      </section>

      <section id="showcase" className="border-t border-line py-24 sm:py-32" aria-labelledby="showcase-title">
        <Container wide>
          <SectionHeading
            id="showcase-title"
            eyebrow="Built with BuildBrief"
            title="Apps, games and websites to explore"
            description="Illustrative examples of the kind of single-file apps BuildBrief builds. Open any of them and play."
          />
          <div className="mt-12">
            <ProjectGallery limit={4} showFilters={false} />
          </div>
          <Reveal className="mt-8 text-center">
            <Link href="/showcase" className="inline-flex items-center gap-1.5 text-sm text-lavender hover:text-white">
              Explore the full showcase
              <ArrowRight className="h-4 w-4" aria-hidden="true" />
            </Link>
          </Reveal>
        </Container>
      </section>

      <section id="how-it-works" className="border-t border-line py-24 sm:py-32" aria-labelledby="how-title">
        <Container wide>
          <SectionHeading id="how-title" eyebrow="How it works" title="From “what if…” to something you can use" />
          <div className="mt-14">
            <WorkflowSection />
          </div>
        </Container>
      </section>

      <section id="platforms" className="border-t border-line py-24 sm:py-32" aria-labelledby="platforms-title">
        <Container wide>
          <SectionHeading
            id="platforms-title"
            eyebrow="Platform availability"
            title="Use BuildBrief wherever you are"
            description="The full app runs in your browser on any device, and installs like an app on Windows, Mac and Android."
          />
          <div className="mt-12">
            <PlatformAvailability />
          </div>
        </Container>
      </section>

      <section id="pricing" className="border-t border-line py-24 sm:py-32" aria-labelledby="pricing-title">
        <Container>
          <SectionHeading
            id="pricing-title"
            eyebrow="Pricing"
            title="Start free. Upgrade when you build more."
            description="Simple monthly plans. Allowances refill on a rolling 24-hour basis."
          />
          <div className="mt-14">
            <PricingTable />
          </div>
        </Container>
      </section>

      <section id="faq" className="border-t border-line py-24 sm:py-32" aria-labelledby="faq-title">
        <Container className="max-w-3xl">
          <SectionHeading id="faq-title" eyebrow="FAQ and support" title="Good to know" />
          <Reveal className="mt-12">
            <FAQSection items={HOME_FAQ} />
          </Reveal>
          <p className="mt-6 text-center text-sm text-silver">
            More in the{" "}
            <Link href="/docs" className="text-white underline decoration-white/30 underline-offset-4 hover:decoration-white">
              documentation
            </Link>{" "}
            and{" "}
            <Link href="/support" className="text-white underline decoration-white/30 underline-offset-4 hover:decoration-white">
              help center
            </Link>
            , or see a{" "}
            <a href={APP_LINKS.sampleBlueprint} className="text-white underline decoration-white/30 underline-offset-4 hover:decoration-white">
              full sample blueprint
            </a>
            .
          </p>
        </Container>
      </section>

      <FinalCTA />
    </>
  );
}
