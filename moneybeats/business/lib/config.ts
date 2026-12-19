// MoneyBeats Business connects to the same Supabase project as the music
// app, using ONLY the public client key. Privileged keys are refused here so
// they can never end up in the browser bundle by mistake.

export type BusinessConfig =
  | { ok: true; url: string; key: string }
  | { ok: false; reason: "missing" | "privileged_key" | "insecure_url" };

function jwtRole(key: string): string | null {
  const parts = key.split(".");
  if (parts.length !== 3) return null;
  try {
    const padded = parts[1].replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(parts[1].length / 4) * 4, "=");
    const json = JSON.parse(atob(padded));
    return typeof json.role === "string" ? json.role : null;
  } catch {
    return null;
  }
}

export function readConfig(url: string | undefined, key: string | undefined): BusinessConfig {
  const u = (url ?? "").trim().replace(/\/+$/, "");
  const k = (key ?? "").trim();
  if (!u || !k) return { ok: false, reason: "missing" };
  if (k.startsWith("sb_secret_")) return { ok: false, reason: "privileged_key" };
  const role = jwtRole(k);
  if (role !== null && role !== "anon") return { ok: false, reason: "privileged_key" };
  if (role === null && !k.startsWith("sb_publishable_")) return { ok: false, reason: "privileged_key" };
  const local = /^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(u);
  if (!local && !/^https:\/\/[A-Za-z0-9.-]+(:\d+)?$/.test(u)) return { ok: false, reason: "insecure_url" };
  return { ok: true, url: u, key: k };
}

export const config: BusinessConfig = readConfig(
  process.env.NEXT_PUBLIC_SUPABASE_URL,
  process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
);
