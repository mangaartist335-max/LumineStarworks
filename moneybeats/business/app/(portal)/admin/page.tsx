"use client";

import { RefreshCw } from "lucide-react";
import { useCallback, useEffect, useState } from "react";
import { MfaPanel } from "@/components/mfa";
import { Field, Loading, Notice, SandboxBadge, StatusBadge } from "@/components/ui";
import { friendlyError } from "@/lib/errors";
import { formatDate, formatMoney, formatPercent, ORG_TYPES } from "@/lib/format";
import { useSession } from "@/lib/session";
import { invoke, rpc } from "@/lib/supabase";

/* eslint-disable @typescript-eslint/no-explicit-any */

const TABS = [
  ["overview", "Overview"],
  ["organizations", "Businesses"],
  ["campaigns", "Campaign review"],
  ["funding", "Funding & reconciliation"],
  ["participation", "Participation review"],
  ["pricing", "Pricing policies"],
  ["partners", "Partners"],
  ["flags", "Switches"],
  ["audit", "Audit log"],
  ["staff", "Staff roles"],
] as const;
type Tab = (typeof TABS)[number][0];

export default function Admin() {
  const { access, session } = useSession();
  const [tab, setTab] = useState<Tab>("overview");
  const [aal, setAal] = useState<string | null>(null);

  useEffect(() => {
    if (!session) return;
    import("@/lib/supabase").then(({ supabase }) =>
      supabase().auth.mfa.getAuthenticatorAssuranceLevel().then(({ data }) => setAal(data?.currentLevel ?? "aal1")),
    );
  }, [session]);

  if (!access) return <Loading />;
  if (access.staff_roles.length === 0) return <Notice tone="gold">This area is for MoneyBeats staff.</Notice>;
  if (aal === null) return <Loading />;
  if (access.mfa_required_for_staff && aal !== "aal2") {
    return (
      <div className="stack">
        <div className="page-head"><div><h1>MoneyBeats admin</h1><p>Staff tools need your second sign-in step.</p></div></div>
        <MfaPanel />
      </div>
    );
  }

  return (
    <div className="stack" style={{ gap: 18 }}>
      <div className="page-head">
        <div>
          <h1>MoneyBeats admin</h1>
          <p>Your roles: {access.staff_roles.map((r) => r.replace(/_/g, " ")).join(", ")}. Every action here is audited.</p>
        </div>
      </div>
      <div className="tabs" role="tablist">
        {TABS.map(([key, label]) => (
          <button key={key} role="tab" aria-selected={tab === key} className={tab === key ? "active" : ""} onClick={() => setTab(key)}>{label}</button>
        ))}
      </div>
      {tab === "overview" ? <Overview /> : null}
      {tab === "organizations" ? <Organizations /> : null}
      {tab === "campaigns" ? <Campaigns /> : null}
      {tab === "funding" ? <Funding /> : null}
      {tab === "participation" ? <Participation /> : null}
      {tab === "pricing" ? <PricingPolicies /> : null}
      {tab === "partners" ? <Partners /> : null}
      {tab === "flags" ? <Flags /> : null}
      {tab === "audit" ? <Audit /> : null}
      {tab === "staff" ? <Staff /> : null}
    </div>
  );
}

