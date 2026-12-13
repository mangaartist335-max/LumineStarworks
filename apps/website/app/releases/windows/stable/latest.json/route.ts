// The in-app updater's feed for the stable Windows channel. Built from the same
// validated release record as the download page, so they always agree, and
// only for a release the owner approved. Each update package is also signed;
// the app checks that signature before installing anything.
import { loadWindowsRelease, updaterFeed } from "@/lib/releases";

export const dynamic = "force-static";

export async function GET() {
  const { manifest } = await loadWindowsRelease();
  const feed = manifest && manifest.channel === "stable" ? updaterFeed(manifest) : null;
  if (!feed) {
    return new Response("No Windows release is published yet.", {
      status: 404,
      headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "public, max-age=300" },
    });
  }
  return Response.json(feed, { headers: { "Cache-Control": "public, max-age=300" } });
}
