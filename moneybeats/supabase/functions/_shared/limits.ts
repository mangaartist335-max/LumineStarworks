// Per-user rate limits, counted in the database so every function instance
// shares them.

import { HttpError } from './http.ts';
import { serviceRpc, type SupabaseEnv } from './supabase.ts';

export interface Limit {
  bucket: string;
  max: number;
  windowSeconds: number;
}

export const LIMITS = {
  syncListening: { bucket: 'sync-listening', max: 60, windowSeconds: 60 },
  registerDevice: { bucket: 'register-device', max: 30, windowSeconds: 3600 },
  revokeDevice: { bucket: 'revoke-device', max: 30, windowSeconds: 3600 },
  exportData: { bucket: 'export-data', max: 10, windowSeconds: 3600 },
  deleteAccount: { bucket: 'delete-account', max: 5, windowSeconds: 3600 },
  businessCheckout: { bucket: 'business-checkout', max: 20, windowSeconds: 3600 },
  campaignSubmit: { bucket: 'campaign-submit', max: 30, windowSeconds: 3600 },
  campaignAsset: { bucket: 'campaign-asset', max: 60, windowSeconds: 3600 },
  financeRefund: { bucket: 'finance-refund', max: 30, windowSeconds: 3600 },
} satisfies Record<string, Limit>;

export async function enforceRateLimit(env: SupabaseEnv, userId: string, limit: Limit): Promise<void> {
  const allowed = await serviceRpc<boolean>(env, 'consume_rate_limit', {
    p_user_id: userId,
    p_bucket: limit.bucket,
    p_max: limit.max,
    p_window_seconds: limit.windowSeconds,
  });
  if (!allowed) {
    throw new HttpError(
      429,
      'rate_limited',
      'You\'re doing that a lot. Please wait a little and try again.',
      undefined,
      { 'Retry-After': String(limit.windowSeconds) },
    );
  }
}
