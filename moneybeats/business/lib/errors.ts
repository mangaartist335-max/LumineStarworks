// Turns the database's short error codes into plain, friendly sentences.

const MESSAGES: Record<string, string> = {
  not_authenticated: "Please sign in again.",
  forbidden: "Your role in this organisation doesn't allow that.",
  mfa_required: "Confirm your second sign-in step to use staff tools.",
  not_found: "That item wasn't found.",
  invalid_state: "That isn't possible at this stage.",
  invalid_transition: "That status change isn't possible from here.",
  invalid_field: "Some details need another look.",
  rate_limited: "That's a lot of requests. Please wait a moment and try again.",
  email_not_confirmed: "Confirm your email address first (check your inbox).",
  sandbox_unavailable: "Sandbox testing is only available in development and staging.",
  organization_not_approved: "MoneyBeats needs to approve your organisation first.",
  organization_not_allowed: "This organisation can't create campaigns right now.",
  agreement_missing: "Accept the MoneyBeats Business terms in Settings first.",
  terms_outdated: "The terms changed. Please review the latest version.",
  invitation_invalid: "This invitation has expired or was already used.",
  invitation_wrong_account: "This invitation is for a different email address.",
  last_owner: "Every organisation needs at least one owner.",
  locked_after_review: "The name and type are fixed after review. Contact MoneyBeats to change them.",
  activation_blocked: "This campaign can't go live yet.",
  already_paid: "This campaign is already paid for.",
  order_open: "A checkout for this campaign is still open.",
  audio_missing: "Upload the track before submitting.",
  rights_not_confirmed: "Confirm you hold the rights to the track.",
  funds_not_settled: "The payment hasn't settled yet.",
  conflict_of_interest: "You can't review your own organisation's work.",
  production_only: "That switch can only be turned on in production.",
  terms_are_draft: "The business terms are still a draft.",
  payments_not_configured: "Card payments aren't set up for this deployment yet.",
  live_payments_disabled: "Live payments are switched off.",
  payment_provider_error: "The payment provider couldn't complete that. Please try again.",
  not_mp3: "That file doesn't look like an MP3.",
  audio_too_large: "That file is too large (30 MB maximum).",
};

const BLOCKERS: Record<string, string> = {
  organization_not_approved: "MoneyBeats hasn't approved your organisation yet.",
  campaign_not_approved: "The campaign hasn't been approved.",
  agreement_missing: "Accept the current business terms in Settings.",
  production_campaigns_disabled:
    "Real-money campaigns aren't switched on yet. They open once commercial, legal and payment approvals are in place.",
  terms_are_draft: "The business terms are still a draft awaiting legal review.",
  sandbox_unavailable: "Sandbox campaigns only run in development and staging.",
  campaign_ended: "The campaign's end date has passed.",
  funding_insufficient: "Verified funding doesn't cover every remaining participant yet.",
};

export interface FriendlyError {
  code: string;
  message: string;
  detail?: string;
}

export function friendlyError(error: unknown): FriendlyError {
  const e = error as { message?: string; details?: string; code?: string; context?: unknown } | null;
  const code = (e?.message ?? "").trim();
  const detail = (e?.details ?? "").trim() || undefined;
  if (code === "activation_blocked" && detail && BLOCKERS[detail]) {
    return { code, message: BLOCKERS[detail], detail };
  }
  if (code === "invalid_field" && detail) {
    return { code, message: `Please check: ${detail.replace(/[._]/g, " ")}.`, detail };
  }
  if (MESSAGES[code]) return { code, message: MESSAGES[code], detail };
  return { code: code || "unknown", message: "Something didn't work. Please try again.", detail };
}

export function blockerText(code: string): string {
  return BLOCKERS[code] ?? MESSAGES[code] ?? code;
}
