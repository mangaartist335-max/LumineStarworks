// POST /functions/v1/campaign-submit
// Body: { participation_id, device_id?, session?, feedback? }
//
// Submits a listener's campaign activity: the listening summary (same shape
// as sync-listening, untrusted) and any feedback answers. The database
// stores the summary, runs the listening assessment and the campaign's own
// rules, and records the decision. An accepted completion becomes a reward
// commitment record; nothing here creates a wallet balance or a payout.

import { requireUser } from '../_shared/auth.ts';
import { databaseFailure, validateSubmission } from '../_shared/commerce.ts';
import { json, log, logTag, readJson, serve } from '../_shared/http.ts';
import { enforceRateLimit, LIMITS } from '../_shared/limits.ts';
import { readEnv, serviceRpc } from '../_shared/supabase.ts';

serve('campaign-submit', async (req) => {
  const env = readEnv();
  const user = await requireUser(req, env);
  await enforceRateLimit(env, user.id, LIMITS.campaignSubmit);
  const submission = validateSubmission(await readJson(req, 32 * 1024));

  let result: { result: string };
  try {
    result = await serviceRpc(env, 'submit_campaign_activity', {
      p_user: user.id,
      p_participation: submission.participationId,
      p_device: submission.deviceId,
      p_session: submission.session,
      p_feedback: submission.feedback,
    });
  } catch (error) {
    throw databaseFailure(error, 'The activity could not be submitted.');
  }
  log({ fn: 'campaign-submit', user: await logTag(user.id), result: result.result });
  return json(result);
});
