"use client";

import Link from "next/link";
import { useState } from "react";
import { Brand, NotConfigured } from "@/components/brand";
import { Field } from "@/components/ui";
import { useSession } from "@/lib/session";
import { supabase } from "@/lib/supabase";

export default function Forgot() {
  const { configured } = useSession();
  const [email, setEmail] = useState("");
  const [sent, setSent] = useState(false);

  if (!configured) return <NotConfigured />;

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    await supabase().auth.resetPasswordForEmail(email.trim(), {
      redirectTo: `${window.location.origin}/auth/callback?next=/settings`,
    });
    // Same answer whether or not the email has an account.
    setSent(true);
  }

  return (
    <div className="auth-wrap">
      <form className="auth-card card stack" onSubmit={submit}>
        <Brand />
        <h1>Reset your password</h1>
        {sent ? (
          <p className="muted">If that email has an account, a reset link is on its way. Open it, then choose a new password in Settings.</p>
        ) : (
          <>
            <Field label="Email" htmlFor="email">
              <input id="email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} required />
            </Field>
            <button className="btn primary block">Send reset link</button>
          </>
        )}
        <Link className="small" href="/login">Back to sign in</Link>
      </form>
    </div>
  );
}
