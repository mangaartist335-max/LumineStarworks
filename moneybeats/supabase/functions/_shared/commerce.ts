// Shared pieces for the Phase 5 commercial functions: request shapes,
// runtime settings from the database, calling functions as the user, and
// Storage helpers for campaign audio.

import { HttpError, log } from './http.ts';
import { Checker, readSummary, type ListeningSummary } from './validation.ts';
import { DatabaseError, serviceHeaders, serviceRpc, userHeaders, type SupabaseEnv } from './supabase.ts';

export interface RuntimeSettings {
  environment: 'development' | 'staging' | 'production';
  stripe_live_mode: boolean;
  production_campaigns: boolean;
  partner_bitlabs: boolean;
}

export function runtimeSettings(env: SupabaseEnv): Promise<RuntimeSettings> {
  return serviceRpc<RuntimeSettings>(env, 'commercial_runtime_settings', {});
}

/** Calls a database function as the signed-in user (their role checks apply). */
export async function userRpc<T>(env: SupabaseEnv, token: string, fn: string, args: Record<string, unknown>): Promise<T> {
  const res = await fetch(`${env.url}/rest/v1/rpc/${fn}`, {
    method: 'POST',
    headers: { ...userHeaders(env, token), 'Content-Type': 'application/json' },
    body: JSON.stringify(args),
  });
  if (!res.ok) {
    let body: { code?: string; message?: string; details?: string } = {};
    try {
      body = await res.json();
    } catch {
      // keep defaults
    }
    throw new DatabaseError(res.status, body.code ?? null, body.message ?? 'database_error');
  }
  const text = await res.text();
  return (text ? JSON.parse(text) : null) as T;
}

/** Turns the database's short error codes into friendly HTTP errors. */
export function databaseFailure(error: unknown, fallback = 'The request could not be completed.'): HttpError {
  if (error instanceof HttpError) return error;
  if (!(error instanceof DatabaseError)) {
    log({ fn: 'commerce', event: 'unexpected_error', kind: (error as Error)?.name ?? 'unknown' });
    return new HttpError(500, 'server_error', 'Something went wrong on our side. Please try again.');
  }
  const messages: Record<string, [number, string]> = {
    not_authenticated: [401, 'Sign in to continue.'],
    forbidden: [403, 'Your role doesn\'t allow this.'],
    mfa_required: [403, 'Confirm your second sign-in step first.'],
    not_found: [404, 'That item wasn\'t found.'],
    invalid_state: [409, 'That isn\'t possible at this stage.'],
    invalid_field: [400, 'Some details are invalid.'],
    rate_limited: [429, 'You\'re doing that a lot. Please wait a little and try again.'],
    organization_not_approved: [409, 'Your business needs MoneyBeats approval first.'],
    agreement_missing: [409, 'Accept the MoneyBeats Business terms first.'],
    already_paid: [409, 'This campaign is already paid for.'],
    order_open: [409, 'Another checkout for this campaign is still open.'],
    live_payments_disabled: [503, 'Live payments are switched off.'],
    sandbox_unavailable: [409, 'Sandbox payments are only available in development and staging.'],
    device_not_registered: [409, 'Register this device before taking part.'],
    device_revoked: [403, 'This device was removed from your account.'],
    feedback_missing: [400, 'Please answer every required question.'],
    reservation_expired: [409, 'Your reserved place has expired.'],
    invalid_event: [400, 'The event is invalid.'],
    audio_missing: [409, 'Upload the track first.'],
  };
  const [status, text] = messages[error.message] ?? [400, fallback];
  return new HttpError(status, error.message in messages ? error.message : 'request_failed', text);
}

/** Where Stripe sends people back to. HTTPS, except localhost in development. */
export function businessSiteUrl(environment: string, value: string | undefined): string {
  const url = (value ?? '').replace(/\/+$/, '');
  if (/^https:\/\/[A-Za-z0-9.-]+(:\d+)?(\/[A-Za-z0-9._~\/-]*)?$/.test(url)) return url;
  if (environment === 'development' && /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?(\/[A-Za-z0-9._~\/-]*)?$/.test(url)) return url;
  throw new HttpError(503, 'payments_not_configured', 'Card payments are not set up yet.');
}

// ------------------------------------------------------------ request shapes

export function readUuid(body: unknown, field: string): string {
  const c = new Checker();
  const root = c.object(body, '$');
  const value = root ? c.uuid(root[field], field) : undefined;
  c.finish();
  return value!;
}

export interface RefundRequest {
  orderId: string;
  amountMinor: number;
  reason: string;
}

export function validateRefundRequest(body: unknown): RefundRequest {
  const c = new Checker();
  const root = c.object(body, '$') ?? {};
  const orderId = c.uuid(root.order_id, 'order_id');
  const amountMinor = c.integer(root.amount_minor, 'amount_minor', 1, 100_000_000);
  const reason = c.text(root.reason, 'reason', 300);
  c.finish();
  return { orderId: orderId!, amountMinor: amountMinor!, reason: reason! };
}

