/* eslint-disable @next/next/no-img-element */
"use client";

import { KeyRound } from "lucide-react";
import { useCallback, useEffect, useState } from "react";
import { Field, Notice } from "./ui";
import { useSession } from "@/lib/session";
import { supabase } from "@/lib/supabase";

/**
 * Authenticator-app (TOTP) second factor. MoneyBeats staff tools need it;
 * anyone can turn it on for extra protection.
 */
export function MfaPanel({ compact = false }: { compact?: boolean }) {
  const { refresh } = useSession();
  const [factorId, setFactorId] = useState<string | null>(null);
  const [aal, setAal] = useState<string>("aal1");
  const [enrolling, setEnrolling] = useState<{ id: string; qr: string; secret: string } | null>(null);
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  const [version, setVersion] = useState(0);
  const load = useCallback(async () => setVersion((v) => v + 1), []);

  useEffect(() => {
    (async () => {
      const auth = supabase().auth;
      const [{ data: factors }, { data: level }] = await Promise.all([auth.mfa.listFactors(), auth.mfa.getAuthenticatorAssuranceLevel()]);
      const verified = factors?.totp.find((f) => f.status === "verified");
      setFactorId(verified?.id ?? null);
      setAal(level?.currentLevel ?? "aal1");
    })();
  }, [version]);

  async function enrol() {
    setError(null);
    const auth = supabase().auth;
    // Clear half-finished enrolments first.
    const { data: factors } = await auth.mfa.listFactors();
    for (const f of factors?.all ?? []) {
      if (f.status !== "verified") await auth.mfa.unenroll({ factorId: f.id });
    }
    const { data, error: err } = await auth.mfa.enroll({ factorType: "totp", friendlyName: `MoneyBeats ${new Date().toISOString().slice(0, 10)}` });
    if (err || !data) {
      setError("Two-step sign-in isn't available right now.");
      return;
    }
    setEnrolling({ id: data.id, qr: data.totp.qr_code, secret: data.totp.secret });
  }

  async function verify(id: string) {
    setBusy(true);
    setError(null);
    const { error: err } = await supabase().auth.mfa.challengeAndVerify({ factorId: id, code: code.trim() });
    setBusy(false);
    if (err) {
      setError("That code didn't work. Check your authenticator app and try again.");
      return;
    }
    setEnrolling(null);
    setCode("");
    await load();
    await refresh();
  }

  if (aal === "aal2" && factorId && !enrolling) {
    return compact ? null : <Notice tone="green">Two-step sign-in is on and confirmed for this session.</Notice>;
  }

  return (
    <div className="card stack">
      <h2><KeyRound size={18} style={{ verticalAlign: "-3px" }} /> Two-step sign-in</h2>
      {error ? <Notice tone="red">{error}</Notice> : null}
      {enrolling ? (
        <>
          <p className="muted" style={{ margin: 0 }}>Scan this with an authenticator app, then enter the 6-digit code it shows.</p>
          <img src={enrolling.qr} alt="Authenticator QR code" width={180} height={180} style={{ background: "#fff", borderRadius: 12, padding: 8 }} />
          <div className="code" data-testid="totp-secret">{enrolling.secret}</div>
          <Field label="Code" htmlFor="mfa-code"><input id="mfa-code" inputMode="numeric" autoComplete="one-time-code" value={code} onChange={(e) => setCode(e.target.value)} maxLength={6} /></Field>
          <button className="btn primary" disabled={busy || code.trim().length !== 6} onClick={() => verify(enrolling.id)}>Confirm</button>
        </>
      ) : factorId ? (
        <>
          <p className="muted" style={{ margin: 0 }}>Enter the code from your authenticator app to continue.</p>
          <Field label="Code" htmlFor="mfa-code"><input id="mfa-code" inputMode="numeric" autoComplete="one-time-code" value={code} onChange={(e) => setCode(e.target.value)} maxLength={6} /></Field>
          <button className="btn primary" disabled={busy || code.trim().length !== 6} onClick={() => verify(factorId)}>Verify</button>
        </>
      ) : (
        <>
          <p className="muted" style={{ margin: 0 }}>Add an authenticator app for a second sign-in step. MoneyBeats staff tools require it.</p>
          <button className="btn primary" onClick={enrol}>Set up two-step sign-in</button>
        </>
      )}
    </div>
  );
}
