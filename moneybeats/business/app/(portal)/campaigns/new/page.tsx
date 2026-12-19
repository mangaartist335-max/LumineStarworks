"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { CampaignForm } from "@/components/campaign-form";
import { Notice, SandboxBadge } from "@/components/ui";
import { emptyDraft } from "@/lib/campaign";
import { friendlyError } from "@/lib/errors";
import { canManage, useSession } from "@/lib/session";
import { rpc } from "@/lib/supabase";

export default function NewCampaign() {
  const { org } = useSession();
  const router = useRouter();
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (!org) return null;
  if (!canManage(org)) return <Notice tone="gold">Only owners and managers can create campaigns.</Notice>;

  return (
    <div className="stack">
      <div className="page-head">
        <div>
          <h1>Create campaign</h1>
          <p>Save a draft, preview it, then submit it for MoneyBeats review.</p>
        </div>
        {org.is_sandbox ? <SandboxBadge /> : null}
      </div>
      {error ? <Notice tone="red">{error}</Notice> : null}
      <CampaignForm
        initial={emptyDraft()}
        saving={saving}
        onSave={async (input) => {
          setSaving(true);
          setError(null);
          try {
            const id = await rpc<string>("business_save_campaign", { p_org: org.organization_id, p_campaign: null, p_input: input });
            router.push(`/campaigns/${id}`);
          } catch (err) {
            setError(friendlyError(err).message);
            setSaving(false);
          }
        }}
      />
    </div>
  );
}
