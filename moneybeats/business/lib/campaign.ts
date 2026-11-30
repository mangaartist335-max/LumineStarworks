// The campaign form and how it maps to the database input. Prices are
// never computed here for real: the server prices every save. The browser
// only shows the server's quote.

import { parseMoney, minorToInput, toLocalInput } from "./format";

export type QuestionKind = "single_choice" | "scale" | "text";

export interface QuestionDraft {
  id: string;
  kind: QuestionKind;
  prompt: string;
  options: string;
  scaleMax: number;
  required: boolean;
}

export interface CampaignDraft {
  campaignType: string;
  name: string;
  description: string;
  objective: string;
  countries: string;
  startsAt: string;
  endsAt: string;
  participants: string;
  reward: string;
  completionPct: string;
  minListenSeconds: string;
  speedMin: string;
  speedMax: string;
  replayPolicy: "single_attempt" | "retry_until_expiry";
  estimatedMinutes: string;
  requiresListening: boolean;
  purpose: string;
  retentionDays: string;
  trackTitle: string;
  trackArtist: string;
  rightsHolder: string;
  rightsBasis: "own_rights" | "licensed" | "label_authorized";
  rightsReference: string;
  rightsConfirmed: boolean;
  variantA: string;
  variantB: string;
  questions: QuestionDraft[];
}

export function emptyDraft(now = new Date()): CampaignDraft {
  const start = new Date(now.getTime() + 60 * 60 * 1000);
  const end = new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000);
  return {
    campaignType: "sponsored_listening",
    name: "",
    description: "",
    objective: "",
    countries: "*",
    startsAt: toLocalInput(start),
    endsAt: toLocalInput(end),
    participants: "100",
    reward: "5.00",
    completionPct: "90",
    minListenSeconds: "60",
    speedMin: "0.75",
    speedMax: "1.25",
    replayPolicy: "retry_until_expiry",
    estimatedMinutes: "5",
    requiresListening: false,
    purpose: "",
    retentionDays: "365",
    trackTitle: "",
    trackArtist: "",
    rightsHolder: "",
    rightsBasis: "own_rights",
    rightsReference: "",
    rightsConfirmed: false,
    variantA: "Studio default",
    variantB: "Warm bass",
    questions: [],
  };
}

/** Audio Studio presets offered for audio evaluation campaigns. */
export const STUDIO_VARIANTS: Record<string, Record<string, number>> = {
  "Studio default": { bass: 0, treble: 0, reverb: 0 },
  "Warm bass": { bass: 4, treble: -1, reverb: 0 },
  "Bright vocals": { bass: -1, treble: 3, reverb: 0 },
  "Concert hall": { bass: 1, treble: 1, reverb: 35 },
};

export interface DraftProblem {
  field: keyof CampaignDraft | "questions";
  message: string;
}

/** Friendly checks before sending (the server checks everything again). */
export function checkDraft(d: CampaignDraft): DraftProblem[] {
  const problems: DraftProblem[] = [];
  if (d.name.trim().length < 3) problems.push({ field: "name", message: "Give the campaign a name (3 characters or more)." });
  if (d.description.trim().length < 10) problems.push({ field: "description", message: "Describe the campaign in a sentence or two." });
  if (parseMoney(d.reward) === null || (parseMoney(d.reward) ?? 0) < 1) problems.push({ field: "reward", message: "Enter a reward like 5.00." });
  if (!/^\d{1,7}$/.test(d.participants) || Number(d.participants) < 1) problems.push({ field: "participants", message: "Enter how many people can take part." });
  if (!d.startsAt || !d.endsAt || new Date(d.endsAt) <= new Date(d.startsAt)) problems.push({ field: "endsAt", message: "The end must be after the start." });
  if (d.purpose.trim().length < 10) problems.push({ field: "purpose", message: "Explain why you're running this (shown to listeners)." });
  if (d.countries.trim() !== "*" && !/^[A-Za-z]{2}(\s*,\s*[A-Za-z]{2})*$/.test(d.countries.trim())) {
    problems.push({ field: "countries", message: "Use two-letter country codes separated by commas, or * for everywhere." });
  }
  if (d.campaignType === "artist_discovery") {
    if (!d.trackTitle.trim() || !d.trackArtist.trim()) problems.push({ field: "trackTitle", message: "Add the track title and artist." });
    if (d.rightsHolder.trim().length < 2) problems.push({ field: "rightsHolder", message: "Name the rights holder." });
  }
  if (d.campaignType === "commercial_research" && d.questions.length === 0) {
    problems.push({ field: "questions", message: "Research campaigns need at least one question." });
  }
  d.questions.forEach((q, i) => {
    if (q.prompt.trim().length < 3) problems.push({ field: "questions", message: `Question ${i + 1} needs a prompt.` });
    if (q.kind === "single_choice" && q.options.split("\n").filter((o) => o.trim()).length < 2) {
      problems.push({ field: "questions", message: `Question ${i + 1} needs at least two choices (one per line).` });
    }
  });
  return problems;
}

