"use client";

import { Plus } from "lucide-react";
import Link from "next/link";
import { useEffect, useState } from "react";
import { Empty, Loading, Notice, Progress, SandboxBadge, StatusBadge } from "@/components/ui";
import { friendlyError } from "@/lib/errors";
import { CAMPAIGN_TYPES, formatDate, formatMoney } from "@/lib/format";
import { canManage, useSession } from "@/lib/session";
import { supabase } from "@/lib/supabase";

interface Row {
  campaign_id: string;
  campaign_name: string;
  campaign_type: string;
  campaign_status: string;
  is_sandbox: boolean;
  reward_per_completion_minor: number;
  maximum_participants: number;
  total_price_minor: number;
  currency: string;
  starts_at: string;
  ends_at: string;
  campaign_budgets: { committed_slots: number; reserved_slots: number } | null;
}

const FILTERS = [
  ["all", "All"],
  ["draft", "Drafts"],
  ["submitted_for_review", "In review"],
  ["live", "Live"],
  ["ended", "Ended"],
] as const;

export default function CampaignsPage() {
  const { org } = useSession();
  const [rows, setRows] = useState<Row[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [filter, setFilter] = useState<(typeof FILTERS)[number][0]>("all");

  useEffect(() => {
    if (!org) return;
    supabase()
      .from("commercial_campaigns")
      .select("campaign_id, campaign_name, campaign_type, campaign_status, is_sandbox, reward_per_completion_minor, maximum_participants, total_price_minor, currency, starts_at, ends_at, campaign_budgets(committed_slots, reserved_slots)")
      .eq("organization_id", org.organization_id)
      .order("created_at", { ascending: false })
      .then(({ data, error: err }) => {
        if (err) setError(friendlyError(err).message);
        else setRows((data ?? []) as unknown as Row[]);
      });
  }, [org]);

  const visible = (rows ?? []).filter((r) => {
    if (filter === "all") return r.campaign_status !== "archived";
    if (filter === "live") return ["approved", "awaiting_funding", "funding_received", "scheduled", "active", "paused"].includes(r.campaign_status);
    if (filter === "ended") return ["completed", "expired", "cancelled", "archived"].includes(r.campaign_status);
    return r.campaign_status === filter;
  });

  return (
    <div className="stack">
      <div className="page-head">
        <div>
          <h1>Campaigns</h1>
          <p>Draft, review, fund and run campaigns. Prices are calculated by MoneyBeats from the published pricing policy.</p>
        </div>
        {canManage(org) ? <Link className="btn primary" href="/campaigns/new"><Plus size={16} /> Create campaign</Link> : null}
      </div>
      <div className="tabs" role="tablist">
        {FILTERS.map(([key, label]) => (
          <button key={key} role="tab" aria-selected={filter === key} className={filter === key ? "active" : ""} onClick={() => setFilter(key)}>{label}</button>
        ))}
      </div>
      {error ? <Notice tone="red">{error}</Notice> : null}
      {!rows ? <Loading /> : visible.length === 0 ? (
        <Empty title="Nothing here yet">{canManage(org) ? "Create your first campaign to get started." : "Your team hasn't created campaigns yet."}</Empty>
      ) : (
        visible.map((c) => {
          const committed = c.campaign_budgets?.committed_slots ?? 0;
          const pct = c.maximum_participants ? (100 * committed) / c.maximum_participants : 0;
          return (
            <Link key={c.campaign_id} href={`/campaigns/${c.campaign_id}`} className="campaign-row">
              <div className="spread">
                <div>
                  <div className="row"><h3>{c.campaign_name}</h3><StatusBadge status={c.campaign_status} />{c.is_sandbox ? <SandboxBadge /> : null}</div>
                  <div className="meta">
                    {CAMPAIGN_TYPES[c.campaign_type]?.label} · {formatMoney(c.reward_per_completion_minor, c.currency)} per completion ·{" "}
                    {c.maximum_participants} participants · {formatDate(c.starts_at)} – {formatDate(c.ends_at)}
                  </div>
                </div>
                <div style={{ textAlign: "right" }}>
                  <strong>{formatMoney(c.total_price_minor, c.currency)}</strong>
                  <div className="small muted">{committed} of {c.maximum_participants} completed</div>
                </div>
              </div>
              <div style={{ marginTop: 12 }}><Progress value={pct} /></div>
            </Link>
          );
        })
      )}
    </div>
  );
}
