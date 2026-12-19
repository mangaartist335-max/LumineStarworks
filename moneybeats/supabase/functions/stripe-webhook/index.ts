// POST /functions/v1/stripe-webhook   (called by Stripe, not by the apps)
//
// Authenticates Stripe by its signature over the raw body (no user JWT
// applies here), refuses events from the wrong mode, re-checks checkout
// events with Stripe's API, and hands each event to the database, which
// records it once and applies it in a single transaction. Duplicate and
// out-of-order deliveries are safe. Database or provider failures return
// 5xx so Stripe retries later.

import { runtimeSettings } from '../_shared/commerce.ts';
import { HttpError, log, readRaw, serveCallback } from '../_shared/http.ts';
import {
  confirmCheckoutSession,
  HANDLED_EVENTS,
  normaliseEvent,
  readStripeConfig,
  StripeApiError,
  verifyStripeWebhook,
} from '../_shared/stripe.ts';
import { DatabaseError, readEnv, serviceRpc } from '../_shared/supabase.ts';

const ok = (body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status: 200, headers: { 'Content-Type': 'application/json' } });

serveCallback('stripe-webhook', ['POST'], async (req) => {
  const secret = Deno.env.get('STRIPE_WEBHOOK_SECRET') ?? '';
  if (!/^whsec_[A-Za-z0-9+/=_-]{8,}$/.test(secret)) {
    throw new HttpError(503, 'not_configured', 'Webhooks are not set up yet.');
  }
  const raw = await readRaw(req, 256 * 1024);
  const event = await verifyStripeWebhook(raw, req.headers.get('stripe-signature'), secret);

  if (!HANDLED_EVENTS.has(event.type)) {
    return ok({ received: true, result: 'ignored' });
  }

  const env = readEnv();
  const settings = await runtimeSettings(env);
  if (event.livemode !== settings.stripe_live_mode) {
    log({ fn: 'stripe-webhook', event: 'mode_mismatch', type: event.type });
    return ok({ received: true, result: 'wrong_mode' });
  }

  let normalised = normaliseEvent(event);

  // Never trust the event body alone for money: confirm checkout results
  // with Stripe's API (this also fetches the settlement date and fee).
  if (event.type.startsWith('checkout.session.') && normalised.checkout_session_id) {
    try {
      const stripe = readStripeConfig(settings);
      const confirmed = await confirmCheckoutSession(stripe, normalised.checkout_session_id);
      if (confirmed.livemode !== event.livemode) {
        return ok({ received: true, result: 'wrong_mode' });
      }
      normalised = { ...normalised, ...confirmed, livemode: event.livemode };
    } catch (error) {
      if (error instanceof StripeApiError && error.status === 404) {
        log({ fn: 'stripe-webhook', event: 'session_not_found', type: event.type });
        return ok({ received: true, result: 'unconfirmed' });
      }
      log({ fn: 'stripe-webhook', event: 'confirm_failed', type: event.type });
      throw new HttpError(503, 'confirmation_unavailable', 'Payment confirmation is unavailable; retry later.');
    }
  }

  try {
    const result = await serviceRpc<{ result: string }>(env, 'process_payment_event', {
      p_provider: 'stripe',
      p_event: normalised,
    });
    log({ fn: 'stripe-webhook', type: event.type, result: result.result });
    return ok({ received: true, result: result.result });
  } catch (error) {
    if (error instanceof DatabaseError && error.message === 'invalid_event') {
      return new Response(JSON.stringify({ error: { code: 'invalid_event' } }), { status: 400 });
    }
    throw error;
  }
});