export function toInput(d: CampaignDraft): Record<string, unknown> {
  const countries = d.countries.trim() === "*"
    ? ["*"]
    : d.countries.split(",").map((c) => c.trim().toUpperCase()).filter(Boolean);
  return {
    campaign_type: d.campaignType,
    campaign_name: d.name.trim(),
    campaign_description: d.description.trim(),
    commercial_objective: d.objective.trim(),
    available_countries: countries,
    starts_at: new Date(d.startsAt).toISOString(),
    ends_at: new Date(d.endsAt).toISOString(),
    maximum_participants: Number(d.participants),
    reward_per_completion_minor: parseMoney(d.reward),
    currency: "USD",
    required_completion_pct: Number(d.completionPct),
    min_listen_seconds: Number(d.minListenSeconds),
    speed_min: Number(d.speedMin),
    speed_max: Number(d.speedMax),
    replay_policy: d.replayPolicy,
    estimated_minutes: Number(d.estimatedMinutes),
    requires_listening: d.campaignType === "commercial_research" ? d.requiresListening : true,
    consent: { purpose: d.purpose.trim(), retention_days: Number(d.retentionDays) },
    ...(d.campaignType === "artist_discovery"
      ? {
          track: {
            title: d.trackTitle.trim(),
            artist: d.trackArtist.trim(),
            rights_holder: d.rightsHolder.trim(),
            rights_basis: d.rightsBasis,
            rights_reference: d.rightsReference.trim(),
            rights_confirmed: d.rightsConfirmed,
          },
        }
      : {}),
    ...(d.campaignType === "audio_evaluation"
      ? {
          evaluation: {
            variants: [
              { name: d.variantA, settings: STUDIO_VARIANTS[d.variantA] ?? {} },
              { name: d.variantB, settings: STUDIO_VARIANTS[d.variantB] ?? {} },
            ],
          },
        }
      : {}),
    feedback_questions: d.questions
      .filter((q) => !(d.campaignType === "audio_evaluation" && q.id === "preferred_version"))
      .map((q) => ({
        id: q.id,
        kind: q.kind,
        prompt: q.prompt.trim(),
        required: q.required,
        ...(q.kind === "single_choice" ? { options: q.options.split("\n").map((o) => o.trim()).filter(Boolean) } : {}),
        ...(q.kind === "scale" ? { scale_max: q.scaleMax } : {}),
      })),
  };
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export function fromCampaign(c: any): CampaignDraft {
  const base = emptyDraft();
  const variants = c.evaluation?.variants ?? [];
  return {
    ...base,
    campaignType: c.campaign_type,
    name: c.campaign_name ?? "",
    description: c.campaign_description ?? "",
    objective: c.commercial_objective ?? "",
    countries: (c.available_countries ?? ["*"]).join(", "),
    startsAt: toLocalInput(new Date(c.starts_at)),
    endsAt: toLocalInput(new Date(c.ends_at)),
    participants: String(c.maximum_participants),
    reward: minorToInput(Number(c.reward_per_completion_minor)),
    completionPct: String(c.required_completion_pct),
    minListenSeconds: String(c.min_listen_seconds),
    speedMin: String(c.speed_min),
    speedMax: String(c.speed_max),
    replayPolicy: c.replay_policy,
    estimatedMinutes: String(c.estimated_minutes),
    requiresListening: Boolean(c.requires_listening),
    purpose: c.consent?.purpose ?? "",
    retentionDays: String(c.consent?.retention_days ?? 365),
    trackTitle: c.track?.title ?? "",
    trackArtist: c.track?.artist ?? "",
    rightsHolder: c.track?.rights_holder ?? "",
    rightsBasis: c.track?.rights_basis ?? "own_rights",
    rightsReference: c.track?.rights_reference ?? "",
    rightsConfirmed: Boolean(c.track?.rights_confirmed),
    variantA: variants[0]?.name ?? base.variantA,
    variantB: variants[1]?.name ?? base.variantB,
    questions: (c.feedback_questions ?? [])
      .filter((q: { id: string }) => !(c.campaign_type === "audio_evaluation" && q.id === "preferred_version"))
      .map((q: { id: string; kind: QuestionKind; prompt: string; options?: string[]; scale_max?: number; required?: boolean }) => ({
        id: q.id,
        kind: q.kind,
        prompt: q.prompt,
        options: (q.options ?? []).join("\n"),
        scaleMax: q.scale_max ?? 5,
        required: q.required ?? true,
      })),
  };
}

export function nextQuestionId(existing: QuestionDraft[]): string {
  let n = existing.length + 1;
  while (existing.some((q) => q.id === `q${n}`)) n++;
  return `q${n}`;
}
