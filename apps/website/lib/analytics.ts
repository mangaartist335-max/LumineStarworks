// Privacy-conscious product analytics for the website.
//
// - Off unless NEXT_PUBLIC_ANALYTICS=vercel (Vercel Web Analytics: no cookies,
//   no cross-site tracking). Without it, track() does nothing at all.
// - Only a fixed list of events, and each event only carries properties from a
//   fixed list, with values cleaned to short identifiers. Nothing visitors type
//   (ideas, prompts, searches) is ever sent.
// - Website events describe what happened in the browser. "Download clicked"
//   or "download initiated" never means "installed"; sign-ups, first projects
//   and subscriptions are counted by the BuildBrief app's server, not here.
//   See docs/ANALYTICS_CONFIGURATION.md.

export const ANALYTICS_ENABLED = process.env.NEXT_PUBLIC_ANALYTICS === "vercel";

const EVENTS = {
  landing_viewed: ["page"],
  playground_opened: ["source"],
  example_selected: ["example"],
  demo_completed: ["example"],
  download_clicked: ["platform", "source"],
  installer_download_initiated: ["platform", "version"],
  web_app_opened: ["source"],
} as const;

export type AnalyticsEvent = keyof typeof EVENTS;
type Props = Partial<Record<(typeof EVENTS)[AnalyticsEvent][number], string>>;

/** Events counted at most once per browser session (deduplication). */
const ONCE_PER_SESSION = new Set<AnalyticsEvent>(["landing_viewed", "playground_opened", "installer_download_initiated"]);
const CAMPAIGN_KEYS = ["utm_source", "utm_medium", "utm_campaign", "utm_content", "utm_term"] as const;

/** Lower-case identifiers only: letters, digits, dot, dash, underscore; max 64. */
export function cleanValue(value: unknown): string | null {
  if (typeof value !== "string") return null;
  const cleaned = value.trim().toLowerCase().replace(/[^a-z0-9._-]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 64);
  return cleaned || null;
}

/** Keeps only the properties an event allows, cleaned. */
export function eventProperties(event: AnalyticsEvent, props: Record<string, unknown>): Record<string, string> {
  const allowed = EVENTS[event] as readonly string[];
  const out: Record<string, string> = {};
  for (const key of allowed) {
    const value = cleanValue(props[key]);
    if (value) out[key] = value;
  }
  return out;
}

/** UTM parameters from a query string, cleaned. */
export function campaignFrom(search: string): Record<string, string> {
  const params = new URLSearchParams(search);
  const out: Record<string, string> = {};
  for (const key of CAMPAIGN_KEYS) {
    const value = cleanValue(params.get(key));
    if (value) out[key] = value;
  }
  return out;
}

function storage(): Storage | null {
  try {
    return window.sessionStorage;
  } catch {
    return null;
  }
}

/** Remembers the first campaign of the session, so later events keep it. */
export function rememberCampaign() {
  if (typeof window === "undefined") return;
  const found = campaignFrom(window.location.search);
  const store = storage();
  if (Object.keys(found).length && store && !store.getItem("bb-campaign")) {
    store.setItem("bb-campaign", JSON.stringify(found));
  }
}

function campaign(): Record<string, string> {
  try {
    return JSON.parse(storage()?.getItem("bb-campaign") ?? "{}");
  } catch {
    return {};
  }
}

export function track(event: AnalyticsEvent, props: Props = {}) {
  if (!ANALYTICS_ENABLED || typeof window === "undefined") return;
  const properties = { ...campaign(), ...eventProperties(event, props) };
  if (ONCE_PER_SESSION.has(event)) {
    const key = `bb-sent-${event}-${Object.values(eventProperties(event, props)).join("-")}`;
    const store = storage();
    if (store?.getItem(key)) return;
    store?.setItem(key, "1");
  }
  void import("@vercel/analytics").then(({ track: send }) => send(event, properties)).catch(() => undefined);
}
