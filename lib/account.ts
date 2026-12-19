import "server-only";
import type { SupabaseClient, User } from "@supabase/supabase-js";
import { getSubscription } from "@/lib/entitlements";
import { cancelAllSubscriptions } from "@/lib/billing";
import { createAdminClient } from "@/lib/supabase/admin";
import { getStripe } from "@/lib/stripe";

/**
 * Permanently deletes a user's account. Any paid plan is cancelled in Stripe
 * first, so nobody keeps getting billed for an account that no longer exists.
 * Projects, plans and history go with the account (on delete cascade).
 */
export async function deleteAccount(
  supabase: SupabaseClient,
  user: Pick<User, "id">
): Promise<{ error: string | null }> {
  const subscription = await getSubscription(supabase, user.id);
  const admin = createAdminClient();

  if (subscription?.stripe_customer_id) {
    const stripe = getStripe();
    if (!stripe || !admin) {
      return { error: "Billing is temporarily unavailable, so your plan can't be cancelled yet. Please try again later." };
    }
    try {
      await cancelAllSubscriptions(stripe, subscription.stripe_customer_id);
    } catch (error) {
      console.error("[account.delete.cancel]", error);
      return { error: "Couldn't cancel your plan, so your account wasn't deleted. Please try again." };
    }
  }

  if (admin) {
    const { error } = await admin.auth.admin.deleteUser(user.id);
    if (error) {
      console.error("[account.delete.admin]", error);
      return { error: "Couldn't delete your account. Please try again." };
    }
    return { error: null };
  }

  // No service key configured (and no billing): the user deletes themselves.
  const { error } = await supabase.rpc("delete_my_account");
  if (error) {
    console.error("[account.delete.rpc]", error);
    return {
      error:
        error.code === "PGRST202"
          ? "Account deletion isn't set up yet. Run supabase/migrations/0005_mobile_app.sql in Supabase."
          : "Couldn't delete your account. Please try again.",
    };
  }
  return { error: null };
}
