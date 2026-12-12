import type { Metadata } from "next";
import { LandingTemplate } from "@/components/LandingTemplate";
import { landingPage } from "@/config/landing";

const page = landingPage("create-websites");

export const metadata: Metadata = {
  title: page.metaTitle,
  description: page.metaDescription,
  alternates: { canonical: "/create-websites" },
};

export default function Page() {
  return <LandingTemplate page={page} />;
}
