"use client";

import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import { Brand, NotConfigured } from "@/components/brand";
import { Field, Notice } from "@/components/ui";
import { friendlyError } from "@/lib/errors";
import { ORG_TYPES } from "@/lib/format";
import { useSession } from "@/lib/session";
import { rpc } from "@/lib/supabase";

export default function Onboarding() {
  const { configured, ready, session, access, refresh, selectOrg } = useSession();
  const router = useRouter();
  const [name, setName] = useState("");
  const [type, setType] = useState("independent_artist");
  const [country, setCountry] = useState("US");
  const [website, setWebsite] = useState("");
  const [description, setDescription] = useState("");
  const [sandbox, setSandbox] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (ready && !session) router.replace("/login");
  }, [ready, session, router]);

  if (!configured) return <NotConfigured />;

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const id = await rpc<string>("business_create_organization", {
        p_name: name,
        p_type: type,
        p_country: country,
        p_website: website.trim() || null,
        p_description: description.trim() || null,
        p_sandbox: sandbox,
      });
      selectOrg(id);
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
      <form className="card stack" style={{ maxWidth: 620, width: "100%" }} onSubmit={submit}>
        <Brand />
        <div>
          <h1>Tell us about your organisation</h1>
          <p className="muted">
            MoneyBeats reviews every business before its campaigns can go live. This usually only needs the
            basics below.
          </p>
        </div>
        {access && !access.email_confirmed ? <Notice tone="gold">Confirm your email address first (check your inbox), then come back.</Notice> : null}
        {error ? <Notice tone="red">{error}</Notice> : null}
        <Field label="Organisation name" htmlFor="org-name">
          <input id="org-name" value={name} onChange={(e) => setName(e.target.value)} required minLength={2} maxLength={80} />
        </Field>
        <div className="grid two">
          <Field label="Type" htmlFor="org-type">
            <select id="org-type" value={type} onChange={(e) => setType(e.target.value)}>
              {Object.entries(ORG_TYPES).map(([k, v]) => (
                <option key={k} value={k}>{v}</option>
              ))}
            </select>
          </Field>
          <Field label="Country" htmlFor="org-country" help="Two-letter code, like US or GB.">
            <input id="org-country" value={country} onChange={(e) => setCountry(e.target.value.toUpperCase())} maxLength={2} required pattern="[A-Za-z]{2}" />
          </Field>
        </div>
        <Field label="Website (optional)" htmlFor="org-site" help="Must start with https://">
          <input id="org-site" value={website} onChange={(e) => setWebsite(e.target.value)} placeholder="https://" />
        </Field>
        <Field label="About (optional)" htmlFor="org-about">
          <textarea id="org-about" value={description} onChange={(e) => setDescription(e.target.value)} maxLength={1000} />
        </Field>
        {access?.sandbox_allowed ? (
          <label className="check">
            <input type="checkbox" checked={sandbox} onChange={(e) => setSandbox(e.target.checked)} />
            <span>
              <strong>Sandbox organisation for testing.</strong> Approved straight away, runs only clearly labelled
              test campaigns with test funding. Never real money. (Available in {access.environment} only.)
            </span>
          </label>
        ) : null}
        <button className="btn primary block" disabled={busy}>{busy ? "Saving…" : "Create organisation"}</button>
      </form>
    </div>
  );
}
