"use client";

import type { ComponentProps } from "react";
import { ButtonLink } from "@/components/ui/Button";
import { track, type AnalyticsEvent } from "@/lib/analytics";

/** A ButtonLink that records one analytics event when clicked. */
export function TrackedButtonLink({
  event,
  eventProps,
  ...props
}: ComponentProps<typeof ButtonLink> & { event: AnalyticsEvent; eventProps?: Record<string, string> }) {
  return <ButtonLink {...props} onClick={() => track(event, eventProps)} />;
}
