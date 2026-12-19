// POST /functions/v1/register-device
// Body: { device_id, device_name, platform }
//
// Registers this app install for the signed-in user, or refreshes it. The
// device id is a random id the app made, never a hardware identifier. A
// device the user removed can't add itself back under the same id.

import { requireUser } from '../_shared/auth.ts';
import { HttpError, json, readJson, serve } from '../_shared/http.ts';
import { enforceRateLimit, LIMITS } from '../_shared/limits.ts';
import { readEnv, serviceRpc } from '../_shared/supabase.ts';
import { validateDeviceRegistration } from '../_shared/validation.ts';

serve('register-device', async (req) => {
  const env = readEnv();
  const user = await requireUser(req, env);
  await enforceRateLimit(env, user.id, LIMITS.registerDevice);
  const device = validateDeviceRegistration(await readJson(req, 4 * 1024));

  const result = await serviceRpc<{ status: string; new?: boolean }>(env, 'register_device', {
    p_user_id: user.id,
    p_device_id: device.deviceId,
    p_device_name: device.deviceName,
    p_platform: device.platform,
    p_auth_session_id: typeof user.claims.session_id === 'string' ? user.claims.session_id : null,
  });

  if (result.status === 'revoked') {
    throw new HttpError(403, 'device_revoked', 'This device was removed from your account.');
  }
  if (result.status === 'limit_reached') {
    throw new HttpError(409, 'device_limit', 'You have 20 devices connected. Remove one to add this device.');
  }
  return json({ status: 'active', new: result.new === true });
});
