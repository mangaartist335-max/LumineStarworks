// POST /functions/v1/commercial-maintenance   (server only)
//
// Runs the time-based commercial housekeeping (expired reservations,
// scheduled starts, campaign end dates, stale checkouts). pg_cron already
// runs it every five minutes where available; this endpoint is for
// projects that schedule it externally. Requires the service key.

import { requireServiceKey } from '../_shared/auth.ts';
import { json, serve } from '../_shared/http.ts';
import { readEnv, serviceRpc } from '../_shared/supabase.ts';

serve('commercial-maintenance', async (req) => {
  const env = readEnv();
  requireServiceKey(req, env);
  return json(await serviceRpc(env, 'run_commercial_maintenance', {}));
});
