"use client";

import { useEffect, useState } from "react";
import { Loading, Notice } from "@/components/ui";
import { formatMoney, formatPercent } from "@/lib/format";
import { simulate } from "@/lib/simulator";
import { rpc } from "@/lib/supabase";

interface Policy {
  version: number;
  listener_allocation_bps: number;
  min_reward_minor: number;
  max_reward_minor: number;
  suggested_rewards_minor: number[];
  min_participants: number;
  max_participants: number;
  minimum_participant_age: number;
  currencies: string[];
  max_campaign_days: number;
  disclosure: string;
}

export default function Pricing() {
  const [policy, setPolicy] = useState<Policy | null>(null);
  const [reward, setReward] = useState(1000);
  const [participants, setParticipants] = useState(100);
  const [campaigns, setCampaigns] = useState(10);
  const [allocation, setAllocation] = useState(5000);

  useEffect(() => {
    rpc<Policy>("current_pricing_policy").then((p) => {
      setPolicy(p);
      setAllocation(p.listener_allocation_bps);
    });
  }, []);

  if (!policy) return <Loading />;
  const sim = simulate({ rewardMinor: reward, participants, campaignsPerMonth: campaigns, listenerAllocationBps: allocation });
  const listenerShare = sim.monthlyGrossMinor > 0 ? (100 * sim.listenerRewardsMinor) / sim.monthlyGrossMinor : 50;

  return (
    <div className="stack" style={{ gap: 20 }}>
      <div className="page-head"><div><h1>Pricing</h1><p>How campaign prices are worked out, and a planning simulator.</p></div></div>

      <div className="card stack">
        <h2>Current pricing policy (v{policy.version})</h2>
        <div className="grid three">
          <div className="stat"><span className="label">Listener reward share</span><span className="value">{formatPercent(policy.listener_allocation_bps)}</span><span className="hint">of each campaign&apos;s price</span></div>
          <div className="stat"><span className="label">Reward per completion</span><span className="value">{formatMoney(policy.min_reward_minor)}–{formatMoney(policy.max_reward_minor)}</span><span className="hint">Suggested: {policy.suggested_rewards_minor.map((r) => formatMoney(r)).join(", ")}</span></div>
          <div className="stat"><span className="label">Participants</span><span className="value">{policy.min_participants.toLocaleString()}–{policy.max_participants.toLocaleString()}</span><span className="hint">Aged {policy.minimum_participant_age}+, up to {policy.max_campaign_days} days</span></div>
        </div>
        <p className="small muted" style={{ margin: 0 }}>{policy.disclosure}</p>
        <Notice>
          Example: 100 participants × $10.00 reward = $1,000.00 listener reward budget, plus a $1,000.00 MoneyBeats service
          allocation, for a $2,000.00 campaign. Every campaign keeps the pricing version it was priced under.
        </Notice>
      </div>

      <div className="card stack" style={{ gap: 18 }}>
        <div>
          <h2>MoneyBeats Business economics</h2>
          <p className="muted small" style={{ margin: "6px 0 0" }}>A planning simulator with illustrative numbers, not actual revenue.</p>
        </div>
        {[
          { label: "Reward per qualifying song", value: formatMoney(reward), input: <input type="range" min={100} max={1000} step={50} value={reward} onChange={(e) => setReward(Number(e.target.value))} aria-label="Reward per qualifying song" /> },
          { label: "Participants per campaign", value: participants.toLocaleString(), input: <input type="range" min={10} max={1000} step={10} value={participants} onChange={(e) => setParticipants(Number(e.target.value))} aria-label="Participants per campaign" /> },
          { label: "Monthly campaigns sold", value: String(campaigns), input: <input type="range" min={1} max={100} step={1} value={campaigns} onChange={(e) => setCampaigns(Number(e.target.value))} aria-label="Monthly campaigns sold" /> },
          { label: "Listener revenue allocation", value: formatPercent(allocation), input: <input type="range" min={2000} max={8000} step={500} value={allocation} onChange={(e) => setAllocation(Number(e.target.value))} aria-label="Listener revenue allocation" /> },
        ].map((row) => (
          <div key={row.label} className="stack" style={{ gap: 8 }}>
            <div className="spread"><span className="muted">{row.label}</span><strong style={{ fontSize: 20 }}>{row.value}</strong></div>
            {row.input}
          </div>
        ))}
        <hr style={{ border: 0, borderTop: "1px solid var(--outline)", width: "100%" }} />
        <div className="grid two">
          <div><span className="muted small">Required price per campaign</span><div style={{ fontSize: 28, fontWeight: 800 }}>{formatMoney(sim.pricePerCampaignMinor)}</div></div>
          <div><span className="muted small">Monthly gross revenue</span><div style={{ fontSize: 28, fontWeight: 800 }}>{formatMoney(sim.monthlyGrossMinor)}</div></div>
        </div>
        <div className="split-bar" aria-hidden>
          <div style={{ width: `${listenerShare}%`, background: "#1aa34a" }} />
          <div style={{ width: `${100 - listenerShare}%`, background: "var(--primary)" }} />
        </div>
        <div className="grid two">
          <div><span className="muted">Listener rewards</span><div style={{ fontSize: 26, fontWeight: 800, color: "#22c55e" }}>{formatMoney(sim.listenerRewardsMinor)}</div></div>
          <div><span className="muted">MoneyBeats retains</span><div style={{ fontSize: 26, fontWeight: 800, color: "var(--primary)" }}>{formatMoney(sim.moneyBeatsRetainsMinor)}</div></div>
        </div>
        <p className="small muted" style={{ margin: 0 }}>
          Illustrative commercial targets before operating expenses, fees and taxes. Assumes every campaign sells and every
          participation slot is completed. The real allocation is set by MoneyBeats&apos; published pricing policy
          (currently {formatPercent(policy.listener_allocation_bps)}).
        </p>
      </div>
    </div>
  );
}
