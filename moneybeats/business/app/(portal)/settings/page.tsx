"use client";

import { Handshake } from "lucide-react";
import { useEffect, useState } from "react";
import { MfaPanel } from "@/components/mfa";
import { Field, Notice, StatusBadge } from "@/components/ui";
import { friendlyError } from "@/lib/errors";
import { ORG_TYPES } from "@/lib/format";
import { canManage, useSession } from "@/lib/session";
import { rpc, supabase } from "@/lib/supabase";

interface Org {
  organization_name: string;
  organization_type: string;
  country_code: string;
  website: string | null;
  description: string | null;
  verification_status: string;
  review_note: string | null;
}

export default function Settings() {
  const { org, access, refresh } = useSession();
  const [profile, setProfile] = useState<Org | null>(null);
  const [password, setPassword] = useState("");
  const [message, setMessage] = useState<{ tone: "red" | "green"; text: string } | null>(null);

  useEffect(() => {
    if (!org) return;
    supabase().from("organizations").select("organization_name, organization_type, country_code, website, description, verification_status, review_note")
      .eq("organization_id", org.organization_id).maybeSingle().then(({ data }) => setProfile(data as Org | null));
  }, [org]);

  async function run(fn: () => Promise<unknown>, ok: string) {
    setMessage(null);
    try {
      await fn();
      setMessage({ tone: "green", text: ok });
      await refresh();
    } catch (err) {
      setMessage({ tone: "red", text: friendlyError(err).message });
    }
  }

  const locked = profile ? ["approved", "suspended", "rejected"].includes(profile.verification_status) : false;
  const terms = access?.current_terms;

  return (
    <div className="stack" style={{ gap: 20 }}>
      <div className="page-head"><div><h1>Settings</h1><p>Your organisation, the business terms and your sign-in security.</p></div></div>
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      {org && profile ? (
        <form className="card stack" onSubmit={(e) => {
          e.preventDefault();
          run(() => rpc("business_update_organization", {
            p_org: org.organization_id,
            p_name: locked ? null : profile.organization_name,
            p_type: locked ? null : profile.organization_type,
            p_country: profile.country_code,
            p_website: profile.website ?? "",
            p_description: profile.description ?? "",
          }), "Organisation saved.");
        }}>
          <div className="spread"><h2>Organisation</h2><StatusBadge status={profile.verification_status} /></div>
          {profile.review_note ? <Notice tone="gold">MoneyBeats note: {profile.review_note}</Notice> : null}
          <div className="grid two">
            <Field label="Name" htmlFor="s-name" help={locked ? "Fixed after review; contact MoneyBeats to change it." : undefined}>
              <input id="s-name" value={profile.organization_name} disabled={locked || !canManage(org)} onChange={(e) => setProfile({ ...profile, organization_name: e.target.value })} />
            </Field>
            <Field label="Type" htmlFor="s-type">
              <select id="s-type" value={profile.organization_type} disabled={locked || !canManage(org)} onChange={(e) => setProfile({ ...profile, organization_type: e.target.value })}>
                {Object.entries(ORG_TYPES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
              </select>
            </Field>
            <Field label="Country" htmlFor="s-country"><input id="s-country" maxLength={2} value={profile.country_code} disabled={!canManage(org)} onChange={(e) => setProfile({ ...profile, country_code: e.target.value.toUpperCase() })} /></Field>
            <Field label="Website" htmlFor="s-site"><input id="s-site" value={profile.website ?? ""} disabled={!canManage(org)} onChange={(e) => setProfile({ ...profile, website: e.target.value })} /></Field>
          </div>
          <Field label="About" htmlFor="s-about"><textarea id="s-about" value={profile.description ?? ""} disabled={!canManage(org)} onChange={(e) => setProfile({ ...profile, description: e.target.value })} /></Field>
          {canManage(org) ? <button className="btn primary">Save organisation</button> : null}
        </form>
      ) : null}

      {org && terms ? (
        <div className="card stack">
          <h2><Handshake size={18} style={{ verticalAlign: "-3px" }} /> {terms.title}</h2>
          <p className="muted" style={{ margin: 0 }}>{terms.summary}</p>
          {terms.is_draft ? <Notice tone="gold">These terms are a draft awaiting legal review. Real-money campaigns stay off until final terms are published.</Notice> : null}
          {org.has_current_agreement ? (
            <Notice tone="green">{org.organization_name} accepted version {terms.version}.</Notice>
          ) : org.role === "owner" ? (
            <button className="btn primary" onClick={() => run(() => rpc("business_accept_terms", { p_org: org.organization_id, p_terms_version: terms.version }), "Terms accepted.")}>
              Accept on behalf of {org.organization_name}
            </button>
          ) : (
            <p className="small muted" style={{ margin: 0 }}>An owner of {org.organization_name} needs to accept these.</p>
          )}
        </div>
      ) : null}

      <MfaPanel />

      <form className="card stack" onSubmit={(e) => {
        e.preventDefault();
        run(async () => {
          const { error } = await supabase().auth.updateUser({ password });
          if (error) throw { message: "invalid_field", details: "password" };
          setPassword("");
        }, "Password updated.");
      }}>
        <h2>Password</h2>
        <Field label="New password" htmlFor="s-pass" help="At least 8 characters, with letters and numbers.">
          <input id="s-pass" type="password" autoComplete="new-password" value={password} onChange={(e) => setPassword(e.target.value)} />
        </Field>
        <button className="btn" disabled={password.length < 8}>Change password</button>
      </form>
    </div>
  );
}
