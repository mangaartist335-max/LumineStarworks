import "server-only";

/**
 * Defence in depth for cookie-authenticated POSTs (CSRF): the browser's
 * Origin header must match the host this request was sent to. Requests from
 * the mobile app use a bearer token instead of cookies and don't need this.
 */
export function isSameOrigin(request: Request): boolean {
  const origin = request.headers.get("origin");
  if (!origin) return false;
  const host = request.headers.get("x-forwarded-host") ?? request.headers.get("host");
  try {
    return !!host && new URL(origin).host === host;
  } catch {
    return false;
  }
}
