// One place for every public address and fact the website shows. Change URLs
// here (or through the environment variables named below), not in components.

function trimSlash(url: string): string {
  return url.replace(/\/+$/, "");
}

/** The BuildBrief web app (sign-in, projects, billing). NEXT_PUBLIC_APP_URL overrides. */
export const APP_URL = trimSlash(process.env.NEXT_PUBLIC_APP_URL || "https://buildbrief-beta.vercel.app");

/**
 * This website's own address, for canonical URLs, the sitemap and sharing
 * images. NEXT_PUBLIC_SITE_URL wins; on Vercel the production domain is used
 * automatically; locally it's the dev server.
 */
export const SITE_URL = trimSlash(
  process.env.NEXT_PUBLIC_SITE_URL ||
    (process.env.VERCEL_PROJECT_PRODUCTION_URL
      ? `https://${process.env.VERCEL_PROJECT_PRODUCTION_URL}`
      : "http://localhost:3100"),
);

export const SITE = {
  name: "BuildBrief",
  company: "Lumine StarWorks",
  headline: "Turn your idea into a working app.",
  tagline: "Describe it. Plan it. Play it.",
  description:
    "BuildBrief turns an idea in your own words into a clear project blueprint and a working prototype you can play, share and download. Made by Lumine StarWorks.",
  /** Public support address (the same one the BuildBrief app publishes). */
  supportEmail: "mangaartist335@gmail.com",
} as const;

/** Links into the BuildBrief app. */
export const APP_LINKS = {
  home: APP_URL,
  signUp: `${APP_URL}/auth/sign-up`,
  signIn: `${APP_URL}/auth/sign-in`,
  newProject: `${APP_URL}/projects/new`,
  pricing: `${APP_URL}/pricing`,
  sampleBlueprint: `${APP_URL}/sample`,
  support: `${APP_URL}/support`,
  about: `${APP_URL}/about`,
  privacy: `${APP_URL}/privacy`,
  terms: `${APP_URL}/terms`,
  refunds: `${APP_URL}/refunds`,
  cookies: `${APP_URL}/cookies`,
} as const;
