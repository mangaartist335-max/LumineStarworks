import type { NextRequest } from "next/server";
import { updateSession } from "@/lib/supabase/proxy";

export async function proxy(request: NextRequest) {
  return updateSession(request);
}

export const config = {
  matcher: [
    // MoneyBeats (public/moneybeats) is a static app with no sign-in.
    "/((?!_next/static|_next/image|favicon.ico|sw.js|offline.html|manifest.webmanifest|api/stripe/webhook|moneybeats|.*\\.(?:svg|png|jpg|jpeg|gif|webp)$).*)",
  ],
};
