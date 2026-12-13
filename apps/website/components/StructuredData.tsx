import { PLANS } from "@/config/pricing";
import { APP_URL, SITE, SITE_URL } from "@/config/site";

/**
 * schema.org data for search engines: who makes BuildBrief and what it is.
 * Only verified facts: real plans and prices, the web app (the Windows app
 * isn't listed until it's released), and no ratings or reviews.
 */
export function StructuredData() {
  const organization = {
    "@type": "Organization",
    "@id": `${SITE_URL}/#organization`,
    name: SITE.company,
    url: SITE_URL,
    logo: `${SITE_URL}/icon-512.png`,
    contactPoint: { "@type": "ContactPoint", contactType: "customer support", email: SITE.supportEmail },
  };
  const app = {
    "@type": "SoftwareApplication",
    name: "BuildBrief",
    description: "Describe an app, website or game. BuildBrief turns it into a structured blueprint and a playable prototype.",
    url: APP_URL,
    applicationCategory: "DeveloperApplication",
    operatingSystem: "Web browser",
    publisher: { "@id": `${SITE_URL}/#organization` },
    offers: PLANS.map((plan) => ({
      "@type": "Offer",
      name: plan.name,
      price: plan.priceMonthly.toFixed(2),
      priceCurrency: "USD",
      category: "subscription",
    })),
  };
  const json = JSON.stringify({ "@context": "https://schema.org", "@graph": [organization, app] }).replace(/</g, "\\u003c");
  return <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: json }} />;
}
