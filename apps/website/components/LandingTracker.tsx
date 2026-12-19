"use client";

import { useEffect } from "react";
import { rememberCampaign, track } from "@/lib/analytics";

/** Records one landing-page view per session, with its campaign (utm_*) source. */
export function LandingTracker({ page }: { page: string }) {
  useEffect(() => {
    rememberCampaign();
    track("landing_viewed", { page });
  }, [page]);
  return null;
}
