"use client";

import { Archive, Ban, CreditCard, Eye, FlaskConical, Pause, Play, Send, Undo2, Upload } from "lucide-react";
import { useParams, useSearchParams } from "next/navigation";
import { Suspense, useCallback, useEffect, useState } from "react";
import { CampaignForm } from "@/components/campaign-form";
import { Empty, Loading, Notice, Progress, SandboxBadge, StatusBadge } from "@/components/ui";
import { fromCampaign } from "@/lib/campaign";
import { blockerText, friendlyError } from "@/lib/errors";
import { CAMPAIGN_TYPES, formatDate, formatMoney } from "@/lib/format";
import { canManage, useSession } from "@/lib/session";
import { invoke, rpc, supabase } from "@/lib/supabase";

/* eslint-disable @typescript-eslint/no-explicit-any */
type Campaign = any;

interface Budget {
  confirmed_payments_minor: number;
  unsettled_payments_minor: number;
  verified_funding_minor: number;
  refunded_minor: number;
  disputed_minor: number;
  reward_pool_minor: number;
  held_minor: number;
  service_fee_minor: number;
  reserved_minor: number;
  committed_minor: number;
  reserved_slots: number;
  committed_slots: number;
}

interface Order {
  order_id: string;
  provider: string;
  payment_status: string;
  gross_amount_minor: number;
  currency: string;
  checkout_url: string | null;
  checkout_expires_at: string | null;
  funding_verified_at: string | null;
  created_at: string;
}

interface FeedbackSummary {
  questions: { id: string; prompt: string; kind: string; responses: number; choices?: Record<string, number>; average?: number; texts?: string[]; texts_hidden_until?: number }[];
}

