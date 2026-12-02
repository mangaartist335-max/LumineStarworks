// POST /functions/v1/delete-account
// Body: { confirm: "delete my account" }
//
// Permanently deletes the signed-in user's MoneyBeats account: profile
// pictures first, then the Auth user, which removes every cloud record
// through foreign keys. Needs a recent sign-in (the app asks for the
// password again right before calling this). Music files on devices are
// never touched by the server; the app asks the person what to do with them.

import { recentlyAuthenticated, requireUser } from '../_shared/auth.ts';
import { HttpError, json, log, logTag, readJson, serve } from '../_shared/http.ts';
import { enforceRateLimit, LIMITS } from '../_shared/limits.ts';
import { deleteAuthUser, listStorage, readEnv, removeStorage } from '../_shared/supabase.ts';
import { validateDeleteRequest } from '../_shared/validation.ts';

/** How recent the sign-in must be, in seconds. */
const REAUTH_WINDOW_SECONDS = 10 * 60;

serve('delete-account', async (req) => {
  const env = readEnv();
  const user = await requireUser(req, env);
  await enforceRateLimit(env, user.id, LIMITS.deleteAccount);
  validateDeleteRequest(await readJson(req, 1024));

  if (!recentlyAuthenticated(user.claims, REAUTH_WINDOW_SECONDS)) {
    throw new HttpError(401, 'reauthentication_required', 'Please confirm your password to delete your account.');
  }

  const tag = await logTag(user.id);
  const files = await listStorage(env, 'avatars', user.id);
  await removeStorage(env, 'avatars', files);
  await deleteAuthUser(env, user.id);
  log({ fn: 'delete-account', user: tag, event: 'account_deleted', files: files.length });
  return json({ status: 'deleted' });
});
