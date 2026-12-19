"use client";

import { Download } from "lucide-react";
import { useEffect, useState } from "react";
import { AreaChart, Field, Loading, Notice } from "@/components/ui";
import { downloadCsv, toCsv } from "@/lib/csv";
import { friendlyError } from "@/lib/errors";
import { formatMoney } from "@/lib/format";
import { useSession } from "@/lib/session";
import { rpc, supabase } from "@/lib/supabase";

interface Row {
  bucket_start: string;
  participants_joined: number;
  submissions: number;
  approved_completions: number;
  rejected_attempts: number;
  in_review: number;
  committed_rewards_minor: number;
  payments_minor: number;
  refunds_minor: number;
}

const RANGES = { day: 30, week: 26 * 7, month: 365 } as const;

export default function Reports() {
  const { org } = useSession();
  const [granularity, setGranularity] = useState<"day" | "week" | "month">("day");
  const [campaign, setCampaign] = useState<string>("");
  const [campaigns, setCampaigns] = useState<{ campaign_id: string; campaign_name: string }[]>([]);
  const [rows, setRows] = useState<Row[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!org) return;
    supabase().from("commercial_campaigns").select("campaign_id, campaign_name").eq("organization_id", org.organization_id)
      .order("created_at", { ascending: false }).then(({ data }) => setCampaigns(data ?? []));
  }, [org]);

  useEffect(() => {
    if (!org) return;
    const from = new Date(Date.now() - RANGES[granularity] * 86400_000);
    rpc<Row[]>("business_report", {
      p_org: org.organization_id,
      p_campaign: campaign || null,
      p_granularity: granularity,
      p_from: from.toISOString(),
      p_to: new Date().toISOString(),
    }).then(setRows).catch((err) => setError(friendlyError(err).message));
  }, [org, granularity, campaign]);

  const label = (iso: string) => {
    const d = new Date(iso);
    return granularity === "month" ? d.toLocaleDateString("en-US", { month: "short", year: "2-digit" }) : d.toLocaleDateString("en-US", { month: "short", day: "numeric" });
  };
  const totals = (rows ?? []).reduce(
    (t, r) => ({
      joined: t.joined + Number(r.participants_joined),
      submissions: t.submissions + Number(r.submissions),
      approved: t.approved + Number(r.approved_completions),
      committed: t.committed + Number(r.committed_rewards_minor),
    }),
    { joined: 0, submissions: 0, approved: 0, committed: 0 },
  );
  const rate = totals.submissions > 0 ? Math.round((100 * totals.approved) / totals.submissions) : null;

  return (
    <div className="stack" style={{ gap: 20 }}>
      <div className="page-head">
        <div>
          <h1>Reports</h1>
          <p>Aggregated, anonymous activity. Individual participants are never identified.</p>
        </div>
        <button className="btn" disabled={!rows || rows.length === 0} onClick={() => rows && downloadCsv(
          `moneybeats-report-${granularity}-${new Date().toISOString().slice(0, 10)}.csv`,
          toCsv(rows, [
            { header: "Period start", value: (r) => r.bucket_start },
            { header: "Participants joined", value: (r) => r.participants_joined },
            { header: "Submissions", value: (r) => r.submissions },
            { header: "Accepted completions", value: (r) => r.approved_completions },
            { header: "Rejected attempts", value: (r) => r.rejected_attempts },
            { header: "In review", value: (r) => r.in_review },
            { header: "Rewards committed (minor units)", value: (r) => r.committed_rewards_minor },
            { header: "Payments (minor units)", value: (r) => r.payments_minor },
            { header: "Refunds (minor units)", value: (r) => r.refunds_minor },
          ]),
        )}>
          <Download size={16} /> Export CSV
        </button>
      </div>
      <div className="row">
        <div className="tabs" role="tablist" style={{ margin: 0 }}>
          {(["day", "week", "month"] as const).map((g) => (
            <button key={g} role="tab" aria-selected={granularity === g} className={granularity === g ? "active" : ""} onClick={() => setGranularity(g)}>
              {g === "day" ? "Daily" : g === "week" ? "Weekly" : "Monthly"}
            </button>
          ))}
        </div>
        <div style={{ minWidth: 240 }}>
          <Field label="Campaign" htmlFor="report-campaign">
            <select id="report-campaign" value={campaign} onChange={(e) => setCampaign(e.target.value)}>
              <option value="">All campaigns</option>
              {campaigns.map((c) => <option key={c.campaign_id} value={c.campaign_id}>{c.campaign_name}</option>)}
            </select>
          </Field>
        </div>
      </div>
      {error ? <Notice tone="red">{error}</Notice> : null}
      {!rows ? <Loading /> : (
        <>
          <div className="grid four">
            <div className="stat"><span className="label">Participants joined</span><span className="value">{totals.joined}</span></div>
            <div className="stat"><span className="label">Submissions</span><span className="value">{totals.submissions}</span></div>
            <div className="stat"><span className="label">Accepted completions</span><span className="value">{totals.approved}</span><span className="hint">{rate === null ? "No submissions yet" : `${rate}% of submissions`}</span></div>
            <div className="stat"><span className="label">Rewards committed</span><span className="value">{formatMoney(totals.committed)}</span></div>
          </div>
          <div className="card">
            <h2>Accepted completions</h2>
            <AreaChart points={rows.map((r) => Number(r.approved_completions))} labels={rows.map((r) => label(r.bucket_start))} />
          </div>
          <div className="card">
            <div className="table-wrap">
              <table>
                <thead>
                  <tr><th>Period</th><th className="num">Joined</th><th className="num">Submitted</th><th className="num">Accepted</th><th className="num">Rejected</th><th className="num">In review</th><th className="num">Committed</th><th className="num">Payments</th><th className="num">Refunds</th></tr>
                </thead>
                <tbody>
                  {[...rows].reverse().filter((r) => Number(r.participants_joined) + Number(r.submissions) + Number(r.payments_minor) + Number(r.refunds_minor) > 0).map((r) => (
                    <tr key={r.bucket_start}>
                      <td>{label(r.bucket_start)}</td>
                      <td className="num">{r.participants_joined}</td>
                      <td className="num">{r.submissions}</td>
                      <td className="num">{r.approved_completions}</td>
                      <td className="num">{r.rejected_attempts}</td>
                      <td className="num">{r.in_review}</td>
                      <td className="num">{formatMoney(r.committed_rewards_minor)}</td>
                      <td className="num">{formatMoney(r.payments_minor)}</td>
                      <td className="num">{formatMoney(r.refunds_minor)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <p className="small muted" style={{ marginBottom: 0 }}>Only periods with activity are listed. Accepted completions met the campaign&apos;s activity requirements; playback data alone can&apos;t prove a person was paying attention.</p>
          </div>
        </>
      )}
    </div>
  );
}
