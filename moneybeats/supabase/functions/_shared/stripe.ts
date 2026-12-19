// Stripe, without the SDK: webhook signature verification, event
// normalisation and the few API calls MoneyBeats Business needs.
//
// Signature scheme (as implemented by Stripe's official libraries): the
// `Stripe-Signature` header is `t=<unix seconds>,v1=<hex>[,v1=<hex>...]`,
// where each v1 is HMAC-SHA256(endpoint secret, "<t>.<raw body>") in hex.
// The raw body must be used exactly as received. Events older than the
// tolerance (300 seconds by default) are refused to stop replays.
//
// Secret keys only ever come from the function's environment
// (`supabase secrets set`), never from the apps.

import { HttpError } from './http.ts';
import { safeEqual } from './auth.ts';

export const DEFAULT_TOLERANCE_SECONDS = 300;

export interface ParsedSignature {
  timestamp: number;
  signatures: string[];
}

export function parseSignatureHeader(header: string | null): ParsedSignature | null {
  if (!header || header.length > 2048) return null;
  let timestamp = -1;
  const signatures: string[] = [];
  for (const part of header.split(',')) {
    const index = part.indexOf('=');
    if (index <= 0) continue;
    const key = part.slice(0, index).trim();
    const value = part.slice(index + 1).trim();
    if (key === 't' && /^\d{1,12}$/.test(value)) timestamp = Number(value);
    if (key === 'v1' && /^[a-f0-9]{64}$/.test(value)) signatures.push(value);
  }
  if (timestamp < 0 || signatures.length === 0) return null;
  return { timestamp, signatures };
}

export async function hmacSha256Hex(secret: string, payload: string | Uint8Array): Promise<string> {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const data = typeof payload === 'string' ? encoder.encode(payload) : payload;
  const signature = new Uint8Array(await crypto.subtle.sign('HMAC', key, data as BufferSource));
  return Array.from(signature).map((b) => b.toString(16).padStart(2, '0')).join('');
}

/**
 * Verifies a webhook against the raw body bytes and returns the parsed event.
 * Throws a 400 HttpError for anything that isn't a correctly signed, recent
 * Stripe event.
 */
export async function verifyStripeWebhook(
  rawBody: Uint8Array,
  header: string | null,
  secret: string,
  { toleranceSeconds = DEFAULT_TOLERANCE_SECONDS, nowSeconds = Math.floor(Date.now() / 1000) } = {},
): Promise<StripeEvent> {
  const parsed = parseSignatureHeader(header);
  if (!parsed) {
    throw new HttpError(400, 'invalid_signature', 'Missing or malformed signature.');
  }
  const body = new TextDecoder().decode(rawBody);
  const expected = await hmacSha256Hex(secret, `${parsed.timestamp}.${body}`);
  if (!parsed.signatures.some((signature) => safeEqual(signature, expected))) {
    throw new HttpError(400, 'invalid_signature', 'The signature does not match.');
  }
  if (toleranceSeconds > 0 && Math.abs(nowSeconds - parsed.timestamp) > toleranceSeconds) {
    throw new HttpError(400, 'invalid_signature', 'The signature is too old.');
  }
  let event: unknown;
  try {
    event = JSON.parse(body);
  } catch {
    throw new HttpError(400, 'invalid_json', 'The event is not valid JSON.');
  }
  if (!isStripeEvent(event)) {
    throw new HttpError(400, 'invalid_event', 'The event has an unexpected shape.');
  }
  return event;
}

/** Builds a header the way Stripe does (for tests and local tooling). */
export async function signForTest(payload: string, secret: string, timestamp: number): Promise<string> {
  return `t=${timestamp},v1=${await hmacSha256Hex(secret, `${timestamp}.${payload}`)}`;
}

export interface StripeEvent {
  id: string;
  type: string;
  created: number;
  livemode: boolean;
  data: { object: Record<string, unknown> };
}

function isStripeEvent(value: unknown): value is StripeEvent {
  if (typeof value !== 'object' || value === null) return false;
  const e = value as Record<string, unknown>;
  const data = e.data as Record<string, unknown> | undefined;
  return typeof e.id === 'string' && /^evt_[A-Za-z0-9_]{1,250}$/.test(e.id)
    && typeof e.type === 'string' && e.type.length <= 100
    && typeof e.created === 'number'
    && typeof e.livemode === 'boolean'
    && typeof data === 'object' && data !== null
    && typeof data.object === 'object' && data.object !== null;
}

