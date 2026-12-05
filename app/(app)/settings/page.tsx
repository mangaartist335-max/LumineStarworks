import { redirect } from "next/navigation";
import { LogOut } from "lucide-react";
import { createClient } from "@/lib/supabase/server";
import { DisplayNameForm } from "@/components/settings/DisplayNameForm";
import { signOutAction } from "@/app/auth/actions";
import { Button, ButtonLink } from "@/components/ui/Button";
import { DeleteAccount } from "@/components/settings/DeleteAccount";
import { BillingCard } from "@/components/billing/BillingCard";
import { YourData } from "@/components/settings/YourData";
import { getSubscription } from "@/lib/entitlements";
import { getUsageToday } from "@/lib/generation-limit";
import { effectivePlan } from "@/lib/plans";
import { isBillingConfigured } from "@/lib/stripe";

export default async function SettingsPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const params = await searchParams;
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect("/auth/sign-in");
  }

  const [{ data: profile }, subscription] = await Promise.all([
    supabase.from("profiles").select("display_name").eq("id", user.id).maybeSingle(),
    getSubscription(supabase, user.id),
  ]);
  const plan = effectivePlan(subscription);
  const usage = await getUsageToday(supabase, user.id, plan);

  return (
    <div className="mx-auto max-w-2xl px-6 py-10 sm:px-8">
      <h1 className="text-2xl font-semibold tracking-tight">Settings</h1>
      <p className="mt-1 text-sm text-muted">Manage your account.</p>

      <div className="mt-8 rounded-xl border border-border bg-surface p-6">
        <h2 className="text-sm font-semibold text-foreground">Profile</h2>
        <div className="mt-4 space-y-5">
          <div>
            <p className="mb-1.5 text-sm font-medium text-foreground">Email</p>
            <p className="text-sm text-muted">{user.email}</p>
          </div>
          <DisplayNameForm displayName={profile?.display_name || ""} />
        </div>
      </div>

      <BillingCard
        plan={plan}
        status={subscription?.status ?? null}
        hasBillingAccount={!!subscription?.stripe_customer_id}
        periodEnd={subscription?.current_period_end ?? null}
        cancelAtPeriodEnd={!!subscription?.cancel_at_period_end}
        billingEnabled={isBillingConfigured()}
        usage={usage}
        checkoutSuccess={params.checkout === "success"}
      />

      <div className="mt-6 rounded-xl border border-border bg-surface p-6">
        <h2 className="text-sm font-semibold text-foreground">Session</h2>
        <p className="mt-1.5 text-sm text-muted">
          Change your password or sign out of BuildBrief on this device.
        </p>
        <div className="mt-4 flex flex-wrap gap-2">
          <ButtonLink href="/settings/password" variant="secondary">
            Change password
          </ButtonLink>
          <form action={signOutAction}>
            <Button type="submit" variant="secondary">
              <LogOut className="h-4 w-4" />
              Sign out
            </Button>
          </form>
        </div>
      </div>

      <YourData />

      <div className="mt-6 rounded-xl border border-danger/30 bg-surface p-6">
        <h2 className="text-sm font-semibold text-foreground">Delete account</h2>
        <p className="mt-1.5 text-sm text-muted">
          Permanently delete your account and everything in it. Any paid plan is cancelled first.
        </p>
        <div className="mt-4">
          <DeleteAccount />
        </div>
      </div>
    </div>
  );
}
