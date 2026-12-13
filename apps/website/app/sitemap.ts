import type { MetadataRoute } from "next";
import { SITE_URL } from "@/config/site";

import { LANDING_PAGES } from "@/config/landing";

const ROUTES = ["", "/features", "/playground", "/showcase", "/download", "/pricing", "/docs", "/changelog", "/support", ...LANDING_PAGES.map((p) => `/${p.slug}`)];

export default function sitemap(): MetadataRoute.Sitemap {
  return ROUTES.map((route) => ({
    url: `${SITE_URL}${route}`,
    changeFrequency: route === "/changelog" || route === "/download" ? "weekly" : "monthly",
    priority: route === "" ? 1 : route === "/download" || route === "/pricing" ? 0.9 : 0.7,
  }));
}
