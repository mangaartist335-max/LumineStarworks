"use client";

import {
  Building2,
  Calculator,
  FileText,
  LayoutDashboard,
  LogOut,
  Megaphone,
  Receipt,
  Settings,
  ShieldCheck,
  Users,
} from "lucide-react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect } from "react";
import { Brand, NotConfigured } from "./brand";
import { Loading, SandboxBadge, StatusBadge } from "./ui";
import { useSession } from "@/lib/session";

const NAV = [
  { href: "/dashboard", label: "Dashboard", icon: LayoutDashboard },
  { href: "/campaigns", label: "Campaigns", icon: Megaphone },
  { href: "/transactions", label: "Transactions", icon: Receipt },
  { href: "/reports", label: "Reports", icon: FileText },
  { href: "/team", label: "Team", icon: Users },
  { href: "/pricing", label: "Pricing", icon: Calculator },
  { href: "/settings", label: "Settings", icon: Settings },
];

/** Paths staff can open without belonging to an organisation. */
const STAFF_ONLY_OK = ["/admin", "/pricing", "/settings"];

export function Shell({ children }: { children: React.ReactNode }) {
  const { configured, ready, session, access, org, selectOrg, signOut } = useSession();
  const path = usePathname();
  const router = useRouter();
  const isStaff = (access?.staff_roles.length ?? 0) > 0;

  useEffect(() => {
    if (!configured || !ready) return;
    if (!session) {
      router.replace("/login");
    } else if (access && access.organizations.length === 0 && !(isStaff && STAFF_ONLY_OK.some((p) => path.startsWith(p)))) {
      router.replace(isStaff ? "/admin" : "/onboarding");
    }
  }, [configured, ready, session, access, isStaff, path, router]);

  if (!configured) return <NotConfigured />;
  if (!ready || !session || !access) {
    return (
      <div className="auth-wrap">
        <Loading />
      </div>
    );
  }

  const links = [...NAV, ...(isStaff ? [{ href: "/admin", label: "MoneyBeats admin", icon: ShieldCheck }] : [])];
  const isActive = (href: string) => path === href || path.startsWith(`${href}/`);

  return (
    <div className="shell">
      <aside className="sidebar">
        <Brand href="/dashboard" />
        {access.organizations.length > 0 ? (
          <div className="field">
            <label htmlFor="org-switch">Organisation</label>
            <select id="org-switch" value={org?.organization_id ?? ""} onChange={(e) => selectOrg(e.target.value)}>
              {access.organizations.map((o) => (
                <option key={o.organization_id} value={o.organization_id}>
                  {o.organization_name}{o.is_sandbox ? " (sandbox)" : ""}
                </option>
              ))}
            </select>
          </div>
        ) : null}
        <nav className="nav" aria-label="Main">
          {links.map(({ href, label, icon: Icon }) => (
            <Link key={href} href={href} className={isActive(href) ? "active" : ""}>
              <Icon size={18} /> {label}
            </Link>
          ))}
        </nav>
        <div style={{ marginTop: "auto" }} className="stack">
          <Link href="/onboarding" className="btn small"><Building2 size={14} /> Add organisation</Link>
          <button
            className="btn small"
            onClick={async () => {
              await signOut();
              router.replace("/login");
            }}
          >
            <LogOut size={14} /> Sign out
          </button>
        </div>
      </aside>
      <div>
        <nav className="mobile-nav" aria-label="Main">
          {links.map(({ href, label }) => (
            <Link key={href} href={href} className={isActive(href) ? "active" : ""}>{label}</Link>
          ))}
        </nav>
        <main className="main">
          {org ? (
            <div className="topbar">
              <div className="row">
                <strong>{org.organization_name}</strong>
                <StatusBadge status={org.verification_status} />
                {org.is_sandbox ? <SandboxBadge /> : null}
                <span className="badge">{org.role}</span>
              </div>
              <span className="small muted">{access.environment === "production" ? "" : `Environment: ${access.environment}`}</span>
            </div>
          ) : null}
          {children}
        </main>
      </div>
    </div>
  );
}
