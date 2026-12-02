"use client";

import { Download, Receipt } from "lucide-react";
import { useEffect, useState } from "react";
import { Empty, Loading, Notice, SandboxBadge, StatusBadge } from "@/components/ui";
import { downloadCsv, toCsv } from "@/lib/csv";
import { friendlyError } from "@/lib/errors";
import { formatDate, formatMoney } from "@/lib/format";
import { useSession } from "@/lib/session";
import { supabase } from "@/lib/supabase";

interface Order {
  order_id: string;
  campaign_id: string;
  provider: string;
  provider_reference: string | null;
  payment_status: string;
  gross_amount_minor: number;
  amount_paid_minor: number;
  amount_refunded_minor: number;
  amount_disputed_minor: number;
  currency: string;
  is_sandbox: boolean;
  paid_at: string | null;
  funding_verified_at: string | null;
  created_at: string;
  commercial_campaigns: { campaign_name: string } | null;
}

interface BudgetRecord {
  budget_record_id: number;
  campaign_id: string;
  record_type: string;
  amount_minor: number;
  currency: string;
  is_sandbox: boolean;
  created_at: string;
  commercial_campaigns: { campaign_name: string } | null;
}

const RECORD_LABELS: Record<string, string> = {
  payment_confirmed: "Payment confirmed",
  payment_refunded: "Refund",
  dispute_opened: "Dispute opened",
  dispute_won: "Dispute resolved in your favour",
  dispute_lost: "Dispute lost",
  funding_verified: "Funding verified",
  reward_reserved: "Reward reserved for a participant",
  reservation_released: "Reservation released",
  reward_committed: "Reward committed (accepted completion)",
  commitment_reversed: "Commitment reversed",
};

export default function Transactions() {
  const { org } = useSession();
  const [orders, setOrders] = useState<Order[] | null>(null);
  const [records, setRecords] = useState<BudgetRecord[]>([]);
  const [receipt, setReceipt] = useState<Order | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!org) return;
    const db = supabase();
    Promise.all([
      db.from("campaign_orders").select("*, commercial_campaigns(campaign_name)").eq("organization_id", org.organization_id).order("created_at", { ascending: false }),
      db.from("campaign_budget_records").select("budget_record_id, campaign_id, record_type, amount_minor, currency, is_sandbox, created_at, commercial_campaigns(campaign_name)")
        .eq("organization_id", org.organization_id).order("budget_record_id", { ascending: false }).limit(500),
    ]).then(([o, r]) => {
      if (o.error || r.error) setError(friendlyError(o.error ?? r.error).message);
      setOrders((o.data ?? []) as unknown as Order[]);
      setRecords((r.data ?? []) as unknown as BudgetRecord[]);
    });
  }, [org]);

  if (!orders) return <Loading />;

  return (
    <div className="stack" style={{ gap: 20 }}>
      <div className="page-head">
        <div>
          <h1>Transactions</h1>
          <p>Campaign purchases and every recorded change to your campaign funding.</p>
        </div>
        <button className="btn" disabled={records.length === 0} onClick={() => downloadCsv(`moneybeats-transactions-${new Date().toISOString().slice(0, 10)}.csv`, toCsv(records, [
          { header: "Date", value: (r) => r.created_at },
          { header: "Campaign", value: (r) => r.commercial_campaigns?.campaign_name },
          { header: "Type", value: (r) => RECORD_LABELS[r.record_type] ?? r.record_type },
          { header: "Amount (minor units)", value: (r) => r.amount_minor },
          { header: "Currency", value: (r) => r.currency },
          { header: "Sandbox", value: (r) => (r.is_sandbox ? "yes" : "no") },
        ]))}>
          <Download size={16} /> Export CSV
        </button>
      </div>
      {error ? <Notice tone="red">{error}</Notice> : null}

      <div className="card">
        <h2>Campaign purchases</h2>
        {orders.length === 0 ? <p className="muted">No purchases yet.</p> : (
          <div className="table-wrap">
            <table>
              <thead><tr><th>Date</th><th>Campaign</th><th>Status</th><th className="num">Amount</th><th className="num">Refunded</th><th></th></tr></thead>
              <tbody>
                {orders.map((o) => (
                  <tr key={o.order_id}>
                    <td>{formatDate(o.created_at, true)}</td>
                    <td>{o.commercial_campaigns?.campaign_name} {o.is_sandbox ? <SandboxBadge /> : null}</td>
                    <td><StatusBadge status={o.payment_status} /></td>
                    <td className="num">{formatMoney(o.gross_amount_minor, o.currency)}</td>
                    <td className="num">{o.amount_refunded_minor ? formatMoney(o.amount_refunded_minor, o.currency) : "—"}</td>
                    <td>{o.amount_paid_minor > 0 ? <button className="btn small" onClick={() => setReceipt(o)}><Receipt size={14} /> Receipt</button> : null}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>

      {receipt ? (
        <div className="card stack" aria-label="Receipt">
          <div className="spread"><h2>Receipt</h2><button className="btn small" onClick={() => window.print()}>Print</button></div>
          {receipt.is_sandbox ? <Notice tone="gold">Sandbox receipt: test money, not a real payment.</Notice> : null}
          <div className="table-wrap">
            <table>
              <tbody>
                <tr><td>Seller</td><td>MoneyBeats (commercial campaign services)</td></tr>
                <tr><td>Customer</td><td>{org?.organization_name}</td></tr>
                <tr><td>Campaign</td><td>{receipt.commercial_campaigns?.campaign_name}</td></tr>
                <tr><td>Order reference</td><td className="code">{receipt.order_id}</td></tr>
                <tr><td>Payment reference</td><td className="code">{receipt.provider_reference ?? "—"}</td></tr>
                <tr><td>Paid</td><td>{formatDate(receipt.paid_at, true)}</td></tr>
                <tr><td>Amount paid</td><td>{formatMoney(receipt.amount_paid_minor, receipt.currency)}</td></tr>
                <tr><td>Refunded</td><td>{formatMoney(receipt.amount_refunded_minor, receipt.currency)}</td></tr>
              </tbody>
            </table>
          </div>
          <p className="small muted" style={{ margin: 0 }}>Your payment provider also emails an official receipt. Taxes, where they apply, are shown on that receipt.</p>
        </div>
      ) : null}

      <div className="card">
        <h2>Funding activity</h2>
        {records.length === 0 ? <Empty title="No funding activity yet" /> : (
          <div className="table-wrap">
            <table>
              <thead><tr><th>Date</th><th>Campaign</th><th>What happened</th><th className="num">Amount</th></tr></thead>
              <tbody>
                {records.map((r) => (
                  <tr key={r.budget_record_id}>
                    <td>{formatDate(r.created_at, true)}</td>
                    <td>{r.commercial_campaigns?.campaign_name}</td>
                    <td>{RECORD_LABELS[r.record_type] ?? r.record_type}{r.is_sandbox ? " (sandbox)" : ""}</td>
                    <td className="num">{formatMoney(r.amount_minor, r.currency)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </div>
  );
}
