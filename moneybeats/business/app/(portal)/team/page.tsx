"use client";

import { Copy, Mail } from "lucide-react";
import { useCallback, useEffect, useState } from "react";
import { Field, Loading, Notice } from "@/components/ui";
import { friendlyError } from "@/lib/errors";
import { formatDate } from "@/lib/format";
import { useSession } from "@/lib/session";
import { rpc, supabase } from "@/lib/supabase";

interface Member {
  user_id: string;
  organization_role: string;
  display_name: string | null;
  email: string;
  joined_at: string;
  is_you: boolean;
}

interface Invitation {
  invitation_id: string;
  invited_email: string;
  organization_role: string;
  expires_at: string;
  accepted_at: string | null;
  revoked_at: string | null;
}

export default function Team() {
  const { org, refresh } = useSession();
  const [members, setMembers] = useState<Member[] | null>(null);
  const [invites, setInvites] = useState<Invitation[]>([]);
  const [email, setEmail] = useState("");
  const [role, setRole] = useState("analyst");
  const [code, setCode] = useState<string | null>(null);
  const [message, setMessage] = useState<{ tone: "red" | "green"; text: string } | null>(null);
  const owner = org?.role === "owner";

  const [version, setVersion] = useState(0);
  const load = useCallback(async () => setVersion((v) => v + 1), []);

  useEffect(() => {
    if (!org) return;
    (async () => {
      try {
        const list = await rpc<Member[]>("business_members", { p_org: org.organization_id });
        setMembers(list);
        if (org.role === "owner") {
          const { data } = await supabase().from("organization_invitations").select("invitation_id, invited_email, organization_role, expires_at, accepted_at, revoked_at")
            .eq("organization_id", org.organization_id).order("created_at", { ascending: false });
          setInvites(data ?? []);
        }
      } catch (err) {
        setMessage({ tone: "red", text: friendlyError(err).message });
      }
    })();
  }, [org, version]);

  async function run(fn: () => Promise<unknown>, ok: string) {
    setMessage(null);
    try {
      await fn();
      setMessage({ tone: "green", text: ok });
      await load();
    } catch (err) {
      setMessage({ tone: "red", text: friendlyError(err).message });
    }
  }

  if (!org || !members) return <Loading />;
  const link = code ? `${window.location.origin}/invite?token=${encodeURIComponent(code)}` : "";

  return (
    <div className="stack" style={{ gap: 20 }}>
      <div className="page-head">
        <div>
          <h1>Team</h1>
          <p>Owners manage the team and billing, managers run campaigns, analysts can view reports.</p>
        </div>
      </div>
      {message ? <Notice tone={message.tone}>{message.text}</Notice> : null}

      <div className="card">
        <div className="table-wrap">
          <table>
            <thead><tr><th>Name</th><th>Email</th><th>Role</th><th>Joined</th><th></th></tr></thead>
            <tbody>
              {members.map((m) => (
                <tr key={m.user_id}>
                  <td>{m.display_name ?? "—"} {m.is_you ? <span className="badge blue">You</span> : null}</td>
                  <td>{m.email}</td>
                  <td>
                    {owner && !m.is_you ? (
                      <select aria-label={`Role for ${m.email}`} value={m.organization_role} onChange={(e) => run(() => rpc("business_update_member_role", { p_org: org.organization_id, p_user: m.user_id, p_role: e.target.value }), "Role updated.")}>
                        <option value="owner">Owner</option>
                        <option value="manager">Manager</option>
                        <option value="analyst">Analyst</option>
                      </select>
                    ) : <span className="badge">{m.organization_role}</span>}
                  </td>
                  <td>{formatDate(m.joined_at)}</td>
                  <td>
                    {owner && !m.is_you ? (
                      <button className="btn small danger" onClick={() => window.confirm(`Remove ${m.email} from ${org.organization_name}?`) && run(() => rpc("business_remove_member", { p_org: org.organization_id, p_user: m.user_id }), "Removed.")}>Remove</button>
                    ) : m.is_you ? (
                      <button className="btn small" onClick={() => window.confirm(`Leave ${org.organization_name}?`) && run(async () => {
                        await rpc("business_remove_member", { p_org: org.organization_id, p_user: m.user_id });
                        await refresh();
                      }, "You left the organisation.")}>Leave</button>
                    ) : null}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </div>

      {owner ? (
        <div className="card stack">
          <h2>Invite someone</h2>
          <div className="grid two">
            <Field label="Their email" htmlFor="invite-email"><input id="invite-email" type="email" value={email} onChange={(e) => setEmail(e.target.value)} /></Field>
            <Field label="Role" htmlFor="invite-role">
              <select id="invite-role" value={role} onChange={(e) => setRole(e.target.value)}>
                <option value="analyst">Analyst (view reports)</option>
                <option value="manager">Manager (run campaigns)</option>
                <option value="owner">Owner (everything)</option>
              </select>
            </Field>
          </div>
          <button className="btn primary" disabled={!email.includes("@")} onClick={() => run(async () => {
            const res = await rpc<{ token: string }>("business_invite_member", { p_org: org.organization_id, p_email: email, p_role: role });
            setCode(res.token);
            setEmail("");
          }, "Invitation created. Share the link below with them.")}>
            <Mail size={16} /> Create invitation
          </button>
          {code ? (
            <div className="stack" style={{ gap: 8 }}>
              <span className="small muted">This link works once, for that email address, for 7 days. It won&apos;t be shown again.</span>
              <div className="code" data-testid="invite-link">{link}</div>
              <button className="btn small" onClick={() => navigator.clipboard?.writeText(link)}><Copy size={14} /> Copy link</button>
            </div>
          ) : null}
          {invites.length > 0 ? (
            <div className="table-wrap">
              <table>
                <thead><tr><th>Email</th><th>Role</th><th>Status</th><th></th></tr></thead>
                <tbody>
                  {invites.map((i) => {
                    const state = i.accepted_at ? "Accepted" : i.revoked_at ? "Revoked" : new Date(i.expires_at) < new Date() ? "Expired" : "Waiting";
                    return (
                      <tr key={i.invitation_id}>
                        <td>{i.invited_email}</td>
                        <td>{i.organization_role}</td>
                        <td>{state}</td>
                        <td>{state === "Waiting" ? <button className="btn small" onClick={() => run(() => rpc("business_revoke_invitation", { p_invitation: i.invitation_id }), "Invitation revoked.")}>Revoke</button> : null}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
