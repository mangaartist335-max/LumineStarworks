import type { Metadata } from "next";
import { LandingTemplate } from "@/components/LandingTemplate";
import { landingPage } from "@/config/landing";

const page = landingPage("for-creators");

export const metadata: Metadata = {
  title: page.metaTitle,
  description: page.metaDescription,
  alternates: { canonical: "/for-creators" },
};

export default function Page() {
  return <LandingTemplate page={page} />;
}
