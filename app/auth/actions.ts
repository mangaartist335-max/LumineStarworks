"use server";

import { redirect } from "next/navigation";
import { headers } from "next/headers";
import { createClient } from "@/lib/supabase/server";
import { SITE } from "@/lib/site";

export interface AuthActionState {
  error: string | null;
  info?: string | null;
}

export async function signInAction(
  _prevState: AuthActionState,
  formData: FormData
): Promise<AuthActionState> {
  const email = String(formData.get("email") || "").trim();
  const password = String(formData.get("password") || "");
  const redirectTo = String(formData.get("redirectTo") || "/dashboard");

  if (!email || !password) {
    return { error: "Enter your email and password." };
  }

  const supabase = await createClient();
  const { error } = await supabase.auth.signInWithPassword({
    email,
    password,
  });

  if (error) {
    return {
      error:
        error.message === "Invalid login credentials"
          ? "That email and password don't match an account."
          : error.message,
    };
  }

  // Same-site paths only: "//other.site" and "/\\other.site" would leave BuildBrief.
  const safe = /^\/(?![/\\])/.test(redirectTo) ? redirectTo : "/dashboard";
  redirect(safe);
}

export async function signUpAction(
  _prevState: AuthActionState,
  formData: FormData
): Promise<AuthActionState> {
  const email = String(formData.get("email") || "").trim();
  const password = String(formData.get("password") || "");
  const displayName = String(formData.get("displayName") || "").trim().slice(0, 80);
  const agreed = formData.get("agreeTerms") === "yes";

  if (!email || !password) {
    return { error: "Enter your email and password." };
  }
  if (!agreed) {
    return {
      error: `Please confirm you're ${SITE.minimumAge} or older and agree to the Terms and Privacy Policy.`,
    };
  }
  if (password.length < 8) {
    return { error: "Password must be at least 8 characters." };
  }

  const origin = (await headers()).get("origin") || "";

  const supabase = await createClient();
  const { data, error } = await supabase.auth.signUp({
    email,
    password,
    options: {
      data: {
        display_name: displayName || email.split("@")[0],
        // A record of what the person agreed to, and when.
        terms_version: SITE.termsVersion,
        terms_accepted_at: new Date().toISOString(),
        age_confirmed: SITE.minimumAge,
      },
      emailRedirectTo: `${origin}/auth/callback`,
    },
  });

  if (error) {
    return { error: error.message };
  }

  if (!data.session) {
    return {
      error: null,
      info: "Check your inbox to confirm your email, then sign in.",
    };
  }

  redirect("/dashboard");
}

export async function signOutAction() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  redirect("/");
}

export async function requestPasswordResetAction(
  _prevState: AuthActionState,
  formData: FormData
): Promise<AuthActionState> {
  const email = String(formData.get("email") || "").trim();
  if (!email) return { error: "Enter your email." };

  const origin = (await headers()).get("origin") || "";
  const supabase = await createClient();
  const { error } = await supabase.auth.resetPasswordForEmail(email, {
    redirectTo: `${origin}/auth/callback?next=/settings/password`,
  });
  if (error) {
    console.error("[auth.resetPassword]", error.message);
  }
  // Same message either way, so this can't be used to discover accounts.
  return {
    error: null,
    info: "If there's an account for that email, a reset link is on its way.",
  };
}
