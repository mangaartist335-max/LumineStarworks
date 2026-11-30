"use client";

import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { config } from "./config";

let client: SupabaseClient | null = null;

/** The browser client (public key only; every rule is enforced by the database). */
export function supabase(): SupabaseClient {
  if (!config.ok) throw new Error("MoneyBeats Business is not connected to a backend.");
  if (!client) {
    client = createClient(config.url, config.key, {
      auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: false, flowType: "pkce" },
    });
  }
  return client;
}

/** Calls a database function and throws its error (with code and detail). */
export async function rpc<T>(fn: string, args: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await supabase().rpc(fn, args);
  if (error) throw error;
  return data as T;
}

/** Calls an Edge Function; surfaces its { error: { code, message } } body. */
export async function invoke<T>(fn: string, body: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase().functions.invoke(fn, { body });
  if (error) {
    const context = (error as { context?: Response }).context;
    if (context && typeof context.json === "function") {
      const payload = await context.json().catch(() => null);
      if (payload?.error?.code) throw { message: payload.error.code, details: payload.error.message };
    }
    throw { message: "request_failed" };
  }
  return data as T;
}
