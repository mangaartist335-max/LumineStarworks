"use client";

import { useRouter, useSearchParams } from "next/navigation";
import { Suspense, useEffect, useState } from "react";
import { Brand, NotConfigured } from "@/components/brand";
import { Notice } from "@/components/ui";
import { useSession } from "@/lib/session";
import { supabase } from "@/lib/supabase";

function Callback() {
  const { configured, refresh } = useSession();
  const params = useSearchParams();
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!configured) return;
    const code = params.get("code");
    const next = params.get("next");
    const safeNext = next && next.startsWith("/") && !next.startsWith("//") ? next : "/dashboard";
    (async () => {
      if (code) {
        const { error: err } = await supabase().auth.exchangeCodeForSession(code);
        if (err) {
          setError("This link has expired or was already used. Please sign in, or ask for a new link.");
          return;
        }
      }
      await refresh();
      router.replace(safeNext);
    })();
  }, [configured, params, refresh, router]);

  if (!configured) return <NotConfigured />;
  return (
    <div className="auth-wrap">
      <div className="auth-card card stack">
        <Brand />
        {error ? <Notice tone="red">{error}</Notice> : <p className="muted">Signing you in…</p>}
      </div>
    </div>
  );
}

export default function Page() {
  return (
    <Suspense fallback={null}>
      <Callback />
    </Suspense>
  );
}
