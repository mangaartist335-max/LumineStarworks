"use client";

import Link from "next/link";
import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useState } from "react";
import { Brand, NotConfigured } from "@/components/brand";
import { Notice } from "@/components/ui";
import { friendlyError } from "@/lib/errors";
import { useSession } from "@/lib/session";
import { rpc } from "@/lib/supabase";

function Invite() {
  const { configured, session, refresh, selectOrg } = useSession();
  const params = useSearchParams();
  const router = useRouter();
  const [token, setToken] = useState(params.get("token") ?? "");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  if (!configured) return <NotConfigured />;

  async function accept() {
    setBusy(true);
    setError(null);
    try {
      const org = await rpc<string>("accept_organization_invitation", { p_token: token.trim() });
      selectOrg(org);
      await refresh();
      router.replace("/dashboard");
    } catch (err) {
      setError(friendlyError(err).message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="auth-wrap">
      <div className="auth-card card stack">
        <Brand />
        <h1>Join your team</h1>
        {!session ? (
          <>
            <p className="muted">Sign in (or create an account) with the email address the invitation was sent to, then open this link again.</p>
            <div className="row">
              <Link className="btn primary" href="/login">Sign in</Link>
              <Link className="btn" href="/register">Create account</Link>
            </div>
          </>
        ) : (
          <>
            <p className="muted">Paste the invitation code your colleague shared with you.</p>
            {error ? <Notice tone="red">{error}</Notice> : null}
            <input aria-label="Invitation code" value={token} onChange={(e) => setToken(e.target.value)} />
            <button className="btn primary block" onClick={accept} disabled={busy || token.trim().length < 10}>
              {busy ? "Joining…" : "Accept invitation"}
            </button>
          </>
        )}
      </div>
    </div>
  );
}

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Invite />
    </Suspense>
  );
}
