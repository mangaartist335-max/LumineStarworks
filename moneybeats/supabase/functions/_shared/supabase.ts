// Small, dependency-free helpers for talking to Supabase Auth, the Data API
// and Storage from inside an Edge Function.
//
// The privileged key only ever lives here, in the function's environment.
// It's read from SUPABASE_SERVICE_ROLE_KEY (provided by Supabase) or, for
// projects using the newer secret keys, from MONEYBEATS_SECRET_KEY set with
// `supabase secrets set`.

import { HttpError } from './http.ts';

export interface SupabaseEnv {
  url: string;
  publicKey: string;
  serviceKey: string;
}

export function readEnv(
  get: (name: string) => string | undefined = (name) => Deno.env.get(name),
): SupabaseEnv {
  const url = get('SUPABASE_URL');
  const publicKey = get('SUPABASE_ANON_KEY') ?? get('SUPABASE_PUBLISHABLE_KEY');
  const serviceKey = get('MONEYBEATS_SECRET_KEY') ?? get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !publicKey || !serviceKey) {
    throw new HttpError(503, 'not_configured', 'The server is not configured yet.');
  }
  return { url: url.replace(/\/+$/, ''), publicKey, serviceKey };
}

/** True for a JSON Web Token (three dot-separated parts). */
export function looksLikeJwt(value: string): boolean {
  return value.split('.').length === 3;
}

/**
 * Headers that act as the server. New-style secret keys go in `apikey` only
 * (the gateway turns them into the service role); legacy JWT keys also go in
 * Authorization.
 */
export function serviceHeaders(env: SupabaseEnv): Record<string, string> {
  return {
    apikey: env.serviceKey,
    ...(looksLikeJwt(env.serviceKey) ? { Authorization: `Bearer ${env.serviceKey}` } : {}),
  };
}

/** Headers that act as the signed-in user (Row Level Security applies). */
export function userHeaders(env: SupabaseEnv, token: string): Record<string, string> {
  return { apikey: env.publicKey, Authorization: `Bearer ${token}` };
}

export interface AuthUser {
  id: string;
  email: string | null;
  email_confirmed_at: string | null;
  created_at: string;
  last_sign_in_at: string | null;
}

/**
 * Asks the Auth server who owns [token]. This checks the signature (any key
 * type), the expiry, and that the user still exists.
 */
export async function getUser(env: SupabaseEnv, token: string): Promise<AuthUser> {
  let res: Response;
  try {
    res = await fetch(`${env.url}/auth/v1/user`, { headers: userHeaders(env, token) });
  } catch {
    throw new HttpError(503, 'auth_unavailable', 'Sign-in checks are unavailable right now.');
  }
  if (res.status === 401 || res.status === 403 || res.status === 404) {
    await res.body?.cancel();
    throw new HttpError(401, 'not_authenticated', 'Your session has ended. Please sign in again.');
  }
  if (!res.ok) {
    await res.body?.cancel();
    throw new HttpError(503, 'auth_unavailable', 'Sign-in checks are unavailable right now.');
  }
  return await res.json() as AuthUser;
}

/** A Data API error (PostgREST), with the Postgres error message as `code`. */
export class DatabaseError extends Error {
  constructor(readonly status: number, readonly pgCode: string | null, message: string) {
    super(message);
  }
}

async function readDatabaseError(res: Response): Promise<DatabaseError> {
  let body: { code?: string; message?: string } = {};
  try {
    body = await res.json();
  } catch {
    // Not JSON; keep the defaults.
  }
  return new DatabaseError(res.status, body.code ?? null, body.message ?? 'database_error');
}

/** Calls a database function as the server. */
export async function serviceRpc<T>(
  env: SupabaseEnv,
  fn: string,
  args: Record<string, unknown>,
): Promise<T> {
  const res = await fetch(`${env.url}/rest/v1/rpc/${fn}`, {
    method: 'POST',
    headers: { ...serviceHeaders(env), 'Content-Type': 'application/json' },
    body: JSON.stringify(args),
  });
  if (!res.ok) throw await readDatabaseError(res);
  // Functions that return nothing answer 204 with an empty body.
  const text = await res.text();
  return (text ? JSON.parse(text) : null) as T;
}

/** Reads rows as the user (Row Level Security decides what comes back). */
export async function userSelect<T>(
  env: SupabaseEnv,
  token: string,
  table: string,
  query: string,
): Promise<T[]> {
  const res = await fetch(`${env.url}/rest/v1/${table}?${query}`, {
    headers: userHeaders(env, token),
  });
  if (!res.ok) throw await readDatabaseError(res);
  return await res.json() as T[];
}

/** Lists the files in [prefix] of a Storage bucket, as the server. */
export async function listStorage(env: SupabaseEnv, bucket: string, prefix: string): Promise<string[]> {
  const res = await fetch(`${env.url}/storage/v1/object/list/${bucket}`, {
    method: 'POST',
    headers: { ...serviceHeaders(env), 'Content-Type': 'application/json' },
    body: JSON.stringify({ prefix, limit: 1000, offset: 0 }),
  });
  if (!res.ok) {
    await res.body?.cancel();
    throw new HttpError(503, 'storage_unavailable', 'File storage is unavailable right now.');
  }
  const items = await res.json() as { name: string; id: string | null }[];
  // Folders come back with a null id; only files are removed.
  return items.filter((i) => i.id !== null).map((i) => `${prefix}/${i.name}`);
}

/** Removes files from a Storage bucket, as the server. */
export async function removeStorage(env: SupabaseEnv, bucket: string, paths: string[]): Promise<void> {
  if (paths.length === 0) return;
  const res = await fetch(`${env.url}/storage/v1/object/${bucket}`, {
    method: 'DELETE',
    headers: { ...serviceHeaders(env), 'Content-Type': 'application/json' },
    body: JSON.stringify({ prefixes: paths }),
  });
  await res.body?.cancel();
  if (!res.ok) {
    throw new HttpError(503, 'storage_unavailable', 'File storage is unavailable right now.');
  }
}

/** Deletes an Auth user (and, through foreign keys, all their cloud data). */
export async function deleteAuthUser(env: SupabaseEnv, userId: string): Promise<void> {
  const res = await fetch(`${env.url}/auth/v1/admin/users/${userId}`, {
    method: 'DELETE',
    headers: serviceHeaders(env),
  });
  await res.body?.cancel();
  if (!res.ok && res.status !== 404) {
    throw new HttpError(503, 'auth_unavailable', 'The account could not be deleted right now. Please try again.');
  }
}
