"use client";

import Link from "next/link";
import { useState } from "react";
import { Brand, NotConfigured } from "@/components/brand";
import { Field, Notice } from "@/components/ui";
import { useSession } from "@/lib/session";
import { supabase } from "@/lib/supabase";

export default function Register() {
  const { configured } = useSession();
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sent, setSent] = useState(false);

  if (!configured) return <NotConfigured />;

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (password.length < 8 || !/[A-Za-z]/.test(password) || !/\d/.test(password)) {
      setError("Use at least 8 characters, with letters and numbers.");
      return;
    }
    setBusy(true);
    setError(null);
    const { error: err } = await supabase().auth.signUp({
      email: email.trim(),
      password,
      options: {
        data: { display_name: name.trim() },
        emailRedirectTo: `${window.location.origin}/auth/callback`,
      },
    });
    setBusy(false);
    if (err) {
      setError(err.message.includes("already") ? "That email already has an account. Try signing in." : "We couldn't create the account. Please check the details.");
      return;
    }
    setSent(true);
  }

  return (
    <div className="auth-wrap">
      <form className="auth-card card stack" onSubmit={submit}>
        <Brand />
        {sent ? (
          <>
            <h1>Check your inbox</h1>
            <p className="muted">
              We sent a confirmation link to <strong>{email}</strong>. Open it on this device to finish setting up
              your business account.
            </p>
            <Link className="btn" href="/login">Back to sign in</Link>
          </>
        ) : (
          <>
            <div>
              <h1>Create your business account</h1>
              <p className="muted">One account for you; you&apos;ll add your organisation next.</p>
            </div>
            {error ? <Notice tone="red">{error}</Notice> : null}
            <Field label="Your name" htmlFor="name">
              <input id="name" value={name} onChange={(e) => setName(e.target.value)} required maxLength={50} autoComplete="name" />
            </Field>
            <Field label="Work email" htmlFor="email">
              <input id="email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} required autoComplete="email" />
            </Field>
            <Field label="Password" htmlFor="password" help="At least 8 characters, with letters and numbers.">
              <input id="password" type="password" value={password} onChange={(e) => setPassword(e.target.value)} required autoComplete="new-password" />
            </Field>
            <button className="btn primary block" disabled={busy}>{busy ? "Creating…" : "Create account"}</button>
            <p className="small muted" style={{ margin: 0 }}>
              We only ask for what we need to run your account. No bank or identity documents are collected.
            </p>
            <Link className="small" href="/login">I already have an account</Link>
          </>
        )}
      </form>
    </div>
  );
}
