// Who is calling? Every user-facing function starts with requireUser(), and
// takes the user id from the verified token, never from the request body.

import { HttpError } from './http.ts';
import { getUser, type AuthUser, type SupabaseEnv } from './supabase.ts';

export interface JwtClaims {
  sub?: string;
  role?: string;
  session_id?: string;
  iat?: number;
  exp?: number;
  amr?: { method: string; timestamp: number }[];
  [key: string]: unknown;
}

export interface VerifiedUser {
  id: string;
  email: string | null;
  emailConfirmed: boolean;
  claims: JwtClaims;
  token: string;
  account: AuthUser;
}

/** Reads a JWT's payload without checking it. Only use after verification. */
export function decodeClaims(token: string): JwtClaims | null {
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  try {
    const padded = parts[1].replace(/-/g, '+').replace(/_/g, '/')
      .padEnd(Math.ceil(parts[1].length / 4) * 4, '=');
    const claims = JSON.parse(atob(padded));
    return typeof claims === 'object' && claims !== null ? claims as JwtClaims : null;
  } catch {
    return null;
  }
}

export function bearerToken(req: Request): string | null {
  const header = req.headers.get('Authorization') ?? '';
  const match = /^Bearer\s+(\S+)$/i.exec(header.trim());
  return match ? match[1] : null;
}

type UserLookup = (env: SupabaseEnv, token: string) => Promise<AuthUser>;

/**
 * Verifies the caller with the Auth server. Public keys (anon/publishable)
 * and service keys aren't users, so they're refused here.
 */
export async function requireUser(
  req: Request,
  env: SupabaseEnv,
  lookup: UserLookup = getUser,
): Promise<VerifiedUser> {
  const token = bearerToken(req);
  if (!token) {
    throw new HttpError(401, 'not_authenticated', 'Sign in to continue.');
  }
  const claims = decodeClaims(token);
  if (!claims || claims.role !== 'authenticated' || typeof claims.sub !== 'string') {
    throw new HttpError(401, 'not_authenticated', 'Sign in to continue.');
  }
  const account = await lookup(env, token);
  if (account.id !== claims.sub) {
    throw new HttpError(401, 'not_authenticated', 'Sign in to continue.');
  }
  return {
    id: account.id,
    email: account.email,
    emailConfirmed: account.email_confirmed_at !== null,
    claims,
    token,
    account,
  };
}

/**
 * True when the user proved who they are (password, link or code) within
 * [maxAgeSeconds]. Refreshing a session doesn't count: the `amr` times only
 * change on a real sign-in.
 */
export function recentlyAuthenticated(
  claims: JwtClaims,
  maxAgeSeconds: number,
  nowSeconds = Math.floor(Date.now() / 1000),
): boolean {
  const latest = Math.max(0, ...(claims.amr ?? []).map((a) => Number(a.timestamp) || 0));
  return latest > 0 && nowSeconds - latest <= maxAgeSeconds && latest <= nowSeconds + 60;
}

/** Constant-time string comparison. */
export function safeEqual(a: string, b: string): boolean {
  const left = new TextEncoder().encode(a);
  const right = new TextEncoder().encode(b);
  let diff = left.length ^ right.length;
  const length = Math.max(left.length, right.length);
  for (let i = 0; i < length; i++) {
    diff |= (left[i] ?? 0) ^ (right[i] ?? 0);
  }
  return diff === 0;
}

/**
 * Admin-only functions: the caller must present the project's service key.
 * Signed-in users, however privileged their metadata claims to be, are
 * refused.
 */
export function requireServiceKey(req: Request, env: SupabaseEnv): void {
  const presented = bearerToken(req) ?? req.headers.get('apikey') ?? '';
  if (presented.length === 0 || !safeEqual(presented, env.serviceKey)) {
    throw new HttpError(403, 'forbidden', 'This endpoint is for the server only.');
  }
}