/** The handful of event types MoneyBeats acts on. Others are acknowledged. */
export const HANDLED_EVENTS = new Set([
  'checkout.session.completed',
  'checkout.session.async_payment_succeeded',
  'checkout.session.async_payment_failed',
  'checkout.session.expired',
  'charge.refunded',
  'charge.dispute.created',
  'charge.dispute.updated',
  'charge.dispute.closed',
  'charge.dispute.funds_withdrawn',
  'charge.dispute.funds_reinstated',
]);

/** The fields the database needs, in the shape process_payment_event takes. */
export interface NormalisedEvent {
  id: string;
  type: string;
  created: number;
  livemode: boolean;
  order_id?: string;
  checkout_session_id?: string;
  payment_intent_id?: string;
  charge_id?: string;
  amount_total?: number;
  currency?: string;
  payment_status?: string;
  amount_refunded?: number;
  dispute_id?: string;
  dispute_amount?: number;
  dispute_status?: string;
  settlement_available_on?: number;
  provider_fee?: number;
  confirmed_by_api?: boolean;
}

const str = (v: unknown): string | undefined => (typeof v === 'string' && v.length <= 255 ? v : undefined);
const int = (v: unknown): number | undefined => (typeof v === 'number' && Number.isSafeInteger(v) ? v : undefined);
const idOf = (v: unknown): string | undefined =>
  str(v) ?? (typeof v === 'object' && v !== null ? str((v as Record<string, unknown>).id) : undefined);
const metadataOrder = (v: unknown): string | undefined => {
  if (typeof v !== 'object' || v === null) return undefined;
  const id = (v as Record<string, unknown>).order_id;
  return typeof id === 'string' && /^[0-9a-f-]{36}$/.test(id) ? id : undefined;
};

export function normaliseEvent(event: StripeEvent): NormalisedEvent {
  const o = event.data.object;
  const base: NormalisedEvent = {
    id: event.id,
    type: event.type,
    created: event.created,
    livemode: event.livemode,
  };
  if (event.type.startsWith('checkout.session.')) {
    return {
      ...base,
      order_id: metadataOrder(o.metadata) ?? (str(o.client_reference_id)?.match(/^[0-9a-f-]{36}$/) ? str(o.client_reference_id) : undefined),
      checkout_session_id: str(o.id),
      payment_intent_id: idOf(o.payment_intent),
      amount_total: int(o.amount_total),
      currency: str(o.currency)?.toUpperCase(),
      payment_status: str(o.payment_status),
    };
  }
  if (event.type === 'charge.refunded') {
    return {
      ...base,
      order_id: metadataOrder(o.metadata),
      charge_id: str(o.id),
      payment_intent_id: idOf(o.payment_intent),
      amount_refunded: int(o.amount_refunded),
      currency: str(o.currency)?.toUpperCase(),
    };
  }
  if (event.type.startsWith('charge.dispute.')) {
    return {
      ...base,
      order_id: metadataOrder(o.metadata),
      dispute_id: str(o.id),
      charge_id: idOf(o.charge),
      payment_intent_id: idOf(o.payment_intent),
      dispute_amount: int(o.amount),
      dispute_status: str(o.status),
      currency: str(o.currency)?.toUpperCase(),
    };
  }
  return base;
}

// ------------------------------------------------------------------ API

export interface StripeConfig {
  secretKey: string;
  apiBase: string;
  livemode: boolean;
}

export const STRIPE_API_VERSION = '2026-11-18.endive';

/** Test keys start sk_test_/rk_test_, live keys sk_live_/rk_live_. */
export function keyMode(key: string): 'test' | 'live' | 'unknown' {
  if (/^(sk|rk)_test_[A-Za-z0-9]+$/.test(key)) return 'test';
  if (/^(sk|rk)_live_[A-Za-z0-9]+$/.test(key)) return 'live';
  return 'unknown';
}

/**
 * Reads the Stripe settings. Live keys are refused unless the database's
 * live-mode switch is on; test keys are refused while it's on. The API base
 * can only be overridden in a development database (for local tests).
 */
