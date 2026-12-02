/* eslint-disable @next/next/no-img-element */
import Link from "next/link";

export function Brand({ href = "/" }: { href?: string }) {
  return (
    <Link href={href} className="brand" style={{ color: "var(--text)", textDecoration: "none" }}>
      <img src="/logo.png" alt="" />
      <div>
        <strong>MoneyBeats</strong>
        <span>Business Portal</span>
      </div>
    </Link>
  );
}

export function NotConfigured() {
  return (
    <div className="auth-wrap">
      <div className="auth-card card stack">
        <Brand />
        <h1>Almost ready</h1>
        <p className="muted">
          This copy of MoneyBeats Business isn&apos;t connected to a MoneyBeats backend yet. The project owner
          sets <code>NEXT_PUBLIC_SUPABASE_URL</code> and the public <code>NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY</code>{" "}
          when deploying (see <code>moneybeats/docs/COMMERCIAL.md</code>).
        </p>
      </div>
    </div>
  );
}
