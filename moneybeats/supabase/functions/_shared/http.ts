// HTTP plumbing shared by the MoneyBeats Edge Functions: CORS, JSON
// responses, structured errors, request size limits and sanitised logs.

export const corsHeaders: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

/** An error that becomes a structured JSON response. */
export class HttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
    readonly details?: unknown,
    readonly headers: Record<string, string> = {},
  ) {
    super(message);
  }
}

export function json(
  body: unknown,
  status = 200,
  headers: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      'Content-Type': 'application/json; charset=utf-8',
      'Cache-Control': 'no-store',
      ...headers,
    },
  });
}

export function errorResponse(error: HttpError): Response {
  return json(
    {
      error: {
        code: error.code,
        message: error.message,
        ...(error.details === undefined ? {} : { details: error.details }),
      },
    },
    error.status,
    error.headers,
  );
}

/** Reads a JSON body, refusing anything bigger than [maxBytes]. */
export async function readJson(req: Request, maxBytes: number): Promise<unknown> {
  const declared = Number(req.headers.get('content-length') ?? '0');
  if (declared > maxBytes) {
    throw new HttpError(413, 'payload_too_large', 'The request is too large.');
  }
  const bytes = new Uint8Array(await req.arrayBuffer());
  if (bytes.byteLength > maxBytes) {
    throw new HttpError(413, 'payload_too_large', 'The request is too large.');
  }
  if (bytes.byteLength === 0) {
    throw new HttpError(400, 'invalid_request', 'The request body is empty.');
  }
  try {
    return JSON.parse(new TextDecoder().decode(bytes));
  } catch {
    throw new HttpError(400, 'invalid_json', 'The request body is not valid JSON.');
  }
}

/** A short, non-reversible tag for a user id, so logs never hold the id. */
export async function logTag(userId: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(userId));
  return Array.from(new Uint8Array(digest).slice(0, 4))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

/** One structured log line. Never pass tokens, emails or request bodies. */
export function log(fields: Record<string, string | number | boolean | null>): void {
  console.log(JSON.stringify({ at: new Date().toISOString(), ...fields }));
}

type Handler = (req: Request) => Promise<Response>;

/**
 * Like [serve], for endpoints called by other servers (payment and partner
 * callbacks): no CORS, a chosen set of methods, and the same sanitised
 * logging. Unexpected errors become 500 so the sender retries later.
 */
export function serveCallback(name: string, methods: string[], handler: Handler): void {
  Deno.serve(async (req) => {
    const started = performance.now();
    let response: Response;
    try {
      if (!methods.includes(req.method)) {
        throw new HttpError(405, 'method_not_allowed', `Use ${methods.join(' or ')}.`);
      }
      response = await handler(req);
    } catch (error) {
      if (error instanceof HttpError) {
        response = new Response(JSON.stringify({ error: { code: error.code, message: error.message } }), {
          status: error.status,
          headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' },
        });
      } else {
        log({ fn: name, event: 'unexpected_error', kind: (error as Error)?.name ?? 'unknown' });
        response = new Response(JSON.stringify({ error: { code: 'server_error' } }), {
          status: 500,
          headers: { 'Content-Type': 'application/json; charset=utf-8' },
        });
      }
    }
    log({ fn: name, status: response.status, ms: Math.round(performance.now() - started) });
    return response;
  });
}

/** Reads a request body as raw bytes (for signature checks), with a limit. */
export async function readRaw(req: Request, maxBytes: number): Promise<Uint8Array> {
  const declared = Number(req.headers.get('content-length') ?? '0');
  if (declared > maxBytes) {
    throw new HttpError(413, 'payload_too_large', 'The request is too large.');
  }
  const bytes = new Uint8Array(await req.arrayBuffer());
  if (bytes.byteLength > maxBytes) {
    throw new HttpError(413, 'payload_too_large', 'The request is too large.');
  }
  return bytes;
}

/**
 * Wraps a POST-only function with CORS, error mapping and a log line per
 * request (function name, status and duration only).
 */
export function serve(name: string, handler: Handler): void {
  Deno.serve(async (req) => {
    if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
    const started = performance.now();
    let response: Response;
    try {
      if (req.method !== 'POST') {
        throw new HttpError(405, 'method_not_allowed', 'Use POST.');
      }
      response = await handler(req);
    } catch (error) {
      if (error instanceof HttpError) {
        response = errorResponse(error);
      } else {
        // Unexpected: log the type only, never the details (they could
        // contain personal data).
        log({ fn: name, event: 'unexpected_error', kind: (error as Error)?.name ?? 'unknown' });
        response = errorResponse(
          new HttpError(500, 'server_error', 'Something went wrong on our side. Please try again.'),
        );
      }
    }
    log({ fn: name, status: response.status, ms: Math.round(performance.now() - started) });
    return response;
  });
}
