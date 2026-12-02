// Unit tests for the shared Edge Function code. No network needed:
//   deno test supabase/functions/tests/shared_test.ts

import { assert, assertEquals, assertRejects, assertThrows } from 'jsr:@std/assert@1';
import { decodeClaims, recentlyAuthenticated, requireServiceKey, requireUser, safeEqual } from '../_shared/auth.ts';
import { HttpError, readJson } from '../_shared/http.ts';
import { looksLikeJwt, readEnv, serviceHeaders, type SupabaseEnv } from '../_shared/supabase.ts';
import {
  DELETE_CONFIRMATION,
  validateDeleteRequest,
  validateDeviceRegistration,
  validateListeningBatch,
} from '../_shared/validation.ts';

const env: SupabaseEnv = {
  url: 'http://example.test',
  publicKey: 'sb_publishable_test',
  serviceKey: 'sb_secret_server_only',
};

function jwt(payload: Record<string, unknown>): string {
  const b64 = (o: unknown) => btoa(JSON.stringify(o)).replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');
  return `${b64({ alg: 'ES256', typ: 'JWT' })}.${b64(payload)}.signature`;
}

function session(overrides: Record<string, unknown> = {}) {
  return {
    local_session_id: 'abc-123',
    track_fingerprint: 'a'.repeat(64),
    started_at: '2026-11-29T10:00:00Z',
    ended_at: '2026-11-29T10:03:00Z',
    elapsed_playback_ms: 180000,
    media_duration_ms: 180000,
    unique_content_played_ms: 180000,
    completion_percentage: 100,
    session_status: 'completed',
    reached_end: true,
    speed_min: 1,
    speed_max: 1,
    client_flags: [],
    origin: 'signed_in',
    policy_version: 1,
    ...overrides,
  };
}

const DEVICE = '0b9c1f2e-3d4a-4b5c-8d6e-7f8091a2b3c4';

Deno.test('a well-formed listening batch is accepted and rebuilt cleanly', () => {
  const batch = validateListeningBatch({
    device_id: DEVICE.toUpperCase(),
    sessions: [session({ unexpected: 'dropped', completion_percentage: 99.999 })],
  });
  assertEquals(batch.deviceId, DEVICE);
  assertEquals(batch.sessions.length, 1);
  assertEquals((batch.sessions[0] as unknown as Record<string, unknown>).unexpected, undefined);
  assertEquals(batch.sessions[0].completion_percentage, 100);
  assertEquals(batch.sessions[0].started_at, '2026-11-29T10:00:00.000Z');
});

Deno.test('listening batches with bad structure are refused with field details', () => {
  const error = assertThrows(
    () =>
      validateListeningBatch({
        device_id: 'not-a-uuid',
        sessions: [
          session({ elapsed_playback_ms: -5 }),
          session({ local_session_id: 'abc-123' }),
          session({ local_session_id: 'x', session_status: 'paid', origin: 'admin' }),
          session({ local_session_id: 'y', track_fingerprint: '/home/me/music/song.mp3' }),
        ],
      }),
    HttpError,
  );
  assertEquals(error.status, 400);
  const paths = (error.details as { path: string }[]).map((i) => i.path);
  assert(paths.includes('device_id'));
  assert(paths.includes('sessions[0].elapsed_playback_ms'));
  assert(paths.includes('sessions[1].local_session_id'), 'duplicates in one batch are caught');
  assert(paths.includes('sessions[2].session_status'));
  assert(paths.includes('sessions[2].origin'));
  assert(paths.includes('sessions[3].track_fingerprint'), 'file paths are never accepted');
});

Deno.test('batch size is bounded', () => {
  const many = Array.from({ length: 51 }, (_, i) => session({ local_session_id: `s-${i}` }));
  assertThrows(() => validateListeningBatch({ device_id: DEVICE, sessions: many }), HttpError);
  assertThrows(() => validateListeningBatch({ device_id: DEVICE, sessions: [] }), HttpError);
});

Deno.test('device registration validates name and platform', () => {
  const ok = validateDeviceRegistration({ device_id: DEVICE, device_name: '  Pixel 8  ', platform: 'android' });
  assertEquals(ok.deviceName, 'Pixel 8');
  assertThrows(
    () => validateDeviceRegistration({ device_id: DEVICE, device_name: 'Bad\u0007name', platform: 'android' }),
    HttpError,
  );
  assertThrows(
    () => validateDeviceRegistration({ device_id: DEVICE, device_name: 'Phone', platform: 'toaster' }),
    HttpError,
  );
});

