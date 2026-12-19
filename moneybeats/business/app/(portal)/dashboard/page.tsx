"use client";

import { ChartColumn, Headphones, Megaphone, Plus, Wallet } from "lucide-react";
import Link from "next/link";
import { useEffect, useState } from "react";
import { AreaChart, Empty, Loading, Notice, Progress, SandboxBadge, Stat, StatusBadge } from "@/components/ui";
import { friendlyError } from "@/lib/errors";
import { formatMoney } from "@/lib/format";
import { canManage, useSession } from "@/lib/session";
import { rpc } from "@/lib/supabase";

interface Money {
  currency: string;
  campaign_purchases: number;
  total_paid_minor: number;
  refunds_minor: number;
  disputed_minor: number;
  unsettled_minor: number;
  verified_funding_minor: number;
  allocated_reward_funding_minor: number;
  available_funding_minor: number;
  reserved_rewards_minor: number;
  committed_rewards_minor: number;
  service_allocation_minor: number;
}

interface Dashboard {
  organization: { verification_status: string; is_sandbox: boolean; review_note: string | null };
  money: Money[];
  active_campaigns: number;
  activity: { participants_joined: number; completed_activities: number; approved_completions: number; rejected_attempts: number; in_review: number };
  campaigns: {
    campaign_id: string;
    campaign_name: string;
    campaign_status: string;
    is_sandbox: boolean;
    reward_per_completion_minor: number;
    currency: string;
    maximum_participants: number;
    committed_slots: number;
    reserved_slots: number;
    completion_rate: number | null;
  }[];
}

interface ReportRow {
  bucket_start: string;
  approved_completions: number;
  submissions: number;
}

