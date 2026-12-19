// POST /functions/v1/sync-listening
// Body: { device_id, sessions: [listening summary, ...] } (up to 50)
//
// Stores the signed-in user's listening summaries for one of their devices
// and returns an acknowledgement per session: "stored" (with the server's
// assessment), "duplicate" (already received; safe to retry) or "cleared"
// (the user deleted that history). Nothing here creates rewards.

import { requireUser } from '../_shared/auth.ts';
import { HttpError, json, log, logTag, readJson, serve } from '../_shared/http.ts';
import { enforceRateLimit, LIMITS } from '../_shared/limits.ts';
import { DatabaseError, readEnv, serviceRpc } from '../_shared/supabase.ts';
import { validateListeningBatch } from '../_shared/validation.ts';

serve('sync-listening', async (req) => {
  const env = readEnv();
  const user = await requireUser(req, env);
  await enforceRateLimit(env, user.id, LIMITS.syncListening);
  const batch = validateListeningBatch(await readJson(req, 128 * 1024));

  let results: unknown[];
  try {
    results = await serviceRpc<unknown[]>(env, 'ingest_listening_batch', {
      p_user_id: user.id,
      p_device_id: batch.deviceId,
      p_items: batch.sessions,
    });
  } catch (error) {
    if (error instanceof DatabaseError) {
      switch (error.message) {
        case 'device_revoked':
          throw new HttpError(403, 'device_revoked', 'This device was removed from your account.');
        case 'device_not_registered':
          throw new HttpError(409, 'device_not_registered', 'Register this device before syncing.');
        case 'sync_disabled':
          throw new HttpError(409, 'sync_disabled', 'Cloud sync for listening history is switched off.');
      }
      throw new HttpError(400, 'invalid_request', 'The listening records could not be stored.');
    }
    throw error;
  }

  log({ fn: 'sync-listening', user: await logTag(user.id), items: batch.sessions.length });
  return json({ results, received_at: new Date().toISOString() });
});
