// Money is always an integer number of minor units (cents) plus a currency.
// Formatting and parsing never go through floating point.

const SYMBOLS: Record<string, string> = { USD: "$", EUR: "€", GBP: "£", CAD: "CA$", AUD: "A$" };

export function formatMoney(minor: number | null | undefined, currency = "USD"): string {
  const value = Math.trunc(Number(minor ?? 0));
  const negative = value < 0;
  const abs = Math.abs(value);
  const whole = Math.floor(abs / 100);
  const cents = String(abs % 100).padStart(2, "0");
  const grouped = whole.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",");
  const symbol = SYMBOLS[currency.toUpperCase()] ?? `${currency.toUpperCase()} `;
  return `${negative ? "-" : ""}${symbol}${grouped}.${cents}`;
}

/** "7.50" or "7.5" or "7" -> 750. Returns null for anything else. */
export function parseMoney(text: string): number | null {
  const match = /^\s*\$?\s*(\d{1,7})(?:\.(\d{1,2}))?\s*$/.exec(text);
  if (!match) return null;
  return Number(match[1]) * 100 + Number((match[2] ?? "").padEnd(2, "0"));
}

export function minorToInput(minor: number): string {
  return `${Math.floor(minor / 100)}.${String(minor % 100).padStart(2, "0")}`;
}

export function formatPercent(bps: number): string {
  return `${(bps / 100).toFixed(bps % 100 === 0 ? 0 : 2)}%`;
}

export function formatDate(value: string | null | undefined, withTime = false): string {
  if (!value) return "—";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "—";
  return date.toLocaleString("en-US", {
    year: "numeric",
    month: "short",
    day: "numeric",
    ...(withTime ? { hour: "numeric", minute: "2-digit" } : {}),
  });
}

/** For <input type="datetime-local"> (local time, minutes). */
export function toLocalInput(date: Date): string {
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

export const CAMPAIGN_TYPES: Record<string, { label: string; blurb: string }> = {
  sponsored_listening: {
    label: "Sponsored personal listening",
    blurb: "Listeners play their own music during a funded session. No music is uploaded.",
  },
  artist_discovery: {
    label: "Artist discovery",
    blurb: "Listeners hear your authorised track and give honest feedback.",
  },
  audio_evaluation: {
    label: "Audio evaluation",
    blurb: "Listeners compare two Audio Studio settings on their own songs.",
  },
  commercial_research: {
    label: "Commercial research",
    blurb: "Voluntary questions about music preferences and listening experiences.",
  },
  partner_activity: {
    label: "Partner activity",
    blurb: "Prepared for approved partners. Not available yet.",
  },
};

export const STATUS_LABELS: Record<string, string> = {
  draft: "Draft",
  submitted_for_review: "In review",
  approved: "Approved",
  awaiting_funding: "Awaiting funding",
  funding_received: "Funded",
  scheduled: "Scheduled",
  active: "Active",
  paused: "Paused",
  completed: "Completed",
  expired: "Expired",
  cancelled: "Cancelled",
  archived: "Archived",
  pending_review: "Pending review",
  changes_requested: "Changes requested",
  rejected: "Rejected",
  suspended: "Suspended",
  created: "Created",
  checkout_open: "Checkout open",
  processing: "Processing",
  paid: "Paid",
  failed: "Failed",
  refunded: "Refunded",
  partially_refunded: "Partly refunded",
  disputed: "Disputed",
  needs_review: "Needs review",
  accepted: "Accepted",
};

export const ORG_TYPES: Record<string, string> = {
  independent_artist: "Independent musician",
  record_label: "Record label",
  commercial_sponsor: "Commercial sponsor",
  audio_manufacturer: "Audio manufacturer",
  music_technology: "Music technology company",
  market_research: "Market research organisation",
  entertainment: "Entertainment company",
  other: "Other",
};