export default function DashboardPage() {
  const { org } = useSession();
  const [data, setData] = useState<Dashboard | null>(null);
  const [series, setSeries] = useState<ReportRow[]>([]);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!org) return;
    let alive = true;
    (async () => {
      try {
        const from = new Date(Date.now() - 13 * 86400_000);
        const [d, r] = await Promise.all([
          rpc<Dashboard>("business_dashboard", { p_org: org.organization_id }),
          rpc<ReportRow[]>("business_report", { p_org: org.organization_id, p_granularity: "day", p_from: from.toISOString(), p_to: new Date().toISOString() }),
        ]);
        if (alive) {
          setData(d);
          setSeries(r);
        }
      } catch (err) {
        if (alive) setError(friendlyError(err).message);
      }
    })();
    return () => {
      alive = false;
    };
  }, [org]);

  if (!org) return <Loading />;
  if (error) return <Notice tone="red">{error}</Notice>;
  if (!data) return <Loading />;

  const money = data.money[0];
  const currency = money?.currency ?? "USD";
  const live = data.campaigns.filter((c) => ["active", "scheduled", "paused", "funding_received", "awaiting_funding"].includes(c.campaign_status));

  return (
    <div className="stack" style={{ gap: 22 }}>
      <div className="page-head">
        <div>
          <h1>Dashboard</h1>
          <p>Recorded figures for {org.organization_name}{data.organization.is_sandbox ? " (sandbox test money only)" : ""}.</p>
        </div>
        {canManage(org) ? (
          <Link className="btn primary" href="/campaigns/new"><Plus size={16} /> Create campaign</Link>
        ) : null}
      </div>

      {data.organization.verification_status === "pending_review" ? (
        <Notice>MoneyBeats is reviewing your organisation. You can design campaigns meanwhile; checkout opens once you&apos;re approved.</Notice>
      ) : null}
      {data.organization.verification_status === "changes_requested" ? (
        <Notice tone="gold">MoneyBeats asked for a few changes: {data.organization.review_note ?? "see Settings"}.</Notice>
      ) : null}
      {data.organization.is_sandbox ? (
        <Notice tone="gold">
          <SandboxBadge /> Everything here uses test funding and test participants. It isn&apos;t revenue and can never become real money.
        </Notice>
      ) : null}

      <div className="grid four">
        <Stat icon={<Wallet size={22} />} label="Campaign funding" value={formatMoney(money?.verified_funding_minor ?? 0, currency)}
          hint={money?.unsettled_minor ? `${formatMoney(money.unsettled_minor, currency)} paid, not yet settled` : "Verified payments"} />
        <Stat icon={<Megaphone size={22} />} label="Active campaigns" value={String(data.active_campaigns)} hint={`${data.campaigns.length} in total`} />
        <Stat icon={<Headphones size={22} />} label="Completed sessions" value={String(data.activity.approved_completions)}
          hint={`${data.activity.completed_activities} submitted · ${data.activity.in_review} in review`} />
        <Stat icon={<ChartColumn size={22} />} label="Allocated rewards" value={formatMoney(money?.allocated_reward_funding_minor ?? 0, currency)}
          hint={`${formatMoney(money?.committed_rewards_minor ?? 0, currency)} committed · ${formatMoney(money?.reserved_rewards_minor ?? 0, currency)} reserved`} />
      </div>

      <div className="card">
        <div className="panel-title">
          <h2>Campaign activity</h2>
          <span className="small muted">Accepted completions, last 14 days</span>
        </div>
        <AreaChart
          points={series.map((r) => Number(r.approved_completions))}
          labels={series.map((r) => new Date(r.bucket_start).toLocaleDateString("en-US", { weekday: "short" }))}
        />
        {series.every((r) => Number(r.submissions) === 0) ? (
          <p className="small muted" style={{ marginBottom: 0 }}>No campaign activity recorded yet. It appears here as listeners complete your campaigns.</p>
        ) : null}
      </div>

      <div className="stack">
        <div className="spread">
          <h2>Active campaigns</h2>
          <Link href="/campaigns">View all</Link>
        </div>
        {live.length === 0 ? (
          <Empty title="No active campaigns yet">Create a campaign, get it reviewed and funded, and it will show up here.</Empty>
        ) : (
          live.map((c) => {
            const pct = c.maximum_participants > 0 ? (100 * c.committed_slots) / c.maximum_participants : 0;
            return (
              <Link key={c.campaign_id} href={`/campaigns/${c.campaign_id}`} className="campaign-row">
                <div className="spread">
                  <div>
                    <div className="row"><h3>{c.campaign_name}</h3><StatusBadge status={c.campaign_status} />{c.is_sandbox ? <SandboxBadge /> : null}</div>
                    <div className="meta">{formatMoney(c.reward_per_completion_minor, c.currency)} per qualifying session</div>
                  </div>
                  <strong style={{ color: "var(--ice)", fontSize: 22 }}>{Math.round(pct)}%</strong>
                </div>
                <div style={{ marginTop: 14 }}><Progress value={pct} /></div>
              </Link>
            );
          })
        )}
        {canManage(org) ? <Link className="btn primary block" href="/campaigns/new"><Plus size={18} /> Create campaign</Link> : null}
      </div>

      {money ? (
        <div className="card">
          <h2>Where your money goes</h2>
          <p className="muted small">From verified payments. Refunds and open disputes are shown separately.</p>
          <div className="table-wrap">
            <table>
              <tbody>
                <tr><td>Campaign purchases</td><td className="num">{money.campaign_purchases}</td></tr>
                <tr><td>Total paid (gross)</td><td className="num">{formatMoney(money.total_paid_minor, currency)}</td></tr>
                <tr><td>Allocated to listener rewards</td><td className="num">{formatMoney(money.allocated_reward_funding_minor, currency)}</td></tr>
                <tr><td>MoneyBeats service allocation</td><td className="num">{formatMoney(money.service_allocation_minor, currency)}</td></tr>
                <tr><td>Available for new participants</td><td className="num">{formatMoney(money.available_funding_minor, currency)}</td></tr>
                <tr><td>Refunded</td><td className="num">{formatMoney(money.refunds_minor, currency)}</td></tr>
                <tr><td>Under dispute</td><td className="num">{formatMoney(money.disputed_minor, currency)}</td></tr>
              </tbody>
            </table>
          </div>
        </div>
      ) : null}
    </div>
  );
}
