"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { Brand, NotConfigured } from "@/components/brand";
import { Field, Notice } from "@/components/ui";
import { useSession } from "@/lib/session";
import { supabase } from "@/lib/supabase";

export default function Login() {
  const { configured, refresh } = useSession();
  const router = useRouter();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (!configured) return <NotConfigured />;

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    const { error: err } = await supabase().auth.signInWithPassword({ email: email.trim(), password });
    setBusy(false);
    if (err) {
      setError(
        err.message.toLowerCase().includes("confirm")
          ? "Please confirm your email address first (check your inbox)."
          : "That email and password don't match. Please try again.",
      );
      return;
    }
    await refresh();
    router.replace("/dashboard");
  }

  return (
    <div className="auth-wrap">
      <form className="auth-card card stack" onSubmit={submit}>
        <Brand />
        <div>
          <h1>Welcome back</h1>
          <p className="muted">Sign in to MoneyBeats Business.</p>
        </div>
        {error ? <Notice tone="red">{error}</Notice> : null}
        <Field label="Email" htmlFor="email">
          <input id="email" type="email" autoComplete="email" value={email} onChange={(e) => setEmail(e.target.value)} required />
        </Field>
        <Field label="Password" htmlFor="password">
          <input id="password" type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} required />
        </Field>
        <button className="btn primary block" disabled={busy}>{busy ? "Signing in…" : "Sign in"}</button>
        <div className="spread small">
          <Link href="/forgot">Forgot your password?</Link>
          <Link href="/register">Create an account</Link>
        </div>
      </form>
    </div>
  );
}
