// POST /functions/v1/assess-listening      (server only)
// Body: { limit?: number }
//
// Re-runs the listening assessment for stored records that were assessed
// under an older policy version. Only callable with the project's service
// key; signed-in users get 403 whatever their account says about them.

import { requireServiceKey } from '../_shared/auth.ts';
import { json, readJson, serve } from '../_shared/http.ts';
import { readEnv, serviceRpc } from '../_shared/supabase.ts';
import { validateReassessRequest } from '../_shared/validation.ts';

serve('assess-listening', async (req) => {
  const env = readEnv();
  requireServiceKey(req, env);
  const limit = validateReassessRequest(await readJson(req, 1024));
  const reassessed = await serviceRpc<number>(env, 'reassess_listening_submissions', { p_limit: limit });
  return json({ reassessed });
});