export function readStripeConfig(
  settings: { environment: string; stripe_live_mode: boolean },
  get: (name: string) => string | undefined = (name) => Deno.env.get(name),
): StripeConfig {
  const secretKey = get('STRIPE_SECRET_KEY') ?? '';
  const mode = keyMode(secretKey);
  if (mode === 'unknown') {
    throw new HttpError(503, 'payments_not_configured', 'Card payments are not set up yet.');
  }
  if (mode === 'live' && !settings.stripe_live_mode) {
    throw new HttpError(503, 'live_payments_disabled', 'Live payments are switched off.');
  }
  if (mode === 'test' && settings.stripe_live_mode) {
    throw new HttpError(503, 'payments_not_configured', 'A live payment key is required in live mode.');
  }
  const override = get('STRIPE_API_BASE');
  const apiBase = settings.environment === 'development' && override ? override.replace(/\/+$/, '') : 'https://api.stripe.com';
  return { secretKey, apiBase, livemode: mode === 'live' };
}

/** Form-encodes nested parameters the way Stripe expects (a[b][0][c]=...). */
export function formEncode(params: Record<string, unknown>, prefix = ''): string {
  const parts: string[] = [];
  const add = (key: string, value: unknown) => {
    if (value === undefined || value === null) return;
    if (Array.isArray(value)) {
      value.forEach((item, i) => add(`${key}[${i}]`, item));
    } else if (typeof value === 'object') {
      for (const [k, v] of Object.entries(value as Record<string, unknown>)) add(`${key}[${k}]`, v);
    } else {
      parts.push(`${encodeURIComponent(key)}=${encodeURIComponent(String(value))}`);
    }
  };
  for (const [k, v] of Object.entries(params)) add(prefix ? `${prefix}[${k}]` : k, v);
  return parts.join('&');
}

export class StripeApiError extends Error {
  constructor(readonly status: number, readonly code: string | null) {
    super(code ?? `stripe_${status}`);
  }
}

export async function stripeRequest<T>(
  config: StripeConfig,
  method: 'GET' | 'POST',
  path: string,
  params: Record<string, unknown> = {},
  idempotencyKey?: string,
): Promise<T> {
  const query = method === 'GET' ? formEncode(params) : '';
  const url = `${config.apiBase}${path}${query ? `?${query}` : ''}`;
  let res: Response;
  try {
    res = await fetch(url, {
      method,
      headers: {
        Authorization: `Bearer ${config.secretKey}`,
        'Stripe-Version': STRIPE_API_VERSION,
        ...(method === 'POST' ? { 'Content-Type': 'application/x-www-form-urlencoded' } : {}),
        ...(idempotencyKey ? { 'Idempotency-Key': idempotencyKey } : {}),
      },
      body: method === 'POST' ? formEncode(params) : undefined,
      signal: AbortSignal.timeout(15000),
    });
  } catch {
    throw new StripeApiError(503, 'stripe_unreachable');
  }
  const body = await res.json().catch(() => ({}));
  if (!res.ok) {
    const code = (body as { error?: { code?: string; type?: string } }).error;
    throw new StripeApiError(res.status, code?.code ?? code?.type ?? null);
  }
  return body as T;
}

export interface CheckoutSession {
  id: string;
  url: string | null;
  expires_at: number;
  payment_status: string;
  status: string | null;
  amount_total: number | null;
  currency: string | null;
  livemode: boolean;
  metadata: Record<string, string> | null;
  payment_intent: string | {
    id: string;
    latest_charge?: string | {
      id: string;
      balance_transaction?: string | { available_on?: number; fee?: number } | null;
    } | null;
  } | null;
}

/**
 * The provider's own view of a checkout session (with the charge and its
 * balance transaction), used to confirm what a webhook says before money
 * is recorded.
 */
export async function confirmCheckoutSession(config: StripeConfig, sessionId: string): Promise<Partial<NormalisedEvent>> {
  const session = await stripeRequest<CheckoutSession>(config, 'GET', `/v1/checkout/sessions/${encodeURIComponent(sessionId)}`, {
    expand: ['payment_intent.latest_charge.balance_transaction'],
  });
  const intent = typeof session.payment_intent === 'object' && session.payment_intent !== null ? session.payment_intent : null;
  const charge = intent && typeof intent.latest_charge === 'object' && intent.latest_charge !== null ? intent.latest_charge : null;
  const balance = charge && typeof charge.balance_transaction === 'object' && charge.balance_transaction !== null
    ? charge.balance_transaction
    : null;
  return {
    checkout_session_id: session.id,
    payment_status: session.payment_status,
    amount_total: session.amount_total ?? undefined,
    currency: session.currency?.toUpperCase(),
    livemode: session.livemode,
    payment_intent_id: typeof session.payment_intent === 'string' ? session.payment_intent : intent?.id,
    charge_id: charge?.id,
    settlement_available_on: int(balance?.available_on),
    provider_fee: int(balance?.fee),
    confirmed_by_api: true,
  };
}
