// POST /functions/v1/business-checkout
// Body: { campaign_id }
//
// Starts (or resumes) payment for an approved campaign: the database creates
// the order with the server-computed price, then this function opens a
// Stripe Checkout session for exactly that amount. Payment only counts once
// Stripe's signed webhook confirms it (stripe-webhook). Owners and managers
// of an approved business only.

import { requireUser } from '../_shared/auth.ts';
import { businessSiteUrl, databaseFailure, readUuid, runtimeSettings } from '../_shared/commerce.ts';
import { HttpError, json, log, logTag, readJson, serve } from '../_shared/http.ts';
import { enforceRateLimit, LIMITS } from '../_shared/limits.ts';
import { readStripeConfig, StripeApiError, stripeRequest, type CheckoutSession } from '../_shared/stripe.ts';
import { readEnv, serviceRpc } from '../_shared/supabase.ts';

interface Order {
  order_id: string;
  campaign_id: string;
  organization_id: string;
  gross_amount_minor: number;
  currency: string;
  checkout_url: string | null;
  checkout_expires_at: string | null;
  reused: boolean;
  campaign_name?: string;
  organization_name?: string;
}

serve('business-checkout', async (req) => {
  const env = readEnv();
  const user = await requireUser(req, env);
  await enforceRateLimit(env, user.id, LIMITS.businessCheckout);
  const campaignId = readUuid(await readJson(req, 4 * 1024), 'campaign_id');

  const settings = await runtimeSettings(env);
  const stripe = readStripeConfig(settings);
  const site = businessSiteUrl(settings.environment, Deno.env.get('BUSINESS_SITE_URL'));

  let order: Order;
  try {
    order = await serviceRpc<Order>(env, 'create_campaign_order', {
      p_user: user.id,
      p_campaign: campaignId,
      p_provider: 'stripe',
      p_livemode: stripe.livemode,
    });
  } catch (error) {
    throw databaseFailure(error, 'Checkout could not be started.');
  }

  if (order.reused && order.checkout_url && order.checkout_expires_at
    && Date.parse(order.checkout_expires_at) > Date.now() + 60_000) {
    return json({ order_id: order.order_id, checkout_url: order.checkout_url, reused: true });
  }

  try {
    let customer = await serviceRpc<string | null>(env, 'get_billing_customer', {
      p_org: order.organization_id,
      p_provider: 'stripe',
      p_livemode: stripe.livemode,
    });
    if (!customer) {
      const created = await stripeRequest<{ id: string }>(stripe, 'POST', '/v1/customers', {
        name: order.organization_name ?? 'MoneyBeats Business customer',
        metadata: { organization_id: order.organization_id },
      }, `customer-${order.organization_id}-${stripe.livemode ? 'live' : 'test'}`);
      customer = created.id;
      await serviceRpc(env, 'set_billing_customer', {
        p_org: order.organization_id,
        p_provider: 'stripe',
        p_livemode: stripe.livemode,
        p_customer: customer,
      });
    }

    const metadata = {
      order_id: order.order_id,
      campaign_id: order.campaign_id,
      organization_id: order.organization_id,
    };
    const session = await stripeRequest<CheckoutSession>(stripe, 'POST', '/v1/checkout/sessions', {
      mode: 'payment',
      customer,
      client_reference_id: order.order_id,
      line_items: [{
        quantity: 1,
        price_data: {
          currency: order.currency.toLowerCase(),
          unit_amount: order.gross_amount_minor,
          product_data: {
            name: `MoneyBeats campaign: ${order.campaign_name ?? 'campaign services'}`.slice(0, 120),
            description: 'Commercial campaign services, including the listener reward budget for accepted completions.',
          },
        },
      }],
      metadata,
      payment_intent_data: { metadata, description: `MoneyBeats campaign order ${order.order_id}` },
      success_url: `${site}/campaigns/${order.campaign_id}?checkout=success`,
      cancel_url: `${site}/campaigns/${order.campaign_id}?checkout=cancelled`,
      expires_at: Math.floor(Date.now() / 1000) + 2 * 3600,
    }, `checkout-${order.order_id}`);

    await serviceRpc(env, 'attach_checkout_session', {
      p_order: order.order_id,
      p_session_id: session.id,
      p_url: session.url,
      p_expires_at: new Date(session.expires_at * 1000).toISOString(),
    });
    log({ fn: 'business-checkout', user: await logTag(user.id), event: 'session_created' });
    return json({ order_id: order.order_id, checkout_url: session.url, reused: false });
  } catch (error) {
    if (error instanceof StripeApiError) {
      log({ fn: 'business-checkout', event: 'stripe_error', status: error.status, code: error.code });
      throw new HttpError(502, 'payment_provider_error', 'The payment provider couldn\'t start checkout. Please try again.');
    }
    throw error instanceof HttpError ? error : databaseFailure(error);
  }
});
