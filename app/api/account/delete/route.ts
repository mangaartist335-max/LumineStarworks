import { NextResponse } from "next/server";
import { TOO_MANY_REQUESTS, allowRequest } from "@/lib/rate-limit";
import { getRequestAuth } from "@/lib/supabase/request";
import { deleteAccount } from "@/lib/account";
import { isSameOrigin } from "@/lib/http";

// Used by the mobile app (bearer token). The website uses the same
// deleteAccount() through a server action.
export async function POST(request: Request) {
  const { supabase, user, audience } = await getRequestAuth(request);
  if (!user) {
    return NextResponse.json({ error: "Please sign in again." }, { status: 401 });
  }
  if (!allowRequest(`delete:${user.id}`, 5, 60000)) {
    return NextResponse.json(TOO_MANY_REQUESTS, { status: 429 });
  }
  if (audience === "web" && !isSameOrigin(request)) {
    return NextResponse.json({ error: "Forbidden." }, { status: 403 });
  }
  const { error } = await deleteAccount(supabase, user);
  if (error) return NextResponse.json({ error }, { status: 500 });
  return NextResponse.json({ deleted: true });
}