function Detail() {
  const { id } = useParams<{ id: string }>();
  const params = useSearchParams();
  const { org } = useSession();
  const [c, setC] = useState<Campaign | null>(null);
  const [budget, setBudget] = useState<Budget | null>(null);
  const [orders, setOrders] = useState<Order[]>([]);
  const [history, setHistory] = useState<{ history_id: number; from_status: string | null; to_status: string; reason: string | null; created_at: string }[]>([]);
  const [feedback, setFeedback] = useState<FeedbackSummary | null>(null);
  const [editing, setEditing] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<{ tone: "blue" | "red" | "green"; text: string } | null>(null);
  const [version, setVersion] = useState(0);
  const manage = canManage(org);
  const load = useCallback(async () => setVersion((v) => v + 1), []);
  const checkout = params.get("checkout");

  useEffect(() => {
    let alive = true;
    (async () => {
      const db = supabase();
      const [{ data: campaign }, { data: b }, { data: o }, { data: h }] = await Promise.all([
      db.from("commercial_campaigns").select("*").eq("campaign_id", id).maybeSingle(),
      db.from("campaign_budgets").select("*").eq("campaign_id", id).maybeSingle(),
      db.from("campaign_orders").select("order_id, provider, payment_status, gross_amount_minor, currency, checkout_url, checkout_expires_at, funding_verified_at, created_at").eq("campaign_id", id).order("created_at", { ascending: false }),
      db.from("campaign_state_history").select("history_id, from_status, to_status, reason, created_at").eq("campaign_id", id).order("history_id", { ascending: false }),
    ]);
      if (!alive) return;
      setC(campaign ?? false);
      setBudget((b as Budget) ?? null);
      setOrders((o as Order[]) ?? []);
      setHistory(h ?? []);
      if (campaign && campaign.feedback_questions?.length) {
        rpc<FeedbackSummary>("business_feedback_summary", { p_campaign: id }).then(setFeedback).catch(() => setFeedback(null));
      }
    })();
    return () => {
      alive = false;
    };
  }, [id, version]);

  async function act(label: string, fn: () => Promise<unknown>, success: string) {
    setBusy(true);
    setMessage(null);
    try {
      await fn();
      setMessage({ tone: "green", text: success });
      await load();
    } catch (err) {
      const e = friendlyError(err);
      setMessage({ tone: "red", text: `${label}: ${e.message}` });
    } finally {
      setBusy(false);
    }
  }

  async function upload(file: File) {
    if (!c) return;
    if (file.size > 30 * 1024 * 1024) {
      setMessage({ tone: "red", text: "That file is too large (30 MB maximum)." });
      return;
    }
    await act("Upload", async () => {
      const path = `${c.organization_id}/${c.campaign_id}/track.mp3`;
      const { error } = await supabase().storage.from("campaign-audio").upload(path, file, { upsert: true, contentType: "audio/mpeg" });
      if (error) throw { message: "invalid_state" };
      await invoke("campaign-asset", { action: "finalize", campaign_id: c.campaign_id });
    }, "Track uploaded and fingerprinted.");
  }

  if (c === null) return <Loading />;
  if (c === false) return <Empty title="Campaign not found">It may belong to another organisation.</Empty>;

  const status: string = c.campaign_status;
  const pct = c.maximum_participants ? (100 * (budget?.committed_slots ?? 0)) / c.maximum_participants : 0;
  const openOrder = orders.find((o) => ["created", "checkout_open", "processing"].includes(o.payment_status));
  const available = budget ? budget.reward_pool_minor - budget.held_minor - budget.reserved_minor - budget.committed_minor : 0;

  if (editing) {
    return (
      <div className="stack">
        <div className="page-head">
          <h1>Edit draft</h1>
          <button className="btn" onClick={() => setEditing(false)}>Back</button>
        </div>
        {message?.tone === "red" ? <Notice tone="red">{message.text}</Notice> : null}
        <CampaignForm
          initial={fromCampaign(c)}
          saving={busy}
          onSave={async (input) => {
            setBusy(true);
            try {
              await rpc("business_save_campaign", { p_org: c.organization_id, p_campaign: c.campaign_id, p_input: input });
              setEditing(false);
              setMessage({ tone: "green", text: "Draft saved." });
              await load();
            } catch (err) {
              setMessage({ tone: "red", text: friendlyError(err).message });
            } finally {
              setBusy(false);
            }
          }}
        />
      </div>
    );
  }

  return (
    <div className="stack" style={{ gap: 20 }}>
      <div className="page-head">
        <div>
          <div className="row"><h1>{c.campaign_name}</h1><StatusBadge status={status} />{c.is_sandbox ? <SandboxBadge /> : null}</div>
          <p>{CAMPAIGN_TYPES[c.campaign_type]?.label} · {formatDate(c.starts_at, true)} – {formatDate(c.ends_at, true)}</p>
        </div>
      </div>

      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}
      {!message && checkout === "success" ? <Notice>Thanks! Stripe received your payment. It appears here once Stripe confirms it to MoneyBeats, usually within a minute.</Notice> : null}
      {!message && checkout === "cancelled" ? <Notice>Checkout was cancelled. Nothing was charged.</Notice> : null}
      {c.review_note && ["draft", "cancelled", "approved"].includes(status) ? <Notice tone="gold">MoneyBeats review note: {c.review_note}</Notice> : null}
      {c.status_reason === "funding_shortfall" ? <Notice tone="red">Paused because a refund or dispute left less funding than this campaign has committed. MoneyBeats finance will be in touch.</Notice> : null}

      {manage ? (
        <div className="card">
          <h2>Next steps</h2>
          <div className="row" style={{ marginTop: 12 }}>
            {status === "draft" ? (
              <>
                <button className="btn" onClick={() => setEditing(true)}>Edit draft</button>
                {c.campaign_type === "artist_discovery" ? (
                  <label className="btn">
                    <Upload size={16} /> {c.audio_asset_finalized_at ? "Replace track" : "Upload track (MP3)"}
                    <input className="sr-only" type="file" accept="audio/mpeg,.mp3" onChange={(e) => e.target.files?.[0] && upload(e.target.files[0])} />
                  </label>
                ) : null}
                <button className="btn primary" disabled={busy} onClick={() => act("Submit", () => rpc("business_submit_campaign", { p_campaign: c.campaign_id }), "Submitted for MoneyBeats review.")}>
                  <Send size={16} /> Submit for review
                </button>
              </>
            ) : null}
            {status === "submitted_for_review" ? (
              <button className="btn" disabled={busy} onClick={() => act("Withdraw", () => rpc("business_withdraw_campaign", { p_campaign: c.campaign_id }), "Back to draft.")}>
                <Undo2 size={16} /> Withdraw to edit
              </button>
            ) : null}
            {["approved", "awaiting_funding"].includes(status) ? (
              c.is_sandbox ? (
                <button className="btn primary" disabled={busy} onClick={() => act("Sandbox funding", () => rpc("business_sandbox_pay", { p_campaign: c.campaign_id }), "Funded with sandbox test money.")}>
                  <FlaskConical size={16} /> Fund with sandbox test money ({formatMoney(c.total_price_minor, c.currency)})
                </button>
              ) : (
                <button className="btn primary" disabled={busy} onClick={() => act("Checkout", async () => {
                  const res = await invoke<{ checkout_url: string }>("business-checkout", { campaign_id: c.campaign_id });
                  window.location.assign(res.checkout_url);
                }, "Opening secure checkout…")}>
                  <CreditCard size={16} /> {openOrder ? "Continue checkout" : `Pay ${formatMoney(c.total_price_minor, c.currency)} securely`}
                </button>
              )
            ) : null}
            {["funding_received", "paused"].includes(status) ? (
              <button className="btn primary" disabled={busy} onClick={() => act("Go live", () => rpc("business_activate_campaign", { p_campaign: c.campaign_id }), status === "paused" ? "Resumed." : "Your campaign is live for listeners.")}>
                <Play size={16} /> {status === "paused" ? "Resume" : "Go live"}
              </button>
            ) : null}
            {["active", "scheduled"].includes(status) ? (
              <button className="btn" disabled={busy} onClick={() => act("Pause", () => rpc("business_pause_campaign", { p_campaign: c.campaign_id }), "Paused. Listeners can't join until you resume.")}>
                <Pause size={16} /> Pause
              </button>
            ) : null}
            {["completed", "expired", "cancelled"].includes(status) ? (
              <button className="btn" disabled={busy} onClick={() => act("Archive", () => rpc("business_archive_campaign", { p_campaign: c.campaign_id }), "Archived.")}>
                <Archive size={16} /> Archive
              </button>
            ) : null}
            {!["completed", "expired", "cancelled", "archived"].includes(status) ? (
              <button className="btn danger" disabled={busy} onClick={() => {
                if (window.confirm("Cancel this campaign? Listeners won't be able to join, and open reservations are released.")) {
                  act("Cancel", () => rpc("business_cancel_campaign", { p_campaign: c.campaign_id, p_reason: null }), "Cancelled. Accepted completions stay committed; unused budget can be refunded by MoneyBeats finance.");
                }
              }}>
                <Ban size={16} /> Cancel campaign
              </button>
            ) : null}
          </div>
          {status === "funding_received" ? (
            <p className="small muted" style={{ marginBottom: 0 }}>Going live needs an approved organisation, accepted terms and, for real-money campaigns, MoneyBeats&apos; launch approvals. {c.is_sandbox ? "Sandbox campaigns can go live now." : blockerText("production_campaigns_disabled")}</p>
          ) : null}
          {c.campaign_type === "artist_discovery" ? (
            <p className="small muted" style={{ marginBottom: 0 }}>
              Track: {c.audio_asset_finalized_at ? `uploaded (${Math.round(c.audio_asset_bytes / 1024)} KB, fingerprint ${String(c.audio_asset_sha256).slice(0, 12)}…)` : "not uploaded yet"}
            </p>
          ) : null}
        </div>
      ) : null}

      <div className="grid two">
        <div className="card stack">
          <h2>Funding</h2>
          <div className="table-wrap">
            <table>
              <tbody>
                <tr><td>Reward per completion</td><td className="num">{formatMoney(c.reward_per_completion_minor, c.currency)}</td></tr>
                <tr><td>Listener reward budget</td><td className="num">{formatMoney(c.listener_budget_minor, c.currency)}</td></tr>
                <tr><td>MoneyBeats service fee</td><td className="num">{formatMoney(c.service_fee_minor, c.currency)}</td></tr>
                <tr><td><strong>Campaign price</strong></td><td className="num"><strong>{formatMoney(c.total_price_minor, c.currency)}</strong></td></tr>
                <tr><td>Paid, not yet settled</td><td className="num">{formatMoney(budget?.unsettled_payments_minor ?? 0, c.currency)}</td></tr>
                <tr><td>Verified funding</td><td className="num">{formatMoney(budget?.verified_funding_minor ?? 0, c.currency)}</td></tr>
                <tr><td>Reward pool</td><td className="num">{formatMoney(budget?.reward_pool_minor ?? 0, c.currency)}</td></tr>
                <tr><td>Reserved for people taking part</td><td className="num">{formatMoney(budget?.reserved_minor ?? 0, c.currency)}</td></tr>
                <tr><td>Committed to accepted completions</td><td className="num">{formatMoney(budget?.committed_minor ?? 0, c.currency)}</td></tr>
                <tr><td>Available</td><td className="num">{formatMoney(Math.max(available, 0), c.currency)}</td></tr>
                {budget?.refunded_minor ? <tr><td>Refunded</td><td className="num">{formatMoney(budget.refunded_minor, c.currency)}</td></tr> : null}
                {budget?.disputed_minor ? <tr><td>Under dispute</td><td className="num">{formatMoney(budget.disputed_minor, c.currency)}</td></tr> : null}
              </tbody>
            </table>
          </div>
          <p className="small muted" style={{ margin: 0 }}>Pricing policy v{c.pricing_policy_version}. Card payments count once the payment provider confirms them and the funds settle.</p>
        </div>

        <div className="card stack">
          <h2>Progress</h2>
          <div className="spread"><span className="muted">{budget?.committed_slots ?? 0} of {c.maximum_participants} completed</span><strong style={{ color: "var(--ice)" }}>{Math.round(pct)}%</strong></div>
          <Progress value={pct} />
          <p className="small muted" style={{ margin: 0 }}>{budget?.reserved_slots ?? 0} people are taking part right now.</p>
          <h3 style={{ marginTop: 10 }}><Eye size={16} style={{ verticalAlign: "-3px" }} /> What listeners see</h3>
          <div className="card flat stack" style={{ gap: 8 }}>
            <div className="spread"><strong>{c.campaign_name}</strong><span className="badge green">{formatMoney(c.reward_per_completion_minor, c.currency)}</span></div>
            <span className="small muted">Sponsored by {org?.organization_name}</span>
            <span className="small">{c.campaign_description}</span>
            {c.requires_listening ? (
              <span className="small muted">Listen for at least {c.min_listen_seconds} seconds, {c.required_completion_pct}% of the song, at {c.speed_min}×–{c.speed_max}× speed · about {c.estimated_minutes} min</span>
            ) : <span className="small muted">Answer {c.feedback_questions.length} questions · about {c.estimated_minutes} min</span>}
            <span className="small muted">Collected: {(c.consent?.data_collected ?? []).map((x: string) => x.replace(/_/g, " ")).join(", ")} · kept {c.consent?.retention_days} days</span>
          </div>
        </div>
      </div>

      {orders.length > 0 ? (
        <div className="card">
          <h2>Payments</h2>
          <div className="table-wrap">
            <table>
              <thead><tr><th>Created</th><th>Provider</th><th>Status</th><th className="num">Amount</th><th>Funding</th></tr></thead>
              <tbody>
                {orders.map((o) => (
                  <tr key={o.order_id}>
                    <td>{formatDate(o.created_at, true)}</td>
                    <td>{o.provider === "sandbox" ? "Sandbox (test money)" : "Stripe (test mode)"}</td>
                    <td><StatusBadge status={o.payment_status} /></td>
                    <td className="num">{formatMoney(o.gross_amount_minor, o.currency)}</td>
                    <td>{o.funding_verified_at ? "Verified" : o.payment_status === "paid" ? "Awaiting settlement check" : "—"}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      ) : null}

      {feedback && feedback.questions.length > 0 ? (
        <div className="card stack">
          <h2>Feedback so far</h2>
          <p className="small muted" style={{ margin: 0 }}>Combined answers from accepted completions. No names or identities.</p>
          {feedback.questions.map((q) => (
            <div key={q.id} className="card flat stack" style={{ gap: 6 }}>
              <strong>{q.prompt}</strong>
              <span className="small muted">{q.responses} responses</span>
              {q.average !== undefined && q.average !== null ? <span>Average: {q.average}</span> : null}
              {q.choices ? Object.entries(q.choices).map(([k, v]) => <span key={k} className="small">{k}: {v}</span>) : null}
              {q.texts ? q.texts.map((t, i) => <span key={i} className="small">“{t}”</span>) : null}
              {q.texts_hidden_until ? <span className="small muted">Written answers appear once {q.texts_hidden_until} people have answered.</span> : null}
            </div>
          ))}
        </div>
      ) : null}

      <div className="card">
        <h2>History</h2>
        <div className="table-wrap">
          <table>
            <tbody>
              {history.map((h) => (
                <tr key={h.history_id}>
                  <td>{formatDate(h.created_at, true)}</td>
                  <td><StatusBadge status={h.to_status} /></td>
                  <td className="muted">{h.reason?.replace(/_/g, " ")}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
}

export default function Page() {
  return (
    <Suspense fallback={<Loading />}>
      <Detail />
    </Suspense>
  );
}