function useLoader<T>(fn: () => Promise<T>) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState<string | null>(null);
  const reload = useCallback(() => {
    fn().then((d) => {
      setData(d);
      setError(null);
    }).catch((err) => setError(friendlyError(err).message));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  useEffect(() => {
    reload();
  }, [reload]);
  return { data, error, reload };
}

function useAction(reload: () => void) {
  const [message, setMessage] = useState<{ tone: "green" | "red"; text: string } | null>(null);
  const run = async (fn: () => Promise<unknown>, ok: string) => {
    setMessage(null);
    try {
      await fn();
      setMessage({ tone: "green", text: ok });
      reload();
    } catch (err) {
      setMessage({ tone: "red", text: friendlyError(err).message });
    }
  };
  return { message, run, banner: message ? <Notice tone={message.tone}>{message.text}</Notice> : null };
}

const ask = (question: string, fallback = "") => window.prompt(question, fallback);

function Overview() {
  const overview = useLoader(() => rpc<any>("admin_overview"));
  const report = useLoader(() => rpc<any>("admin_commercial_report", {}).catch(() => null));
  if (overview.error) return <Notice tone="red">{overview.error}</Notice>;
  if (!overview.data) return <Loading />;
  const o = overview.data;
  const tiles = [
    ["Businesses waiting for review", o.organizations_pending],
    ["Campaigns in review", o.campaigns_in_review],
    ["Payments awaiting funding check", o.orders_awaiting_verification],
    ["Orders needing attention", o.orders_needing_attention],
    ["Submissions needing a person", o.submissions_in_review],
    ["Unmatched payment events", o.unmatched_payment_events],
  ];
  return (
    <div className="stack">
      <div className="grid three">
        {tiles.map(([label, value]) => <div key={label} className="stat"><span className="label">{label}</span><span className="value">{value}</span></div>)}
      </div>
      <div className="card stack">
        <h2>Launch switches</h2>
        <div className="row">
          {Object.entries(o.flags ?? {}).map(([k, v]) => <span key={k} className={`badge ${v ? "green" : ""}`}>{k.replace(/_/g, " ")}: {v ? "on" : "off"}</span>)}
          <span className="badge">environment: {o.environment}</span>
          <span className={`badge ${o.terms?.is_draft ? "gold" : "green"}`}>terms: {o.terms?.is_draft ? "draft" : "final"}</span>
        </div>
      </div>
      {report.data ? (
        <div className="card stack">
          <h2>Commercial report</h2>
          <p className="small muted" style={{ margin: 0 }}>{report.data.note}</p>
          {(["real", "sandbox"] as const).map((kind) => (
            <div key={kind} className="stack" style={{ gap: 8 }}>
              <h3>{kind === "real" ? "Real money" : "Sandbox (test money, never revenue)"}</h3>
              {report.data[kind].length === 0 ? <span className="muted small">Nothing recorded.</span> : (
                <div className="table-wrap">
                  <table>
                    <thead><tr><th>Currency</th><th className="num">Gross payments</th><th className="num">Verified</th><th className="num">Refunds</th><th className="num">Disputes lost</th><th className="num">Reward allocation</th><th className="num">Committed</th><th className="num">Service allocation</th><th className="num">Provider fees</th></tr></thead>
                    <tbody>
                      {report.data[kind].map((r: any) => (
                        <tr key={r.currency}>
                          <td>{r.currency}</td>
                          <td className="num">{formatMoney(r.gross_payments_minor, r.currency)}</td>
                          <td className="num">{formatMoney(r.verified_minor, r.currency)}</td>
                          <td className="num">{formatMoney(r.refunds_minor, r.currency)}</td>
                          <td className="num">{formatMoney(r.disputes_lost_minor, r.currency)}</td>
                          <td className="num">{formatMoney(r.reward_allocation_minor, r.currency)}</td>
                          <td className="num">{formatMoney(r.committed_rewards_minor, r.currency)}</td>
                          <td className="num">{formatMoney(r.service_allocation_minor, r.currency)}</td>
                          <td className="num">{formatMoney(r.provider_fees_minor, r.currency)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              )}
            </div>
          ))}
        </div>
      ) : null}
    </div>
  );
}

function Organizations() {
  const [filter, setFilter] = useState<string>("pending_review");
  const { data, error, reload } = useLoader(() => rpc<any[]>("admin_list_organizations", { p_status: null }));
  const { banner, run } = useAction(reload);
  const rows = (data ?? []).filter((o) => !filter || o.verification_status === filter);
  const decide = (id: string, decision: string) => {
    const note = ask(`Note for the business (${decision.replace(/_/g, " ")}):`);
    if (note === null) return;
    run(() => rpc("admin_review_organization", { p_org: id, p_decision: decision, p_note: note || null }), "Saved.");
  };
  return (
    <div className="stack">
      {banner}
      {error ? <Notice tone="red">{error}</Notice> : null}
      <div className="row">
        <select aria-label="Status filter" value={filter} onChange={(e) => setFilter(e.target.value)} style={{ maxWidth: 260 }}>
          <option value="">All</option>
          {["pending_review", "approved", "changes_requested", "rejected", "suspended"].map((s) => <option key={s} value={s}>{s.replace(/_/g, " ")}</option>)}
        </select>
        <button className="btn small" onClick={reload}><RefreshCw size={14} /> Refresh</button>
      </div>
      {!data ? <Loading /> : rows.length === 0 ? <p className="muted">Nothing here.</p> : rows.map((o) => (
        <div key={o.organization_id} className="card stack" style={{ gap: 8 }}>
          <div className="spread">
            <div className="row"><h3>{o.organization_name}</h3><StatusBadge status={o.verification_status} />{o.is_sandbox ? <SandboxBadge /> : null}</div>
            <span className="small muted">{formatDate(o.created_at)}</span>
          </div>
          <span className="small muted">{ORG_TYPES[o.organization_type]} · {o.country_code} · {o.member_count} members {o.website ? <>· <a href={o.website} target="_blank" rel="noreferrer noopener">{o.website}</a></> : null}</span>
          {o.description ? <span className="small">{o.description}</span> : null}
          <div className="row">
            {["pending_review", "changes_requested"].includes(o.verification_status) ? (
              <>
                <button className="btn small primary" onClick={() => decide(o.organization_id, "approve")}>Approve</button>
                <button className="btn small" onClick={() => decide(o.organization_id, "request_changes")}>Request changes</button>
                <button className="btn small danger" onClick={() => decide(o.organization_id, "reject")}>Reject</button>
              </>
            ) : null}
            {o.verification_status === "approved" ? <button className="btn small danger" onClick={() => decide(o.organization_id, "suspend")}>Suspend</button> : null}
            {o.verification_status === "suspended" ? <button className="btn small" onClick={() => decide(o.organization_id, "reinstate")}>Reinstate</button> : null}
          </div>
        </div>
      ))}
    </div>
  );
}

function Campaigns() {
  const [filter, setFilter] = useState<string>("submitted_for_review");
  const { data, error, reload } = useLoader(() => rpc<any[]>("admin_list_campaigns", { p_status: null }));
  const { banner, run } = useAction(reload);
  const [open, setOpen] = useState<any | null>(null);
  const rows = (data ?? []).filter((c) => !filter || c.campaign_status === filter);
  const view = async (id: string) => {
    const { supabase } = await import("@/lib/supabase");
    const { data: c } = await supabase().from("commercial_campaigns").select("*").eq("campaign_id", id).maybeSingle();
    setOpen(c);
  };
  return (
    <div className="stack">
      {banner}
      {error ? <Notice tone="red">{error}</Notice> : null}
      <div className="row">
        <select aria-label="Status filter" value={filter} onChange={(e) => setFilter(e.target.value)} style={{ maxWidth: 260 }}>
          <option value="">All</option>
          {["submitted_for_review", "approved", "awaiting_funding", "funding_received", "active", "paused", "completed", "cancelled"].map((s) => <option key={s} value={s}>{s.replace(/_/g, " ")}</option>)}
        </select>
        <button className="btn small" onClick={reload}><RefreshCw size={14} /> Refresh</button>
      </div>
      {!data ? <Loading /> : rows.length === 0 ? <p className="muted">Nothing here.</p> : rows.map((c) => (
        <div key={c.campaign_id} className="card stack" style={{ gap: 8 }}>
          <div className="spread">
            <div className="row"><h3>{c.campaign_name}</h3><StatusBadge status={c.campaign_status} />{c.is_sandbox ? <SandboxBadge /> : null}</div>
            <strong>{formatMoney(c.total_price_minor, c.currency)}</strong>
          </div>
          <span className="small muted">{c.organization_name} ({c.organization_status.replace(/_/g, " ")}) · {c.campaign_type.replace(/_/g, " ")} · {formatMoney(c.reward_per_completion_minor, c.currency)} × {c.maximum_participants}</span>
          <div className="row">
            <button className="btn small" onClick={() => view(c.campaign_id)}>Details</button>
            {c.campaign_status === "submitted_for_review" ? (
              <>
                <button className="btn small primary" onClick={() => run(() => rpc("admin_review_campaign", { p_campaign: c.campaign_id, p_decision: "approve", p_note: ask("Approval note (optional):") || null }), "Approved.")}>Approve</button>
                <button className="btn small" onClick={() => { const n = ask("What should they change?"); if (n) run(() => rpc("admin_review_campaign", { p_campaign: c.campaign_id, p_decision: "request_changes", p_note: n }), "Sent back with your note."); }}>Request changes</button>
                <button className="btn small danger" onClick={() => { const n = ask("Reason for rejecting:"); if (n) run(() => rpc("admin_review_campaign", { p_campaign: c.campaign_id, p_decision: "reject", p_note: n }), "Rejected."); }}>Reject</button>
              </>
            ) : null}
            {["active", "scheduled"].includes(c.campaign_status) ? <button className="btn small" onClick={() => { const n = ask("Reason for pausing:"); if (n) run(() => rpc("admin_set_campaign_status", { p_campaign: c.campaign_id, p_action: "pause", p_note: n }), "Paused."); }}>Pause</button> : null}
            {c.campaign_status === "paused" ? <button className="btn small" onClick={() => { const n = ask("Reason for resuming:"); if (n) run(() => rpc("admin_set_campaign_status", { p_campaign: c.campaign_id, p_action: "resume", p_note: n }), "Resumed."); }}>Resume</button> : null}
            {!["completed", "expired", "cancelled", "archived", "draft", "submitted_for_review"].includes(c.campaign_status) ? <button className="btn small danger" onClick={() => { const n = ask("Reason for cancelling:"); if (n) run(() => rpc("admin_set_campaign_status", { p_campaign: c.campaign_id, p_action: "cancel", p_note: n }), "Cancelled."); }}>Cancel</button> : null}
          </div>
          {open?.campaign_id === c.campaign_id ? (
            <div className="card flat stack small" style={{ gap: 6 }}>
              <span><strong>Description:</strong> {open.campaign_description}</span>
              <span><strong>Objective:</strong> {open.commercial_objective ?? "—"}</span>
              <span><strong>Countries:</strong> {open.available_countries.join(", ")} · <strong>Age:</strong> {open.minimum_age}+ · <strong>Window:</strong> {formatDate(open.starts_at)} – {formatDate(open.ends_at)}</span>
              <span><strong>Listening:</strong> {open.requires_listening ? `${open.min_listen_seconds}s, ${open.required_completion_pct}%, ${open.speed_min}–${open.speed_max}×, ${open.replay_policy.replace(/_/g, " ")}` : "none"}</span>
              {open.track ? <span><strong>Track:</strong> {open.track.title} by {open.track.artist} · rights: {open.track.rights_basis.replace(/_/g, " ")} ({open.track.rights_holder}) {open.track.rights_reference ? `· ref ${open.track.rights_reference}` : ""} · confirmed: {String(open.track.rights_confirmed)} · audio: {open.audio_asset_finalized_at ? "uploaded" : "missing"}</span> : null}
              <span><strong>Questions:</strong> {open.feedback_questions.map((q: any) => q.prompt).join(" · ") || "none"}</span>
              <span><strong>Consent purpose:</strong> {open.consent?.purpose} · kept {open.consent?.retention_days} days</span>
            </div>
          ) : null}
        </div>
      ))}
    </div>
  );
}

function Funding() {
  const { data, error, reload } = useLoader(() => rpc<any[]>("admin_reconciliation", {}));
  const events = useLoader(() => rpc<any[]>("admin_payment_events", { p_status: null, p_limit: 50 }));
  const { banner, run } = useAction(() => { reload(); events.reload(); });
  return (
    <div className="stack">
      {banner}
      {error ? <Notice tone="red">{error}</Notice> : null}
      <Notice>Funding becomes a campaign&apos;s reward pool only after you confirm the payment has settled. Refunds count once the payment provider confirms them.</Notice>
      {!data ? <Loading /> : (
        <div className="card">
          <h2>Orders</h2>
          <div className="table-wrap">
            <table>
              <thead><tr><th>Campaign</th><th>Status</th><th className="num">Paid</th><th className="num">Refunded</th><th>Settles</th><th>Records match</th><th></th></tr></thead>
              <tbody>
                {data.map((o) => (
                  <tr key={o.order_id}>
                    <td>{o.campaign_name}<br /><span className="small muted">{o.organization_name} · {o.provider}{o.is_sandbox ? " (sandbox)" : ""}</span></td>
                    <td><StatusBadge status={o.payment_status} />{o.needs_attention ? <div className="badge red" style={{ marginTop: 4 }}>{o.needs_attention.replace(/_/g, " ")}</div> : null}</td>
                    <td className="num">{formatMoney(o.amount_paid_minor, o.currency)}</td>
                    <td className="num">{formatMoney(o.amount_refunded_minor, o.currency)}</td>
                    <td>{formatDate(o.settlement_available_on)}</td>
                    <td>{o.matches ? <span className="badge green">yes</span> : <span className="badge red">check</span>}</td>
                    <td className="row">
                      {!o.is_sandbox && o.amount_paid_minor > 0 && !o.funding_verified_at && !o.needs_attention ? (
                        <button className="btn small primary" onClick={() => {
                          const settled = o.settlement_available_on && new Date(o.settlement_available_on) <= new Date();
                          const note = settled ? "" : ask("The provider hasn't reported settlement. Confirm you checked the balance in the provider dashboard (note):");
                          if (!settled && !note) return;
                          run(() => rpc("admin_verify_funding", { p_order: o.order_id, p_settlement_confirmed: !settled, p_note: note || null }), "Funding verified.");
                        }}>Verify funding</button>
                      ) : o.funding_verified_at ? <span className="small muted">verified {formatDate(o.funding_verified_at)}</span> : null}
                      {o.amount_paid_minor > o.amount_refunded_minor ? (
                        <button className="btn small" onClick={() => {
                          const amount = ask(`Refund amount in cents (up to ${o.amount_paid_minor - o.amount_refunded_minor}):`);
                          const reason = amount ? ask("Reason for the refund:") : null;
                          if (!amount || !reason) return;
                          run(() => invoke("finance-refund", { order_id: o.order_id, amount_minor: Number(amount), reason }), "Refund requested. It counts once the provider confirms it.");
                        }}>Refund</button>
                      ) : null}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}
      <div className="card">
        <h2>Payment provider events</h2>
        <div className="table-wrap">
          <table>
            <thead><tr><th>Received</th><th>Event</th><th>Result</th><th>Confirmed with API</th></tr></thead>
            <tbody>
              {(events.data ?? []).map((e) => (
                <tr key={e.payment_event_id}>
                  <td>{formatDate(e.received_at, true)}</td>
                  <td>{e.event_type}<br /><span className="small muted">{e.provider} · {e.external_event_id}</span></td>
                  <td><span className={`badge ${e.processing_status === "processed" ? "green" : e.processing_status === "ignored" ? "" : "red"}`}>{e.processing_status}</span> {e.processing_note ? <span className="small muted">{e.processing_note}</span> : null}</td>
                  <td>{e.confirmed_by_api ? "yes" : "—"}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
}

function Participation() {
  const campaigns = useLoader(() => rpc<any[]>("admin_list_campaigns", { p_status: null }));
  const [campaign, setCampaign] = useState<string>("");
  const [rows, setRows] = useState<any[] | null>(null);
  const load = useCallback(() => {
    if (!campaign) return;
    rpc<any[]>("admin_list_participations", { p_campaign: campaign, p_status: null }).then(setRows).catch(() => setRows([]));
  }, [campaign]);
  useEffect(() => {
    load();
  }, [load]);
  const { banner, run } = useAction(load);
  return (
    <div className="stack">
      {banner}
      <Field label="Campaign" htmlFor="pr-campaign">
        <select id="pr-campaign" value={campaign} onChange={(e) => setCampaign(e.target.value)} style={{ maxWidth: 420 }}>
          <option value="">Choose a campaign</option>
          {(campaigns.data ?? []).filter((c) => !["draft", "submitted_for_review"].includes(c.campaign_status)).map((c) => <option key={c.campaign_id} value={c.campaign_id}>{c.campaign_name} ({c.organization_name})</option>)}
        </select>
      </Field>
      <Notice>Participants appear only as pseudonymous tags. Passing the checks shows the activity met the campaign&apos;s requirements; it can&apos;t prove a person was paying attention.</Notice>
      {rows ? (
        <div className="card">
          <div className="table-wrap">
            <table>
              <thead><tr><th>Participant</th><th>Status</th><th>Listening</th><th>Reasons</th><th>Answers</th><th></th></tr></thead>
              <tbody>
                {rows.map((r) => (
                  <tr key={r.participation_id}>
                    <td className="code">{r.participant_tag}</td>
                    <td><StatusBadge status={r.participation_status} />{r.assessment_status ? <div className="small muted">last: {r.assessment_status}</div> : null}</td>
                    <td className="small">{r.completion_percentage !== null ? `${r.completion_percentage}% · ${Math.round(r.unique_content_played_ms / 1000)}s · ${r.speed_min ?? 1}–${r.speed_max ?? 1}×` : "—"}</td>
                    <td className="small">{(r.reason_codes ?? []).join(", ").replace(/_/g, " ") || "—"}</td>
                    <td className="small">{r.feedback ? Object.entries(r.feedback).map(([k, v]) => `${k}: ${String(v)}`).join(" · ") : "—"}</td>
                    <td className="row">
                      {r.assessment_status === "needs_review" ? (
                        <>
                          <button className="btn small primary" onClick={() => run(() => rpc("admin_review_submission", { p_submission: r.submission_id, p_decision: "accept", p_note: ask("Note (optional):") || null }), "Accepted.")}>Accept</button>
                          <button className="btn small danger" onClick={() => { const n = ask("Reason:"); if (n) run(() => rpc("admin_review_submission", { p_submission: r.submission_id, p_decision: "reject", p_note: n }), "Rejected."); }}>Reject</button>
                        </>
                      ) : null}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      ) : null}
    </div>
  );
}

function PricingPolicies() {
  const { data, error, reload } = useLoader(() => rpc<any[]>("admin_list_pricing_policies"));
  const { banner, run } = useAction(reload);
  const [bps, setBps] = useState("5000");
  const [disclosure, setDisclosure] = useState("");
  const active = (data ?? []).find((p) => p.is_active);
  return (
    <div className="stack">
      {banner}
      {error ? <Notice tone="red">{error}</Notice> : null}
      <div className="card">
        <h2>Versions</h2>
        <div className="table-wrap">
          <table>
            <thead><tr><th>Version</th><th>Listener share</th><th>Rewards</th><th>Participants</th><th>Fees</th><th>Published</th></tr></thead>
            <tbody>
              {(data ?? []).map((p) => (
                <tr key={p.version}>
                  <td>v{p.version} {p.is_active ? <span className="badge green">active</span> : null}</td>
                  <td>{formatPercent(p.listener_allocation_bps)}</td>
                  <td>{formatMoney(p.min_reward_minor)}–{formatMoney(p.max_reward_minor)}</td>
                  <td>{p.min_participants}–{p.max_participants}</td>
                  <td>{p.processing_fee_bps ? `${formatPercent(p.processing_fee_bps)} + ${formatMoney(p.processing_fee_fixed_minor)}` : "absorbed"}</td>
                  <td>{formatDate(p.created_at)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
      {active ? (
        <div className="card stack">
          <h2>Publish a new version</h2>
          <p className="small muted" style={{ margin: 0 }}>Starts from the active version. Existing campaigns keep the version they were priced under.</p>
          <div className="grid two">
            <Field label="Listener share (basis points, 5000 = 50%)" htmlFor="pp-bps"><input id="pp-bps" value={bps} onChange={(e) => setBps(e.target.value)} /></Field>
            <Field label="Disclosure shown with prices" htmlFor="pp-disc"><input id="pp-disc" value={disclosure} onChange={(e) => setDisclosure(e.target.value)} placeholder={active.disclosure} /></Field>
          </div>
          <button className="btn primary" onClick={() => run(() => rpc("admin_create_pricing_policy", { p_policy: {
            ...active,
            listener_allocation_bps: Number(bps),
            disclosure: disclosure || active.disclosure,
            note: `Published from the admin console (from v${active.version}).`,
          } }), "Published.")}>Publish version</button>
        </div>
      ) : null}
    </div>
  );
}

function Partners() {
  const { data, error, reload } = useLoader(() => rpc<any[]>("admin_partner_overview"));
  const { banner, run } = useAction(reload);
  return (
    <div className="stack">
      {banner}
      {error ? <Notice tone="red">{error}</Notice> : null}
      <Notice tone="gold">Partner activities are optional and create no listener rewards in this phase. Rewarded advertising is never cash-convertible.</Notice>
      {(data ?? []).map((p) => (
        <div key={p.provider} className="card stack">
          <div className="spread"><h2>{p.provider}</h2><span className={`badge ${p.active ? "green" : ""}`}>{p.active ? "active" : p.partner_status}</span></div>
          <span className="small muted">{p.terms_note}</span>
          <span className="small">Switch: {p.flag_enabled ? "on" : "off"} · sandbox: {String(p.sandbox)} · terms verified: {p.terms_verified_at ? formatDate(p.terms_verified_at) : "no"}</span>
          <span className="small">Conversions: {Object.entries(p.conversions ?? {}).map(([k, v]: [string, any]) => `${k} ${v.count} (${formatMoney(v.revenue_minor)})`).join(" · ") || "none"}</span>
          <div className="row">
            <button className="btn small" onClick={() => { const n = ask("Note (what was verified):"); if (n) run(() => rpc("admin_update_partner_config", { p_provider: p.provider, p_status: p.partner_status === "enabled" ? "disabled" : "enabled", p_sandbox: p.sandbox, p_terms_note: n }), "Saved."); }}>
              {p.partner_status === "enabled" ? "Disable" : "Mark terms verified and enable"}
            </button>
            <button className="btn small" onClick={() => {
              const amount = ask("Settlement amount in cents:");
              const ref = amount ? ask("Provider reference:") : null;
              if (!amount || !ref) return;
              const today = new Date().toISOString().slice(0, 10);
              const start = new Date(Date.now() - 30 * 86400_000).toISOString().slice(0, 10);
              run(() => rpc("admin_record_partner_settlement", { p_provider: p.provider, p_period_start: start, p_period_end: today, p_amount_minor: Number(amount), p_currency: "USD", p_reference: ref, p_note: null }), "Settlement recorded.");
            }}>Record settlement</button>
          </div>
        </div>
      ))}
    </div>
  );
}

function Flags() {
  const { data, error, reload } = useLoader(() => rpc<any[]>("admin_list_flags"));
  const { banner, run } = useAction(reload);
  return (
    <div className="stack">
      {banner}
      {error ? <Notice tone="red">{error}</Notice> : null}
      <Notice tone="gold">Real-money campaigns and live payments can only be switched on in production, with final terms, after the launch checklist in docs/COMMERCIAL.md is complete.</Notice>
      <div className="card">
        <div className="table-wrap">
          <table>
            <thead><tr><th>Switch</th><th>State</th><th>Note</th><th></th></tr></thead>
            <tbody>
              {(data ?? []).map((f) => (
                <tr key={f.flag}>
                  <td>{f.flag.replace(/_/g, " ")}</td>
                  <td><span className={`badge ${f.enabled ? "green" : ""}`}>{f.enabled ? "on" : "off"}</span></td>
                  <td className="small muted">{f.note}<br />{formatDate(f.updated_at, true)}</td>
                  <td><button className="btn small" onClick={() => { const n = ask(`Why are you turning this ${f.enabled ? "off" : "on"}? (10+ characters)`); if (n) run(() => rpc("admin_set_flag", { p_flag: f.flag, p_enabled: !f.enabled, p_note: n }), "Saved."); }}>Turn {f.enabled ? "off" : "on"}</button></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
}

function Audit() {
  const { data, error, reload } = useLoader(() => rpc<any[]>("admin_audit_log", { p_org: null, p_resource_type: null, p_limit: 200 }));
  return (
    <div className="stack">
      {error ? <Notice tone="red">{error}</Notice> : null}
      <button className="btn small" onClick={reload} style={{ alignSelf: "flex-start" }}><RefreshCw size={14} /> Refresh</button>
      <div className="card">
        <div className="table-wrap">
          <table>
            <thead><tr><th>When</th><th>Who</th><th>Action</th><th>Resource</th><th>Details</th></tr></thead>
            <tbody>
              {(data ?? []).map((e) => (
                <tr key={e.event_id}>
                  <td className="small">{formatDate(e.created_at, true)}</td>
                  <td className="small">{e.actor_email ?? e.actor_role}<br /><span className="muted">{e.actor_role.replace(/_/g, " ")}</span></td>
                  <td>{e.action_type.replace(/_/g, " ")}</td>
                  <td className="small">{e.resource_type}<br /><span className="muted">{e.resource_id?.slice(0, 18)}</span></td>
                  <td className="small muted">{JSON.stringify(e.details)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
}

function Staff() {
  const { data, error, reload } = useLoader(() => rpc<any[]>("admin_list_platform_roles"));
  const { banner, run } = useAction(reload);
  const [email, setEmail] = useState("");
  const [role, setRole] = useState("campaign_reviewer");
  return (
    <div className="stack">
      {banner}
      {error ? <Notice tone="red">{error}</Notice> : null}
      <div className="card">
        <div className="table-wrap">
          <table>
            <thead><tr><th>Email</th><th>Role</th><th>Since</th><th></th></tr></thead>
            <tbody>
              {(data ?? []).map((r) => (
                <tr key={`${r.user_id}-${r.role}`}>
                  <td>{r.email}</td>
                  <td>{r.role.replace(/_/g, " ")}</td>
                  <td>{formatDate(r.granted_at)}</td>
                  <td><button className="btn small danger" onClick={() => window.confirm(`Remove ${r.role} from ${r.email}?`) && run(() => rpc("admin_revoke_platform_role", { p_user: r.user_id, p_role: r.role }), "Removed.")}>Remove</button></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
      <div className="card stack">
        <h2>Grant a role</h2>
        <div className="grid two">
          <Field label="Email (confirmed account)" htmlFor="st-email"><input id="st-email" value={email} onChange={(e) => setEmail(e.target.value)} /></Field>
          <Field label="Role" htmlFor="st-role">
            <select id="st-role" value={role} onChange={(e) => setRole(e.target.value)}>
              <option value="campaign_reviewer">Campaign reviewer</option>
              <option value="finance_admin">Finance administrator</option>
              <option value="moneybeats_admin">MoneyBeats administrator</option>
            </select>
          </Field>
        </div>
        <button className="btn primary" onClick={() => run(() => rpc("admin_grant_platform_role", { p_email: email, p_role: role }), "Granted.")}>Grant</button>
      </div>
    </div>
  );
}
