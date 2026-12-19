// POST /functions/v1/revoke-device
// Body: { device_id }
//
// Removes one of the signed-in user's devices: its syncing is refused from
// now on and its Auth session is ended on the server (so its refresh token
// stops working). An access token that device already holds stays valid
// for reading the user's own data until it expires.

import { requireUser } from '../_shared/auth.ts';
import { HttpError, json, readJson, serve } from '../_shared/http.ts';
import { enforceRateLimit, LIMITS } from '../_shared/limits.ts';
import { readEnv, serviceRpc } from '../_shared/supabase.ts';
import { validateDeviceId } from '../_shared/validation.ts';

serve('revoke-device', async (req) => {
  const env = readEnv();
  const user = await requireUser(req, env);
  await enforceRateLimit(env, user.id, LIMITS.revokeDevice);
  const deviceId = validateDeviceId(await readJson(req, 2 * 1024));

  // The user id comes from the verified token, so a person can only ever
  // reach their own devices.
  const result = await serviceRpc<{ status: string; session_ended?: boolean }>(env, 'revoke_device', {
    p_user_id: user.id,
    p_device_id: deviceId,
  });
  if (result.status === 'not_found') {
    throw new HttpError(404, 'device_not_found', 'That device isn\'t connected to your account.');
  }
  return json({ status: 'revoked', session_ended: result.session_ended === true });
});
