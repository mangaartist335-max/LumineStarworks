import Link from "next/link";
import { ArrowLeft } from "lucide-react";
import { NewProjectForm } from "@/components/projects/NewProjectForm";
import { createClient } from "@/lib/supabase/server";
import { getUserPlan } from "@/lib/entitlements";
import { PLANS } from "@/lib/plans";

export default async function NewProjectPage() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const plan = PLANS[user ? await getUserPlan(supabase, user.id) : "free"];

  return (
    <div className="mx-auto max-w-3xl px-6 py-10 sm:px-8">
      <Link
        href="/dashboard"
        className="mb-6 inline-flex items-center gap-1.5 text-sm text-muted hover:text-foreground"
      >
        <ArrowLeft className="h-3.5 w-3.5" />
        Back to dashboard
      </Link>
      <h1 className="text-2xl font-semibold tracking-tight">
        What do you want to make?
      </h1>
      <p className="mt-1.5 text-sm text-muted">
        Describe it in your own words. The more detail you give, the better your app turns out.
      </p>
      <p className="mt-1 text-xs text-muted-foreground">
        On {plan.name} you can make up to {plan.blueprintsPerDay} blueprints and {plan.buildsPerDay} app builds every 24 hours.
        {plan.id !== "pro_plus" && (
          <>
            {" "}
            <Link href="/pricing" className="text-accent hover:underline">
              Need more?
            </Link>
          </>
        )}
      </p>

      <div className="mt-8 rounded-xl border border-border bg-surface p-6 sm:p-8">
        <NewProjectForm />
      </div>
    </div>
  );
}
