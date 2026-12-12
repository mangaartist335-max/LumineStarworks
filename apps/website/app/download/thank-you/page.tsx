import type { Metadata } from "next";
import { DownloadThankYou } from "@/components/DownloadThankYou";
import { PageHero } from "@/components/PageHero";
import { Container } from "@/components/ui/Section";
import { getPlatforms } from "@/config/platforms";
import { APP_URL } from "@/config/site";

export const metadata: Metadata = {
  title: "Thanks for downloading",
  description: "Install BuildBrief for Windows in a few steps.",
  alternates: { canonical: "/download/thank-you" },
  robots: { index: false, follow: true },
};

export default async function ThankYouPage() {
  const platforms = await getPlatforms();
  const release = platforms.find((p) => p.id === "windows")?.release ?? null;

  return (
    <>
      <PageHero
        eyebrow="Download"
        title={release ? "Thank you for downloading BuildBrief." : "The Windows app isn't available yet"}
        description={
          release
            ? `BuildBrief ${release.version} for Windows. Here's how to install it.`
            : "There's no Windows installer to download right now. You can use the full BuildBrief app in your browser today."
        }
      />
      <section className="pb-20" aria-label="Install BuildBrief">
        <Container className="max-w-3xl">
          <DownloadThankYou release={release} appUrl={APP_URL} />
        </Container>
      </section>
    </>
  );
}
