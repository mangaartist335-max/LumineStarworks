"use client";

import { Analytics, type BeforeSendEvent } from "@vercel/analytics/next";
import { useEffect } from "react";
import { ANALYTICS_ENABLED, rememberCampaign } from "@/lib/analytics";

/** Page views without query strings, except campaign (utm_*) parameters. */
function strip(event: BeforeSendEvent): BeforeSendEvent {
  const url = new URL(event.url);
  for (const key of [...url.searchParams.keys()]) if (!key.startsWith("utm_")) url.searchParams.delete(key);
  url.hash = "";
  return { ...event, url: url.toString() };
}

export function AnalyticsProvider() {
  useEffect(() => rememberCampaign(), []);
  if (!ANALYTICS_ENABLED) return null;
  return <Analytics beforeSend={strip} />;
}
