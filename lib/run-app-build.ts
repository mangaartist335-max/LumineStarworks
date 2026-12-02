import "server-only";
import type { SupabaseClient } from "@supabase/supabase-js";
import { BriefGenerationError } from "@/lib/anthropic";
import { buildAppHtml, fixAppHtml, type BuildAppParams } from "@/lib/app-builder";
import { notifyUser } from "@/lib/push";

export interface AppBuildOptions {
  /** The app the project already has, if any. */
  previousHtml?: string | null;
  /** Errors someone hit while using the app: fix these instead of rebuilding. */
  fixErrors?: string[];
  /** Model override for this plan (see appBuildModelFor). */
  model?: string;
}

// Runs inside after(), once the API response has been sent, and records the
// outcome on the project row for the client's poll to pick up.
//
// If the project already had a working app and this run doesn't finish, that
// app stays: the row goes back to "done" with a short note in app_error, so
// people keep what they had instead of losing it to a failed rebuild.
export async function runAppBuild(
  supabase: SupabaseClient,
  projectId: string,
  params: BuildAppParams,
  { previousHtml = null, fixErrors = [], model }: AppBuildOptions = {}
): Promise<void> {
  const fixing = fixErrors.length > 0 && !!previousHtml;
  try {
    const html = fixing
      ? await fixAppHtml(previousHtml!, fixErrors, model)
      : await buildAppHtml(params, model);
    const { error } = await supabase
      .from("projects")
      .update({ app_html: html, app_status: "done", app_error: null })
      .eq("id", projectId);
    if (error) {
      console.error("[app-build.save]", error);
      await markUnfinished(supabase, projectId, "Your app was built but couldn't be saved. Please try again.", previousHtml);
      return;
    }
    await notifyUser(supabase, {
      title: fixing ? "Your app is fixed ✨" : "Your app is ready 🎉",
      body: fixing ? `${params.name} is ready to play again.` : `${params.name} is built and ready to play.`,
      projectId,
    });
  } catch (error) {
    console.error("[app-build.run]", error);
    const message =
      error instanceof BriefGenerationError
        ? error.message
        : "Something went wrong while building your app. Please try again.";
    await markUnfinished(supabase, projectId, message, previousHtml);
    await notifyUser(supabase, {
      title: fixing ? "Your app fix didn't finish" : "Your app build didn't finish",
      body: `${params.name}: tap to try again.`,
      projectId,
    });
  }
}

async function markUnfinished(
  supabase: SupabaseClient,
  projectId: string,
  message: string,
  previousHtml: string | null
) {
  const update = previousHtml
    ? {
        app_status: "done",
        app_error: /unchanged|previous version/i.test(message)
          ? message
          : `${message} Your previous version is still here.`,
      }
    : { app_status: "failed", app_error: message };
  const { error } = await supabase.from("projects").update(update).eq("id", projectId);
  if (error) console.error("[app-build.markUnfinished]", error);
}
