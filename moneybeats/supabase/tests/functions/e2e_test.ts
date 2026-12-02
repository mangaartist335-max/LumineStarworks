// End-to-end tests against a running local Supabase stack (never a hosted
// project). Real sign-ups with email confirmation (read from the local
// Mailpit inbox), two independent accounts, and every Edge Function.
//
//   cd moneybeats && ./tool/backend_test.sh
//
// Needs: MB_SUPABASE_URL, MB_PUBLISHABLE_KEY, MB_SERVICE_KEY, MB_MAILPIT_URL
// (the script fills them in from `supabase status`).

import { assert, assertEquals, assertNotEquals } from 'jsr:@std/assert@1';

const URL_ = Deno.env.get('MB_SUPABASE_URL') ?? 'http://127.0.0.1:54321';
const PUBLIC_KEY = Deno.env.get('MB_PUBLISHABLE_KEY') ?? '';
const SERVICE_KEY = Deno.env.get('MB_SERVICE_KEY') ?? '';
const MAILPIT = Deno.env.get('MB_MAILPIT_URL') ?? 'http://127.0.0.1:54324';

if (!/^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(URL_)) {
  throw new Error('These tests only run against a local stack.');
}

const run = crypto.randomUUID().slice(0, 8);
const password = 'Listen2Music!';

interface Session {
  access_token: string;
  refresh_token: string;
  user: { id: string; email: string };
}

async function call(
  path: string,
  init: RequestInit & { token?: string; key?: string } = {},
): Promise<{ status: number; body: any }> {
  const headers = new Headers(init.headers);
  headers.set('apikey', init.key ?? PUBLIC_KEY);
  if (init.token) headers.set('Authorization', `Bearer ${init.token}`);
  if (init.body && !headers.has('Content-Type')) headers.set('Content-Type', 'application/json');
  const res = await fetch(`${URL_}${path}`, { ...init, headers });
  const text = await res.text();
  let body: any = text;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    // keep text
  }
  return { status: res.status, body };
}

const fn = (name: string, token: string | undefined, body: unknown, key?: string) =>
  call(`/functions/v1/${name}`, { method: 'POST', token, key, body: JSON.stringify(body) });

/** Counts rows as the server, ignoring Row Level Security. */
async function serverCount(table: string, filter: string): Promise<number> {
  const res = await fetch(`${URL_}/rest/v1/${table}?${filter}&select=*`, {
    headers: {
      apikey: SERVICE_KEY,
      ...(SERVICE_KEY.split('.').length === 3 ? { Authorization: `Bearer ${SERVICE_KEY}` } : {}),
      Prefer: 'count=exact',
      Range: '0-0',
    },
  });
  await res.body?.cancel();
  return Number(res.headers.get('content-range')?.split('/')[1] ?? 'NaN');
}

