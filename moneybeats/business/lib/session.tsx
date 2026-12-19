"use client";

import type { Session } from "@supabase/supabase-js";
import { createContext, useCallback, useContext, useEffect, useMemo, useState } from "react";
import { config } from "./config";
import { rpc, supabase } from "./supabase";

export interface OrgAccess {
  organization_id: string;
  organization_name: string;
  organization_type: string;
  verification_status: string;
  is_sandbox: boolean;
  role: "owner" | "manager" | "analyst";
  has_current_agreement: boolean;
}

export interface CommercialAccess {
  user_id: string;
  email_confirmed: boolean;
  environment: "development" | "staging" | "production";
  sandbox_allowed: boolean;
  production_campaigns_enabled: boolean;
  staff_roles: string[];
  mfa_required_for_staff: boolean;
  aal: string;
  current_terms: { version: string; title: string; summary: string; is_draft: boolean };
  organizations: OrgAccess[];
}

interface SessionState {
  ready: boolean;
  configured: boolean;
  session: Session | null;
  access: CommercialAccess | null;
  org: OrgAccess | null;
  selectOrg: (id: string) => void;
  refresh: () => Promise<void>;
  signOut: () => Promise<void>;
}

const Ctx = createContext<SessionState | null>(null);
const ORG_KEY = "mb-business-org";

function readStoredOrg(): string | null {
  try {
    return window.localStorage.getItem(ORG_KEY);
  } catch {
    return null;
  }
}

export function SessionProvider({ children }: { children: React.ReactNode }) {
  const [ready, setReady] = useState(!config.ok);
  const [session, setSession] = useState<Session | null>(null);
  const [access, setAccess] = useState<CommercialAccess | null>(null);
  // Read once on the client (the value isn't rendered until the session is ready).
  const [orgId, setOrgId] = useState<string | null>(() => (typeof window === "undefined" ? null : readStoredOrg()));

  const load = useCallback(async (s: Session | null) => {
    setSession(s);
    if (!s) {
      setAccess(null);
      setReady(true);
      return;
    }
    try {
      setAccess(await rpc<CommercialAccess>("my_commercial_access"));
    } catch {
      setAccess(null);
    }
    setReady(true);
  }, []);

  useEffect(() => {
    if (!config.ok) return;
    const client = supabase();
    client.auth.getSession().then(({ data }) => load(data.session));
    const { data } = client.auth.onAuthStateChange((event, s) => {
      if (event === "SIGNED_IN" || event === "SIGNED_OUT" || event === "USER_UPDATED" || event === "MFA_CHALLENGE_VERIFIED") {
        load(s);
      } else {
        setSession(s);
      }
    });
    return () => data.subscription.unsubscribe();
  }, [load]);

  const value = useMemo<SessionState>(() => {
    const orgs = access?.organizations ?? [];
    const org = orgs.find((o) => o.organization_id === orgId) ?? orgs[0] ?? null;
    return {
      ready,
      configured: config.ok,
      session,
      access,
      org,
      selectOrg: (id) => {
        setOrgId(id);
        try {
          window.localStorage.setItem(ORG_KEY, id);
        } catch {
          // Remembering the choice is a convenience only.
        }
      },
      refresh: async () => {
        const { data } = await supabase().auth.getSession();
        await load(data.session);
      },
      signOut: async () => {
        await supabase().auth.signOut();
        setAccess(null);
        setSession(null);
      },
    };
  }, [ready, session, access, orgId, load]);

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useSession(): SessionState {
  const value = useContext(Ctx);
  if (!value) throw new Error("useSession must be used inside SessionProvider");
  return value;
}

export function canManage(org: OrgAccess | null): boolean {
  return org?.role === "owner" || org?.role === "manager";
}
