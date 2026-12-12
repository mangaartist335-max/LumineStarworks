import type { MetadataRoute } from "next";
import { SITE_URL } from "@/config/site";

const ROUTES = ["", "/features", "/playground", "/showcase", "/download", "/pricing", "/docs", "/changelog", "/support"];

export default function sitemap(): MetadataRoute.Sitemap {
  return ROUTES.map((route) => ({
    url: `${SITE_URL}${route}`,
    changeFrequency: route === "/changelog" || route === "/download" ? "weekly" : "monthly",
    priority: route === "" ? 1 : route === "/download" || route === "/pricing" ? 0.9 : 0.7,
  }));
}
