import type { Metadata } from "next";
import Link from "next/link";
import { LegalShell } from "@/components/marketing/LegalShell";
import { SITE } from "@/lib/site";

export const metadata: Metadata = {
  title: "About BuildBrief",
  description: `What BuildBrief does, what it doesn't, and the team behind it: ${SITE.company}.`,
};

export default function AboutPage() {
  return (
    <LegalShell title="About BuildBrief" subtitle={`A product of ${SITE.company}`}>
      <p>
        BuildBrief helps you go from &ldquo;I have an idea&rdquo; to something you can see, try and
        build on. You describe an app, website or game in your own words, and BuildBrief uses AI to
        turn it into a structured development plan, and then into a working prototype you can play
        with.
      </p>

      <h2>What you get</h2>
      <ul>
        <li>
          <strong>A blueprint:</strong> the product goal, who it&apos;s for, the main features in
          priority order, screens, user flow, data model, a suggested tech stack, a step-by-step
          build plan and a checklist you can tick off.
        </li>
        <li>
          <strong>A working prototype:</strong> one tap on Build App turns the blueprint into a
          single-file web app, with sample content and sound effects, that runs right in BuildBrief.
          You can download it and share it.
        </li>
        <li>
          <strong>Hand-off files for developers:</strong> a ready-to-paste prompt for AI coding tools
          and Markdown exports of the plan.
        </li>
      </ul>
      <p>
        Want to see the format before signing up? Look at the{" "}
        <Link href="/sample">sample blueprint</Link>.
      </p>

      <h2>What BuildBrief isn&apos;t</h2>
      <p>
        Everything BuildBrief generates comes from an AI model (Anthropic&apos;s Claude), working
        from what you describe. It&apos;s a fast, practical starting point, not a finished
        product: built apps are prototypes that need review, testing and security work before real
        users rely on them, and no plan can guarantee that a project will succeed.
      </p>

      <h2 id="lumine-starworks">{SITE.company}</h2>
      <p>
        BuildBrief is designed, built and run by {SITE.company}. We care about a few things in
        particular:
      </p>
      <ul>
        <li>
          <strong>Your work is yours.</strong> You own your ideas and everything BuildBrief generates
          for you, and you can download or delete it at any time.
        </li>
        <li>
          <strong>Privacy by default.</strong> No ads, no selling data, no tracking cookies. See our{" "}
          <Link href="/privacy">Privacy Policy</Link>.
        </li>
        <li>
          <strong>Honest pricing.</strong> A free plan with clear daily limits, simple monthly paid
          plans, and cancelling in two clicks. See <Link href="/pricing">Pricing</Link>.
        </li>
      </ul>

      <h2>Contact</h2>
      <p>
        Questions, ideas or problems? Email{" "}
        <a href={`mailto:${SITE.supportEmail}`}>{SITE.supportEmail}</a> or visit{" "}
        <Link href="/support">Support</Link>.
      </p>
    </LegalShell>
  );
}
