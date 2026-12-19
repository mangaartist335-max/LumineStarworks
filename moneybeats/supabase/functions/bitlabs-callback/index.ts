// GET /functions/v1/bitlabs-callback   (called by BitLabs, not by the apps)
//
// Records a partner conversion from a signed server-to-server callback.
// Switched off until the partner is enabled (database switch + partner
// config) and BITLABS_APP_SECRET and BITLABS_CALLBACK_URL are set. In
// Phase 5 conversions create no listener rewards; they're kept for
// reconciliation with the provider's settlements.
//
// BITLABS_CALLBACK_URL is the public URL BitLabs calls (without query), e.g.
// https://<project>.supabase.co/functions/v1/bitlabs-callback . The hash is
// checked against that URL plus the query string as received.

import { runtimeSettings } from '../_shared/commerce.ts';
import { HttpError, log, serveCallback } from '../_shared/http.ts';
import { parseBitlabsCallback, verifyBitlabsHash } from '../_shared/partners.ts';
import { readEnv, serviceRpc } from '../_shared/supabase.ts';

serveCallback('bitlabs-callback', ['GET'], async (req) => {
  const env = readEnv();
  const settings = await runtimeSettings(env);
  const secret = Deno.env.get('BITLABS_APP_SECRET') ?? '';
  const publicBase = (Deno.env.get('BITLABS_CALLBACK_URL') ?? '').replace(/\/+$/, '');
  if (!settings.partner_bitlabs || secret.length < 16 || !publicBase.startsWith('https://')) {
    throw new HttpError(503, 'partner_disabled', 'This partner integration is not active.');
  }

  const url = new URL(req.url);
  if (url.search.length > 2048) throw new HttpError(414, 'too_long', 'The callback is too long.');
  if (!await verifyBitlabsHash(publicBase, url.search, secret)) {
    log({ fn: 'bitlabs-callback', event: 'invalid_signature' });
    throw new HttpError(401, 'invalid_signature', 'The callback signature does not match.');
  }

  const callback = parseBitlabsCallback(url.searchParams);
  const result = await serviceRpc<{ result: string }>(env, 'record_partner_conversion', {
    p_provider: 'bitlabs',
    p_partner_uid: callback.partnerUid,
    p_transaction_id: callback.transactionId,
    p_type: callback.type,
    p_revenue_minor: callback.revenueMinor,
    p_currency: 'USD',
    p_activity: callback.activity,
  });
  log({ fn: 'bitlabs-callback', result: result.result, type: callback.type });
  const status = result.result === 'disabled' ? 503 : result.result === 'unknown_user' ? 404 : 200;
  return new Response(JSON.stringify({ result: result.result }), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
});