export interface SubmissionRequest {
  participationId: string;
  deviceId: string | null;
  session: ListeningSummary | null;
  feedback: Record<string, unknown>;
}

export function validateSubmission(body: unknown): SubmissionRequest {
  const c = new Checker();
  const root = c.object(body, '$') ?? {};
  const participationId = c.uuid(root.participation_id, 'participation_id');
  const deviceId = root.device_id === undefined || root.device_id === null ? null : c.uuid(root.device_id, 'device_id');
  const session = root.session === undefined || root.session === null ? null : readSummary(c, root.session, 'session');
  let feedback: Record<string, unknown> = {};
  if (root.feedback !== undefined && root.feedback !== null) {
    const f = c.object(root.feedback, 'feedback');
    if (f) {
      if (Object.keys(f).length > 20) c.fail('feedback', 'has too many answers');
      feedback = f;
    }
  }
  if (session && !deviceId) c.fail('device_id', 'is required with a listening session');
  c.finish();
  return { participationId: participationId!, deviceId: deviceId ?? null, session: session ?? null, feedback };
}

export type AssetRequest =
  | { action: 'finalize'; campaignId: string }
  | { action: 'download_url'; participationId: string };

export function validateAssetRequest(body: unknown): AssetRequest {
  const c = new Checker();
  const root = c.object(body, '$') ?? {};
  const action = c.oneOf(root.action, 'action', ['finalize', 'download_url'] as const);
  let result: AssetRequest | undefined;
  if (action === 'finalize') {
    const id = c.uuid(root.campaign_id, 'campaign_id');
    if (id) result = { action, campaignId: id };
  } else if (action === 'download_url') {
    const id = c.uuid(root.participation_id, 'participation_id');
    if (id) result = { action, participationId: id };
  }
  c.finish();
  return result!;
}

// ------------------------------------------------------------- storage

export const CAMPAIGN_AUDIO_BUCKET = 'campaign-audio';
export const MAX_CAMPAIGN_AUDIO_BYTES = 30 * 1024 * 1024;

export async function downloadObject(env: SupabaseEnv, bucket: string, path: string, maxBytes: number): Promise<Uint8Array> {
  const res = await fetch(`${env.url}/storage/v1/object/authenticated/${bucket}/${path}`, { headers: serviceHeaders(env) });
  if (res.status === 404 || res.status === 400) {
    await res.body?.cancel();
    throw new HttpError(404, 'audio_missing', 'Upload the track first.');
  }
  if (!res.ok) {
    await res.body?.cancel();
    throw new HttpError(503, 'storage_unavailable', 'Storage is unavailable right now.');
  }
  const declared = Number(res.headers.get('content-length') ?? '0');
  if (declared > maxBytes) {
    await res.body?.cancel();
    throw new HttpError(413, 'audio_too_large', 'The track is too large.');
  }
  const bytes = new Uint8Array(await res.arrayBuffer());
  if (bytes.byteLength > maxBytes) throw new HttpError(413, 'audio_too_large', 'The track is too large.');
  return bytes;
}

export async function signedUrl(env: SupabaseEnv, bucket: string, path: string, expiresIn: number): Promise<string> {
  const res = await fetch(`${env.url}/storage/v1/object/sign/${bucket}/${path}`, {
    method: 'POST',
    headers: { ...serviceHeaders(env), 'Content-Type': 'application/json' },
    body: JSON.stringify({ expiresIn }),
  });
  if (!res.ok) {
    await res.body?.cancel();
    throw new HttpError(503, 'storage_unavailable', 'Storage is unavailable right now.');
  }
  const { signedURL } = await res.json() as { signedURL: string };
  // Hosted projects already see their public URL in SUPABASE_URL; the local
  // stack sees an internal one, so it can set MONEYBEATS_PUBLIC_URL.
  const publicUrl = (Deno.env.get('MONEYBEATS_PUBLIC_URL') ?? env.url).replace(/\/+$/, '');
  return `${publicUrl}/storage/v1${signedURL}`;
}

/** An MP3 starts with an ID3 tag or an MPEG audio frame sync. */
export function looksLikeMp3(bytes: Uint8Array): boolean {
  if (bytes.length < 4) return false;
  if (bytes[0] === 0x49 && bytes[1] === 0x44 && bytes[2] === 0x33) return true;
  return bytes[0] === 0xff && (bytes[1] & 0xe0) === 0xe0;
}

export async function sha256Hex(bytes: Uint8Array): Promise<string> {
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes as BufferSource));
  return Array.from(digest).map((b) => b.toString(16).padStart(2, '0')).join('');
}
