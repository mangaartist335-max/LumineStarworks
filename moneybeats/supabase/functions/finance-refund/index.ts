// POST /functions/v1/finance-refund
// Body: { order_id, amount_minor, reason }
//
// Finance staff refund (part of) a campaign payment. The database checks the
// caller's staff role and second factor, records the request and limits the
// amount; for Stripe orders this function then asks Stripe for the refund,
// using the request id as the idempotency key. The refund only counts once
// Stripe's charge.refunded webhook arrives.

import { requireUser } from '../_shared/auth.ts';
import { databaseFailure, runtimeSettings, userRpc, validateRefundRequest } from '../_shared/commerce.ts';
import { HttpError, json, log, readJson, serve } from '../_shared/http.ts';
import { enforceRateLimit, LIMITS } from '../_shared/limits.ts';
import { readStripeConfig, StripeApiError, stripeRequest } from '../_shared/stripe.ts';
import { readEnv, serviceRpc } from '../_shared/supabase.ts';

interface RefundAuthorisation {
  refund_request_id: string;
  provider: 'stripe' | 'sandbox';
  livemode?: boolean;
  payment_intent?: string | null;
  amount_minor?: number;
  status: string;
}

serve('finance-refund', async (req) => {
  const env = readEnv();
  const user = await requireUser(req, env);
  await enforceRateLimit(env, user.id, LIMITS.financeRefund);
  const request = validateRefundRequest(await readJson(req, 4 * 1024));

  let auth: RefundAuthorisation;
  try {
    auth = await userRpc<RefundAuthorisation>(env, user.token, 'admin_request_refund', {
      p_order: request.orderId,
      p_amount_minor: request.amountMinor,
      p_reason: request.reason,
    });
  } catch (error) {
    throw databaseFailure(error, 'The refund could not be requested.');
  }

  if (auth.provider !== 'stripe') {
    return json({ refund_request_id: auth.refund_request_id, status: auth.status });
  }
  if (!auth.payment_intent) {
    await serviceRpc(env, 'mark_refund_request', {
      p_request: auth.refund_request_id, p_provider_refund_id: null, p_failure: 'no_payment_intent',
    });
    throw new HttpError(409, 'not_refundable', 'This order has no completed payment to refund.');
  }

  const stripe = readStripeConfig(await runtimeSettings(env));
  try {
    const refund = await stripeRequest<{ id: string; status: string }>(stripe, 'POST', '/v1/refunds', {
      payment_intent: auth.payment_intent,
      amount: auth.amount_minor,
      metadata: { refund_request_id: auth.refund_request_id, order_id: request.orderId },
    }, `refund-${auth.refund_request_id}`);
    await serviceRpc(env, 'mark_refund_request', {
      p_request: auth.refund_request_id, p_provider_refund_id: refund.id, p_failure: null,
    });
    log({ fn: 'finance-refund', event: 'refund_submitted' });
    return json({ refund_request_id: auth.refund_request_id, status: 'submitted', provider_status: refund.status });
  } catch (error) {
    if (error instanceof StripeApiError) {
      await serviceRpc(env, 'mark_refund_request', {
        p_request: auth.refund_request_id, p_provider_refund_id: null, p_failure: error.code ?? `http_${error.status}`,
      });
      throw new HttpError(502, 'payment_provider_error', 'The payment provider refused the refund.');
    }
    throw error;
  }
});
