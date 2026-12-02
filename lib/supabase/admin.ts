import "server-only";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";

let cached: SupabaseClient | null = null;

/**
 * A Supabase client with the secret (service-role) key. It bypasses Row
 * Level Security, so it's only ever used on the server for things no user
 * may do themselves: recording paid plans from verified Stripe webhooks and
 * deleting an account after its subscription is cancelled.
 *
 * Returns null when the key isn't configured, so callers can fail politely.
 */
export function createAdminClient(): SupabaseClient | null {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = (process.env.SUPABASE_SECRET_KEY || process.env.SUPABASE_SERVICE_ROLE_KEY)?.trim();
  if (!url || !key) return null;
  if (!cached) {
    cached = createClient(url, key, {
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
    });
  }
  return cached;
}