async function confirmationLink(email: string, subjectHint: RegExp): Promise<string> {
  for (let attempt = 0; attempt < 40; attempt++) {
    const search = await (await fetch(`${MAILPIT}/api/v1/search?query=${encodeURIComponent(`to:${email}`)}`)).json();
    const message = (search.messages ?? []).find((m: any) => subjectHint.test(m.Subject));
    if (message) {
      const full = await (await fetch(`${MAILPIT}/api/v1/message/${message.ID}`)).json();
      const link = /(https?:\/\/[^\s"'<>]+\/auth\/v1\/verify[^\s"'<>]+)/.exec(full.Text ?? full.HTML ?? '');
      if (link) return link[1].replace(/&amp;/g, '&');
    }
    await new Promise((r) => setTimeout(r, 250));
  }
  throw new Error(`No email for ${email}`);
}

async function signUp(name: string): Promise<{ email: string }> {
  const email = `${name}.${run}@example.test`;
  const res = await call('/auth/v1/signup', {
    method: 'POST',
    body: JSON.stringify({ email, password, data: { username: `${name}_${run}`, display_name: name } }),
  });
  assertEquals(res.status, 200, JSON.stringify(res.body));
  return { email };
}

async function signIn(email: string): Promise<{ status: number; session?: Session; body: any }> {
  const res = await call('/auth/v1/token?grant_type=password', {
    method: 'POST',
    body: JSON.stringify({ email, password }),
  });
  return { status: res.status, session: res.status === 200 ? res.body : undefined, body: res.body };
}

function listen(id: string, minutesAgo: number) {
  const start = new Date(Date.now() - minutesAgo * 60_000);
  return {
    local_session_id: id,
    track_fingerprint: 'b'.repeat(64),
    started_at: start.toISOString(),
    ended_at: new Date(start.getTime() + 180_000).toISOString(),
    elapsed_playback_ms: 180_000,
    media_duration_ms: 180_000,
    unique_content_played_ms: 180_000,
    completion_percentage: 100,
    session_status: 'completed',
    reached_end: true,
    speed_min: 1,
    speed_max: 1,
    client_flags: [],
    origin: 'signed_in',
    policy_version: 1,
  };
}

// Shared across the steps below (they run in order).
let ana: Session;
let ben: Session;
const anaPhone = crypto.randomUUID();
const anaTablet = crypto.randomUUID();
const benPhone = crypto.randomUUID();

Deno.test('registration needs a confirmed email', async () => {
  const { email } = await signUp('ana');
  const early = await signIn(email);
  assertEquals(early.status, 400);
  assertEquals(early.body.error_code, 'email_not_confirmed');

  const link = await confirmationLink(email, /confirm/i);
  const confirm = await fetch(link, { redirect: 'manual' });
  await confirm.body?.cancel();
  assert([302, 303].includes(confirm.status), `confirmation redirects (${confirm.status})`);

  const later = await signIn(email);
  assertEquals(later.status, 200, JSON.stringify(later.body));
  ana = later.session!;

  const benEmail = (await signUp('ben')).email;
  const benLink = await confirmationLink(benEmail, /confirm/i);
  await (await fetch(benLink, { redirect: 'manual' })).body?.cancel();
  ben = (await signIn(benEmail)).session!;
  assert(ben);
});

Deno.test('wrong passwords and weak passwords are refused', async () => {
  const wrong = await call('/auth/v1/token?grant_type=password', {
    method: 'POST',
    body: JSON.stringify({ email: ana.user.email, password: 'not-the-password1' }),
  });
  assertEquals(wrong.status, 400);
  assertEquals(wrong.body.error_code, 'invalid_credentials');
  const weak = await call('/auth/v1/signup', {
    method: 'POST',
    body: JSON.stringify({ email: `weak.${run}@example.test`, password: 'short' }),
  });
  assertEquals(weak.status, 422);
});

Deno.test('each person reads only their own profile', async () => {
  const mine = await call('/rest/v1/profiles?select=id,username,display_name', { token: ana.access_token });
  assertEquals(mine.status, 200);
  assertEquals(mine.body.length, 1);
  assertEquals(mine.body[0].id, ana.user.id);
  assertEquals(mine.body[0].username, `ana_${run}`);

  const sneaky = await call(`/rest/v1/profiles?id=eq.${ana.user.id}`, {
    method: 'PATCH',
    token: ben.access_token,
    body: JSON.stringify({ display_name: 'Changed by Ben' }),
    headers: { Prefer: 'return=representation' },
  });
  assertEquals(sneaky.body, []);
  const check = await call('/rest/v1/profiles?select=display_name', { token: ana.access_token });
  assertEquals(check.body[0].display_name, 'ana');

  const anon = await call('/rest/v1/profiles?select=id');
  assert(anon.status === 401 || (anon.status === 200 && anon.body.length === 0), 'signed-out visitors see nothing');
});

Deno.test('devices register, and only their owner can remove them', async () => {
  const reg = await fn('register-device', ana.access_token, {
    device_id: anaPhone,
    device_name: 'Ana\'s phone',
    platform: 'android',
  });
  assertEquals(reg.status, 200, JSON.stringify(reg.body));
  assertEquals(reg.body.new, true);
  assertEquals((await fn('register-device', ben.access_token, {
    device_id: benPhone,
    device_name: 'Ben\'s phone',
    platform: 'ios',
  })).status, 200);

  const theft = await fn('revoke-device', ben.access_token, { device_id: anaPhone });
  assertEquals(theft.status, 404, 'Ben can\'t remove Ana\'s device');
  const list = await call('/rest/v1/registered_devices?select=device_id,revoked_at', { token: ana.access_token });
  assertEquals(list.body.length, 1);
  assertEquals(list.body[0].revoked_at, null);

  const invalid = await fn('register-device', ana.access_token, { device_id: 'nope', platform: 'toaster' });
  assertEquals(invalid.status, 400);
  assertEquals(invalid.body.error.code, 'invalid_request');
});

Deno.test('listening sync stores, assesses and deduplicates', async () => {
  const first = await fn('sync-listening', ana.access_token, {
    device_id: anaPhone,
    sessions: [listen('e2e-1', 5)],
  });
  assertEquals(first.status, 200, JSON.stringify(first.body));
  assertEquals(first.body.results[0].result, 'stored');
  assertEquals(first.body.results[0].assessment_status, 'accepted');

  const again = await fn('sync-listening', ana.access_token, {
    device_id: anaPhone,
    sessions: [listen('e2e-1', 5)],
  });
  assertEquals(again.body.results[0].result, 'duplicate');
  assertEquals(await serverCount('listening_session_submissions', `user_id=eq.${ana.user.id}`), 1);

  // Ben can't post into Ana's device, or read her records.
  const borrowed = await fn('sync-listening', ben.access_token, {
    device_id: anaPhone,
    sessions: [listen('e2e-ben', 5)],
  });
  assertEquals(borrowed.status, 409);
  assertEquals(borrowed.body.error.code, 'device_not_registered');
  const peek = await call('/rest/v1/listening_session_submissions?select=*', { token: ben.access_token });
  assertEquals(peek.body, []);

  // Nobody writes listening records or assessments directly.
  const direct = await call('/rest/v1/listening_session_assessments', {
    method: 'POST',
    token: ben.access_token,
    body: JSON.stringify({ submission_id: crypto.randomUUID(), user_id: ben.user.id, assessment_status: 'accepted' }),
  });
  assert(direct.status === 401 || direct.status === 403, `direct assessment write refused (${direct.status})`);
  const money = await call('/rest/v1/listening_session_assessments?select=financially_eligible', {
    token: ana.access_token,
  });
  assert(money.body.every((a: any) => a.financially_eligible === false), 'nothing is eligible for money');
});

Deno.test('admin endpoints refuse signed-in users', async () => {
  const asUser = await fn('assess-listening', ana.access_token, {});
  assertEquals(asUser.status, 403);
  const asPublic = await fn('assess-listening', undefined, {}, PUBLIC_KEY);
  assertEquals(asPublic.status, 403);
  const asServer = await call('/functions/v1/assess-listening', {
    method: 'POST',
    key: SERVICE_KEY,
    headers: { Authorization: `Bearer ${SERVICE_KEY}` },
    body: '{}',
  });
  assertEquals(asServer.status, 200, JSON.stringify(asServer.body));
});

Deno.test('rate limits stop runaway requests', async () => {
  let limited = false;
  for (let i = 0; i < 35 && !limited; i++) {
    const res = await fn('revoke-device', ben.access_token, { device_id: crypto.randomUUID() });
    limited = res.status === 429;
    if (limited) assertEquals(res.body.error.code, 'rate_limited');
  }
  assert(limited, 'the 31st removal within an hour is refused');
});

Deno.test('sessions refresh, and removing a device ends its session', async () => {
  const refreshed = await call('/auth/v1/token?grant_type=refresh_token', {
    method: 'POST',
    body: JSON.stringify({ refresh_token: ana.refresh_token }),
  });
  assertEquals(refreshed.status, 200);
  assertNotEquals(refreshed.body.access_token, ana.access_token);
  ana = refreshed.body;

  // A second sign-in, as Ana's tablet.
  const tablet = (await signIn(ana.user.email)).session!;
  assertEquals((await fn('register-device', tablet.access_token, {
    device_id: anaTablet,
    device_name: 'Ana\'s tablet',
    platform: 'web',
  })).status, 200);

  const removed = await fn('revoke-device', ana.access_token, { device_id: anaTablet });
  assertEquals(removed.status, 200);
  assertEquals(removed.body.session_ended, true);

  const stale = await call('/auth/v1/token?grant_type=refresh_token', {
    method: 'POST',
    body: JSON.stringify({ refresh_token: tablet.refresh_token }),
  });
  assertEquals(stale.status, 400, 'the removed device can\'t refresh its session');
  const blocked = await fn('sync-listening', tablet.access_token, {
    device_id: anaTablet,
    sessions: [listen('tablet-1', 30)],
  });
  assert(blocked.status === 403 || blocked.status === 401, `the removed device can't sync (${blocked.status})`);
  const back = await fn('register-device', ana.access_token, {
    device_id: anaTablet,
    device_name: 'Ana\'s tablet',
    platform: 'web',
  });
  assertEquals(back.status, 403, 'a removed device can\'t quietly come back');
});

Deno.test('password recovery sends a reset email', async () => {
  const res = await call('/auth/v1/recover', {
    method: 'POST',
    body: JSON.stringify({ email: ben.user.email }),
  });
  assertEquals(res.status, 200);
  const link = await confirmationLink(ben.user.email, /reset/i);
  assert(link.includes('type=recovery'));
});

Deno.test('data export holds only your own records', async () => {
  const res = await fn('export-data', ana.access_token, {});
  assertEquals(res.status, 200);
  assertEquals(res.body.account.id, ana.user.id);
  assertEquals(res.body.profile.id, ana.user.id);
  assertEquals(res.body.listening_records.length, 1);
  assert(res.body.devices.every((d: any) => d.device_id !== benPhone));
  assert(!JSON.stringify(res.body).includes(ben.user.id), 'nothing of Ben\'s is included');
});

Deno.test('account deletion needs a recent sign-in and removes everything', async () => {
  // A refreshed session isn't a recent sign-in when the original was long
  // ago; here the sign-in is fresh, so the request goes through.
  const fresh = (await signIn(ana.user.email)).session!;
  const missing = await fn('delete-account', fresh.access_token, { confirm: 'yes' });
  assertEquals(missing.status, 400);

  const deleted = await fn('delete-account', fresh.access_token, { confirm: 'delete my account' });
  assertEquals(deleted.status, 200, JSON.stringify(deleted.body));

  assertEquals((await signIn(ana.user.email)).status, 400, 'the account can no longer sign in');
  assertEquals(await serverCount('profiles', `id=eq.${ana.user.id}`), 0);
  assertEquals(await serverCount('listening_session_submissions', `user_id=eq.${ana.user.id}`), 0);
  assertEquals(await serverCount('registered_devices', `user_id=eq.${ana.user.id}`), 0);
  const afterwards = await fn('sync-listening', fresh.access_token, {
    device_id: anaPhone,
    sessions: [listen('e2e-2', 1)],
  });
  assertEquals(afterwards.status, 401, 'old tokens stop working');
  assertEquals(await serverCount('profiles', `id=eq.${ben.user.id}`), 1, 'Ben\'s account is untouched');
});

Deno.test('signing out ends the session', async () => {
  const out = await call('/auth/v1/logout', { method: 'POST', token: ben.access_token });
  assertEquals(out.status, 204);
  const refresh = await call('/auth/v1/token?grant_type=refresh_token', {
    method: 'POST',
    body: JSON.stringify({ refresh_token: ben.refresh_token }),
  });
  assertEquals(refresh.status, 400);
});
