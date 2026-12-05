// Cookie and tracking consent.
//
// BuildBrief currently uses no optional technologies at all: no analytics,
// no advertising, no social pixels. Only essential storage (staying signed
// in, remembering settings you choose) is used, and that doesn't need
// consent. This module is the switchboard for the day that changes: list
// the tool under its category in OPTIONAL_TECHNOLOGIES, load it only inside
// <WhenConsented category="…">, and the consent banner appears automatically.

export type ConsentCategory = "analytics" | "marketing";

export interface ConsentState {
  version: 1;
  analytics: boolean;
  marketing: boolean;
  /** When the visitor last made a choice (ISO date), or null if never. */
  decidedAt: string | null;
}

export interface OptionalCategory {
  label: string;
  description: string;
  /** The tools in this category that BuildBrief actually loads. Empty = none. */
  inUse: string[];
}

export const OPTIONAL_TECHNOLOGIES: Record<ConsentCategory, OptionalCategory> = {
  analytics: {
    label: "Analytics",
    description: "Counts visits and clicks so we can see which parts of BuildBrief are useful.",
    inUse: [],
  },
  marketing: {
    label: "Marketing",
    description: "Advertising and tracking across other websites.",
    inUse: [],
  },
};

export const CONSENT_STORAGE_KEY = "buildbrief:consent";
const CHANGE_EVENT = "buildbrief:consent-change";
const OPEN_EVENT = "buildbrief:open-cookie-preferences";

export const DEFAULT_CONSENT: ConsentState = {
  version: 1,
  analytics: false,
  marketing: false,
  decidedAt: null,
};

/** True when at least one optional technology is actually in use. */
export function usesOptionalTechnologies(): boolean {
  return Object.values(OPTIONAL_TECHNOLOGIES).some((c) => c.inUse.length > 0);
}

export function readConsent(): ConsentState {
  try {
    const raw = window.localStorage.getItem(CONSENT_STORAGE_KEY);
    if (!raw) return DEFAULT_CONSENT;
    const parsed = JSON.parse(raw) as Partial<ConsentState>;
    if (parsed.version !== 1) return DEFAULT_CONSENT;
    return {
      version: 1,
      analytics: parsed.analytics === true,
      marketing: parsed.marketing === true,
      decidedAt: typeof parsed.decidedAt === "string" ? parsed.decidedAt : null,
    };
  } catch {
    return DEFAULT_CONSENT;
  }
}

export function writeConsent(choice: Pick<ConsentState, "analytics" | "marketing">): ConsentState {
  const state: ConsentState = { version: 1, ...choice, decidedAt: new Date().toISOString() };
  try {
    window.localStorage.setItem(CONSENT_STORAGE_KEY, JSON.stringify(state));
  } catch {
    // Storage blocked: the choice still applies for this visit.
  }
  window.dispatchEvent(new CustomEvent(CHANGE_EVENT, { detail: state }));
  return state;
}

export function onConsentChange(listener: (state: ConsentState) => void): () => void {
  const handler = (e: Event) => listener((e as CustomEvent<ConsentState>).detail);
  window.addEventListener(CHANGE_EVENT, handler);
  return () => window.removeEventListener(CHANGE_EVENT, handler);
}

/** Opens the Cookie preferences dialog (e.g. from the footer link). */
export function openCookiePreferences() {
  window.dispatchEvent(new Event(OPEN_EVENT));
}

export function onOpenCookiePreferences(listener: () => void): () => void {
  window.addEventListener(OPEN_EVENT, listener);
  return () => window.removeEventListener(OPEN_EVENT, listener);
}