Deno.test('account deletion needs the exact confirmation phrase', () => {
  validateDeleteRequest({ confirm: DELETE_CONFIRMATION });
  assertThrows(() => validateDeleteRequest({ confirm: true }), HttpError);
  assertThrows(() => validateDeleteRequest({}), HttpError);
});

Deno.test('a recent sign-in is required, and refreshes do not count', () => {
  const now = 1_800_000_000;
  assert(recentlyAuthenticated({ amr: [{ method: 'password', timestamp: now - 60 }] }, 600, now));
  assert(!recentlyAuthenticated({ amr: [{ method: 'password', timestamp: now - 3600 }] }, 600, now));
  assert(!recentlyAuthenticated({ iat: now }, 600, now), 'a freshly refreshed token alone is not enough');
  assert(!recentlyAuthenticated({ amr: [{ method: 'password', timestamp: now + 3600 }] }, 600, now));
});

Deno.test('requireUser refuses missing, public-key and mismatched tokens', async () => {
  const lookup = (_: SupabaseEnv, token: string) =>
    Promise.resolve({
      id: decodeClaims(token)?.sub === 'user-1' ? 'user-1' : 'someone-else',
      email: 'ana@example.test',
      email_confirmed_at: '2026-11-29T10:00:00Z',
      created_at: '2026-11-01T10:00:00Z',
      last_sign_in_at: null,
    });
  const req = (auth?: string) =>
    new Request('http://x', { method: 'POST', headers: auth ? { Authorization: auth } : {} });

  await assertRejects(() => requireUser(req(), env, lookup), HttpError);
  await assertRejects(() => requireUser(req(`Bearer ${jwt({ role: 'anon' })}`), env, lookup), HttpError);
  await assertRejects(() => requireUser(req(`Bearer ${jwt({ role: 'service_role' })}`), env, lookup), HttpError);
  await assertRejects(
    () => requireUser(req(`Bearer ${jwt({ role: 'authenticated', sub: 'user-2' })}`), env, lookup),
    HttpError,
    'Sign in',
  );
  const user = await requireUser(req(`Bearer ${jwt({ role: 'authenticated', sub: 'user-1' })}`), env, lookup);
  assertEquals(user.id, 'user-1');
});

Deno.test('admin endpoints need the exact service key', () => {
  const req = (headers: Record<string, string>) => new Request('http://x', { method: 'POST', headers });
  requireServiceKey(req({ Authorization: `Bearer ${env.serviceKey}` }), env);
  requireServiceKey(req({ apikey: env.serviceKey }), env);
  assertThrows(() => requireServiceKey(req({}), env), HttpError);
  assertThrows(() => requireServiceKey(req({ Authorization: `Bearer ${env.publicKey}` }), env), HttpError);
  assertThrows(
    () =>
      requireServiceKey(
        req({ Authorization: `Bearer ${jwt({ role: 'authenticated', app_metadata: { admin: true } })}` }),
        env,
      ),
    HttpError,
  );
  assert(safeEqual('abc', 'abc') && !safeEqual('abc', 'abd') && !safeEqual('abc', 'abcd'));
});

Deno.test('request bodies are size-limited and must be JSON', async () => {
  const big = new Request('http://x', { method: 'POST', body: 'x'.repeat(2000) });
  const error = await assertRejects(() => readJson(big, 1000), HttpError);
  assertEquals(error.status, 413);
  await assertRejects(() => readJson(new Request('http://x', { method: 'POST', body: '{nope' }), 1000), HttpError);
  assertEquals(await readJson(new Request('http://x', { method: 'POST', body: '{"a":1}' }), 1000), { a: 1 });
});

Deno.test('secret keys are only sent in the right headers', () => {
  assertEquals(serviceHeaders(env), { apikey: env.serviceKey });
  const legacy = { ...env, serviceKey: jwt({ role: 'service_role' }) };
  assert(looksLikeJwt(legacy.serviceKey));
  assertEquals(serviceHeaders(legacy).Authorization, `Bearer ${legacy.serviceKey}`);
  assertThrows(() => readEnv(() => undefined), HttpError);
});
