"use client";

import { CircleCheck, Info, TriangleAlert } from "lucide-react";
import { STATUS_LABELS } from "@/lib/format";

export function StatusBadge({ status }: { status: string }) {
  const tone =
    ["active", "approved", "paid", "funding_received", "accepted", "completed"].includes(status)
      ? "green"
      : ["submitted_for_review", "pending_review", "awaiting_funding", "scheduled", "checkout_open", "processing", "needs_review"].includes(status)
        ? "blue"
        : ["cancelled", "rejected", "suspended", "failed", "disputed", "expired"].includes(status)
          ? "red"
          : ["paused", "changes_requested", "partially_refunded", "refunded"].includes(status)
            ? "gold"
            : "";
  return <span className={`badge ${tone}`}>{STATUS_LABELS[status] ?? status.replace(/_/g, " ")}</span>;
}

export function SandboxBadge() {
  return <span className="badge gold">Sandbox · test money</span>;
}

export function Notice({
  tone = "blue",
  children,
}: {
  tone?: "blue" | "gold" | "red" | "green";
  children: React.ReactNode;
}) {
  const Icon = tone === "red" || tone === "gold" ? TriangleAlert : tone === "green" ? CircleCheck : Info;
  return (
    <div className={`notice ${tone === "blue" || tone === "green" ? "" : tone}`} role={tone === "red" ? "alert" : "status"}>
      <Icon size={18} color={tone === "red" ? "var(--danger)" : tone === "gold" ? "var(--gold)" : "var(--ice)"} />
      <div>{children}</div>
    </div>
  );
}

export function Stat({
  icon,
  label,
  value,
  hint,
}: {
  icon: React.ReactNode;
  label: string;
  value: string;
  hint?: string;
}) {
  return (
    <div className="stat">
      {icon}
      <span className="label">{label}</span>
      <span className="value">{value}</span>
      {hint ? <span className="hint">{hint}</span> : null}
    </div>
  );
}

export function Progress({ value }: { value: number }) {
  const pct = Math.max(0, Math.min(100, value));
  return (
    <div className="progress" role="progressbar" aria-valuenow={Math.round(pct)} aria-valuemin={0} aria-valuemax={100}>
      <div style={{ width: `${pct}%` }} />
    </div>
  );
}

export function Field({
  label,
  help,
  children,
  htmlFor,
}: {
  label: string;
  help?: string;
  children: React.ReactNode;
  htmlFor?: string;
}) {
  return (
    <div className="field">
      <label htmlFor={htmlFor}>{label}</label>
      {children}
      {help ? <span className="help">{help}</span> : null}
    </div>
  );
}

export function Empty({ title, children }: { title: string; children?: React.ReactNode }) {
  return (
    <div className="card flat" style={{ textAlign: "center", padding: 36 }}>
      <h3>{title}</h3>
      {children ? <div className="muted" style={{ marginTop: 8 }}>{children}</div> : null}
    </div>
  );
}

export function Loading({ label = "Loading…" }: { label?: string }) {
  return <p className="muted" aria-live="polite">{label}</p>;
}

/** A small area chart (SVG), for real recorded series only. */
export function AreaChart({ points, labels }: { points: number[]; labels: string[] }) {
  const width = 640;
  const height = 200;
  const max = Math.max(1, ...points);
  const step = points.length > 1 ? width / (points.length - 1) : width;
  const coords = points.map((p, i) => [i * step, height - 12 - (p / max) * (height - 32)]);
  const line = coords.map(([x, y], i) => `${i === 0 ? "M" : "L"}${x.toFixed(1)},${y.toFixed(1)}`).join(" ");
  const area = `${line} L${width},${height} L0,${height} Z`;
  const tickEvery = Math.max(1, Math.ceil(labels.length / 7));
  return (
    <div>
      <svg viewBox={`0 0 ${width} ${height}`} width="100%" height="200" role="img" aria-label="Activity over time" preserveAspectRatio="none">
        <defs>
          <linearGradient id="mbArea" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stopColor="#3478f6" stopOpacity="0.55" />
            <stop offset="100%" stopColor="#3478f6" stopOpacity="0.02" />
          </linearGradient>
        </defs>
        {[0.25, 0.5, 0.75].map((f) => (
          <line key={f} x1="0" x2={width} y1={height * f} y2={height * f} stroke="#2c3546" strokeDasharray="4 6" />
        ))}
        {points.length > 0 ? (
          <>
            <path d={area} fill="url(#mbArea)" />
            <path d={line} fill="none" stroke="#67c8ff" strokeWidth="3" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
          </>
        ) : null}
      </svg>
      <div className="spread small muted" style={{ marginTop: 6 }}>
        {labels.map((l, i) => (i % tickEvery === 0 || i === labels.length - 1 ? <span key={i}>{l}</span> : null))}
      </div>
    </div>
  );
}
