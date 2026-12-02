// Partner callbacks (BitLabs first), plus exact money parsing.
//
// IMPORTANT: BitLabs is prepared but switched off. Its developer
// documentation couldn't be reached while this was written, so the
// verification below follows BitLabs' published scheme as remembered
// (an HMAC-SHA1 of the full callback URL without its `hash` parameter,
// keyed with the app secret, hex encoded). Check it, and the placeholder
// names in the callback URL template, against the current BitLabs docs
// before enabling the partner (docs/COMMERCIAL.md, "Partners").

import { safeEqual } from './auth.ts';
import { HttpError } from './http.ts';

/** "12.34" -> 1234. Exact decimal parsing, never floating point. */
export function decimalToMinor(value: string | null, maxMinor = 1_000_000): number {
  if (value === null) throw new HttpError(400, 'invalid_amount', 'The amount is missing.');
  const text = value.trim();
  const match = /^(\d{1,7})(?:\.(\d{1,6}))?$/.exec(text);
  if (!match) throw new HttpError(400, 'invalid_amount', 'The amount is not a valid number.');
  const whole = Number(match[1]);
  const fraction = (match[2] ?? '').padEnd(6, '0');
  // Round half up at the cent.
  const cents = Number(fraction.slice(0, 2)) + (Number(fraction[2]) >= 5 ? 1 : 0);
  const minor = whole * 100 + cents;
  if (!Number.isSafeInteger(minor) || minor > maxMinor) {
    throw new HttpError(400, 'invalid_amount', 'The amount is out of range.');
  }
  return minor;
}

export async function hmacSha1Hex(secret: string, payload: string): Promise<string> {
  const encoder = new TextEncoder();
  const key = await crypto.subtle.importKey('raw', encoder.encode(secret), { name: 'HMAC', hash: 'SHA-1' }, false, ['sign']);
  const signature = new Uint8Array(await crypto.subtle.sign('HMAC', key, encoder.encode(payload)));
  return Array.from(signature).map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** The URL exactly as the partner signed it, without the `hash` parameter. */
export function unsignedUrl(publicBase: string, search: string): { signed: string; hash: string | null } {
  const params = search.startsWith('?') ? search.slice(1) : search;
  const parts = params.split('&').filter((p) => p.length > 0);
  const hashPart = parts.find((p) => p.startsWith('hash='));
  const rest = parts.filter((p) => !p.startsWith('hash='));
  return {
    signed: rest.length > 0 ? `${publicBase}?${rest.join('&')}` : publicBase,
    hash: hashPart ? decodeURIComponent(hashPart.slice(5)) : null,
  };
}

export async function verifyBitlabsHash(publicBase: string, search: string, secret: string): Promise<boolean> {
  const { signed, hash } = unsignedUrl(publicBase, search);
  if (!hash || !/^[a-f0-9]{40}$/i.test(hash)) return false;
  return safeEqual(hash.toLowerCase(), await hmacSha1Hex(secret, signed));
}

export type ConversionType = 'complete' | 'screenout' | 'start_bonus' | 'reconciliation' | 'other';

export interface PartnerCallback {
  partnerUid: string;
  transactionId: string;
  type: ConversionType;
  revenueMinor: number;
  activity: string | null;
}

const TYPES: Record<string, ConversionType> = {
  COMPLETE: 'complete',
  SCREENOUT: 'screenout',
  START_BONUS: 'start_bonus',
  RECONCILIATION: 'reconciliation',
};

/**
 * Reads the callback parameters. The names come from MoneyBeats' own
 * callback URL template (configured in the partner dashboard):
 *   ?uid=<user id>&tx=<transaction id>&type=<type>&raw=<USD revenue>&offer=<offer id>&hash=<signature>
 */
export function parseBitlabsCallback(params: URLSearchParams): PartnerCallback {
  const uid = params.get('uid') ?? '';
  const tx = params.get('tx') ?? '';
  if (!/^mb_[a-f0-9]{24}$/.test(uid)) throw new HttpError(400, 'invalid_callback', 'Unknown user parameter.');
  if (!/^[A-Za-z0-9_.:-]{1,128}$/.test(tx)) throw new HttpError(400, 'invalid_callback', 'Invalid transaction id.');
  const offer = params.get('offer');
  return {
    partnerUid: uid,
    transactionId: tx,
    type: TYPES[(params.get('type') ?? '').toUpperCase()] ?? 'other',
    revenueMinor: decimalToMinor((params.get('raw') ?? '0').replace(/^-/, '')),
    activity: offer && /^[A-Za-z0-9_.:-]{1,128}$/.test(offer) ? offer : null,
  };
}
