// Phase 5 end-to-end tests against the LOCAL stack (never a hosted project):
// business onboarding, Stripe checkout (against a local stand-in for the
// Stripe API), signed webhooks, funding verification, refunds, sandbox
// campaigns, concurrent joins, submissions, campaign audio, BitLabs
// callbacks and maintenance.
//
//   cd moneybeats && ./tool/backend_test.sh
//
// The functions must be served with the test settings the script writes
// (fake Stripe and BitLabs values, local only). Needs MB_SUPABASE_URL,
// MB_PUBLISHABLE_KEY, MB_SERVICE_KEY, MB_DB_URL, MB_STRIPE_WEBHOOK_SECRET,
// MB_BITLABS_SECRET, MB_BITLABS_CALLBACK_URL and MB_FAKE_STRIPE_PORT.

import { assert, assertEquals, assertMatch } from 'jsr:@std/assert@1';

const URL_ = Deno.env.get('MB_SUPABASE_URL') ?? 'http://127.0.0.1:54321';
const PUBLIC_KEY = Deno.env.get('MB_PUBLISHABLE_KEY') ?? '';
const SERVICE_KEY = Deno.env.get('MB_SERVICE_KEY') ?? '';
const DB_URL = Deno.env.get('MB_DB_URL') ?? 'postgresql://postgres:postgres@127.0.0.1:54322/postgres';
const WEBHOOK_SECRET = Deno.env.get('MB_STRIPE_WEBHOOK_SECRET') ?? 'whsec_moneybeats_local_tests_only';
const BITLABS_SECRET = Deno.env.get('MB_BITLABS_SECRET') ?? 'bitlabs-local-test-secret-value';
const BITLABS_URL = Deno.env.get('MB_BITLABS_CALLBACK_URL') ?? 'https://moneybeats.local/functions/v1/bitlabs-callback';
const FAKE_STRIPE_PORT = Number(Deno.env.get('MB_FAKE_STRIPE_PORT') ?? '54399');

if (!/^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(URL_) || !/@(127\.0\.0\.1|localhost):/.test(DB_URL)) {
  throw new Error('These tests only run against a local stack.');
}

const run = crypto.randomUUID().slice(0, 8);
const password = 'Listen2Music!';
const enc = new TextEncoder();

// ----------------------------------------------------------------- helpers

async function call(path: string, init: RequestInit & { token?: string; key?: string } = {}) {
  const headers = new Headers(init.headers);
  headers.set('apikey', init.key ?? PUBLIC_KEY);
  if (init.token) headers.set('Authorization', `Bearer ${init.token}`);
  if (init.body && !headers.has('Content-Type')) headers.set('Content-Type', 'application/json');
  const res = await fetch(`${URL_}${path}`, { ...init, headers });
  const text = await res.text();
  let body: any = text;
  try {
    body = text ? JSON.parse(text) : null;
  } catch {
    // keep text
  }
  return { status: res.status, body };
}

const serviceInit = (init: RequestInit = {}) => ({
  ...init,
  key: SERVICE_KEY,
  token: SERVICE_KEY.split('.').length === 3 ? SERVICE_KEY : undefined,
});
const fn = (name: string, token: string | undefined, body: unknown, key?: string) =>
  call(`/functions/v1/${name}`, { method: 'POST', token, key, body: JSON.stringify(body) });
const rpc = (name: string, token: string, args: Record<string, unknown> = {}) =>
  call(`/rest/v1/rpc/${name}`, { method: 'POST', token, body: JSON.stringify(args) });
const serviceRpc = (name: string, args: Record<string, unknown> = {}) =>
  call(`/rest/v1/rpc/${name}`, serviceInit({ method: 'POST', body: JSON.stringify(args) }));
const serviceSelect = async (table: string, query: string) =>
  (await call(`/rest/v1/${table}?${query}`, serviceInit())).body;

async function sql(statement: string): Promise<string> {
  const out = await new Deno.Command('psql', { args: [DB_URL, '-v', 'ON_ERROR_STOP=1', '-tAc', statement] }).output();
  if (out.code !== 0) throw new Error(new TextDecoder().decode(out.stderr));
  return new TextDecoder().decode(out.stdout).trim();
}

interface Person {
  id: string;
  email: string;
  token: string;
}

async function person(name: string): Promise<Person> {
  const email = `${name}.${run}@example.test`;
  const created = await call('/auth/v1/admin/users', serviceInit({
    method: 'POST',
    body: JSON.stringify({ email, password, email_confirm: true, user_metadata: { username: `${name}_${run}`.slice(0, 24), display_name: name } }),
  }));
  assertEquals(created.status, 200, JSON.stringify(created.body));
  const session = await call('/auth/v1/token?grant_type=password', { method: 'POST', body: JSON.stringify({ email, password }) });
  assertEquals(session.status, 200, JSON.stringify(session.body));
  return { id: created.body.id, email, token: session.body.access_token };
}

function base32(secret: string): Uint8Array {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  let bits = '';
  for (const ch of secret.replace(/=+$/, '').toUpperCase()) bits += alphabet.indexOf(ch).toString(2).padStart(5, '0');
  const bytes = new Uint8Array(Math.floor(bits.length / 8));
  for (let i = 0; i < bytes.length; i++) bytes[i] = parseInt(bits.slice(i * 8, i * 8 + 8), 2);
  return bytes;
}

async function totp(secret: string, at = Date.now()): Promise<string> {
  const counter = new DataView(new ArrayBuffer(8));
  counter.setBigUint64(0, BigInt(Math.floor(at / 30000)));
  const key = await crypto.subtle.importKey('raw', base32(secret) as BufferSource, { name: 'HMAC', hash: 'SHA-1' }, false, ['sign']);
  const mac = new Uint8Array(await crypto.subtle.sign('HMAC', key, counter.buffer));
  const offset = mac[19] & 0xf;
  const code = ((mac[offset] & 0x7f) << 24) | (mac[offset + 1] << 16) | (mac[offset + 2] << 8) | mac[offset + 3];
  return String(code % 1_000_000).padStart(6, '0');
}

/** Enrols a TOTP factor and returns an aal2 session (staff tools need it). */
async function withMfa(p: Person): Promise<Person> {
  const enrol = await call('/auth/v1/factors', { method: 'POST', token: p.token, body: JSON.stringify({ factor_type: 'totp', friendly_name: 'tests' }) });
  assertEquals(enrol.status, 200, JSON.stringify(enrol.body));
  const challenge = await call(`/auth/v1/factors/${enrol.body.id}/challenge`, { method: 'POST', token: p.token, body: '{}' });
  const verify = await call(`/auth/v1/factors/${enrol.body.id}/verify`, {
    method: 'POST', token: p.token,
    body: JSON.stringify({ challenge_id: challenge.body.id, code: await totp(enrol.body.totp.secret) }),
  });
  assertEquals(verify.status, 200, JSON.stringify(verify.body));
  return { ...p, token: verify.body.access_token };
}

async function hmacHex(hash: 'SHA-256' | 'SHA-1', secret: string, payload: string): Promise<string> {
  const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash }, false, ['sign']);
  return Array.from(new Uint8Array(await crypto.subtle.sign('HMAC', key, enc.encode(payload))))
    .map((b) => b.toString(16).padStart(2, '0')).join('');
}

async function sendWebhook(event: Record<string, unknown>, opts: { secret?: string; timestamp?: number; tamper?: boolean } = {}) {
  const payload = JSON.stringify(event);
  const timestamp = opts.timestamp ?? Math.floor(Date.now() / 1000);
  const signature = await hmacHex('SHA-256', opts.secret ?? WEBHOOK_SECRET, `${timestamp}.${payload}`);
  const res = await fetch(`${URL_}/functions/v1/stripe-webhook`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Stripe-Signature': `t=${timestamp},v1=${signature}` },
    body: opts.tamper ? payload.replace('"livemode":false', '"livemode":false ') : payload,
  });
  return { status: res.status, body: await res.json().catch(() => null) };
}

async function sha256(bytes: Uint8Array): Promise<string> {
  return Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256', bytes as BufferSource)))
    .map((b) => b.toString(16).padStart(2, '0')).join('');
}

// ------------------------------------------------- a stand-in Stripe API

const stripeCalls: { method: string; path: string; params: URLSearchParams; idempotency: string | null; auth: string | null }[] = [];
const sessions = new Map<string, { amount: number; currency: string; metadata: Record<string, string> }>();
let paidSessions = new Set<string>();

const fakeStripe = Deno.serve({ port: FAKE_STRIPE_PORT, hostname: '0.0.0.0', onListen() {} }, async (req) => {
  const url = new URL(req.url);
  const params = req.method === 'POST' ? new URLSearchParams(await req.text()) : url.searchParams;
  stripeCalls.push({ method: req.method, path: url.pathname, params, idempotency: req.headers.get('idempotency-key'), auth: req.headers.get('authorization') });
  const reply = (body: unknown) => new Response(JSON.stringify(body), { headers: { 'Content-Type': 'application/json' } });
  if (req.method === 'POST' && url.pathname === '/v1/customers') return reply({ id: `cus_${run}` });
  if (req.method === 'POST' && url.pathname === '/v1/checkout/sessions') {
    const id = `cs_test_${run}_${sessions.size + 1}`;
    sessions.set(id, {
      amount: Number(params.get('line_items[0][price_data][unit_amount]')),
      currency: params.get('line_items[0][price_data][currency]') ?? '',
      metadata: { order_id: params.get('metadata[order_id]') ?? '' },
    });
    return reply({ id, url: `https://checkout.stripe.test/c/pay/${id}`, expires_at: Number(params.get('expires_at')),
      payment_status: 'unpaid', status: 'open', amount_total: sessions.get(id)!.amount, currency: sessions.get(id)!.currency,
      livemode: false, metadata: sessions.get(id)!.metadata, payment_intent: null });
  }
  const sessionMatch = /^\/v1\/checkout\/sessions\/([A-Za-z0-9_]+)$/.exec(url.pathname);
  if (req.method === 'GET' && sessionMatch) {
    const s = sessions.get(sessionMatch[1]);
    if (!s) return new Response(JSON.stringify({ error: { code: 'resource_missing' } }), { status: 404 });
    const paid = paidSessions.has(sessionMatch[1]);
    return reply({ id: sessionMatch[1], url: null, expires_at: 0, payment_status: paid ? 'paid' : 'unpaid', status: paid ? 'complete' : 'open',
      amount_total: s.amount, currency: s.currency, livemode: false, metadata: s.metadata,
      payment_intent: paid ? { id: `pi_${sessionMatch[1]}`, latest_charge: { id: `ch_${sessionMatch[1]}`,
        balance_transaction: { available_on: Math.floor(Date.now() / 1000) - 3600, fee: 204 } } } : null });
  }
  if (req.method === 'POST' && url.pathname === '/v1/refunds') return reply({ id: `re_${run}`, status: 'pending' });
  return new Response(JSON.stringify({ error: { code: 'unknown_path' } }), { status: 404 });
});

// --------------------------------------------------------------- the story

Deno.test({
  name: 'Phase 5 commercial flows end to end',
  sanitizeOps: false,
  sanitizeResources: false,
  async fn(t) {
    await sql(`update private.deployment_settings set environment = 'development';
               update private.commercial_flags set enabled = false where flag in ('production_campaigns', 'partner_bitlabs');`);

    const olive = await person('olive');
    let rita = await person('rita');
    let fin = await person('fin');
    const ana = await person('ana');
    await sql(`insert into private.platform_roles (user_id, role) values ('${rita.id}', 'campaign_reviewer'), ('${fin.id}', 'finance_admin');`);
    rita = await withMfa(rita);
    fin = await withMfa(fin);

    let orgId = '';
    let campaignId = '';
    let orderId = '';
    let sessionId = '';

    await t.step('a business registers, builds a campaign and gets it approved', async () => {
      orgId = (await rpc('business_create_organization', olive.token, {
        p_name: `Olive Records ${run}`, p_type: 'record_label', p_country: 'US',
      })).body;
      assertMatch(orgId, /^[0-9a-f-]{36}$/);
      const saved = await rpc('business_save_campaign', olive.token, {
        p_org: orgId, p_campaign: null, p_input: {
          campaign_type: 'sponsored_listening', campaign_name: 'Morning listening study',
          campaign_description: 'Listen to one of your own songs and share how it felt.',
          starts_at: new Date(Date.now() - 60_000).toISOString(), ends_at: new Date(Date.now() + 7 * 86400_000).toISOString(),
          maximum_participants: 3, reward_per_completion_minor: 1000,
          consent: { purpose: 'Understanding how people enjoy their own music.' },
        },
      });
      assertEquals(saved.status, 200, JSON.stringify(saved.body));
      campaignId = saved.body;
      assertEquals((await rpc('business_submit_campaign', olive.token, { p_campaign: campaignId })).body, 'submitted_for_review');

      const aal1 = await person('rita_aal1');
      await sql(`insert into private.platform_roles (user_id, role) values ('${aal1.id}', 'campaign_reviewer');`);
      const noMfa = await rpc('admin_review_campaign', aal1.token, { p_campaign: campaignId, p_decision: 'approve' });
      assertEquals(noMfa.body?.message, 'mfa_required', 'staff without a second factor are refused');

      assertEquals((await rpc('admin_review_campaign', rita.token, { p_campaign: campaignId, p_decision: 'approve' })).body, 'approved');
      assertEquals((await rpc('admin_review_organization', rita.token, { p_org: orgId, p_decision: 'approve' })).body, 'approved');
      const access = (await rpc('my_commercial_access', olive.token)).body;
      assertEquals((await rpc('business_accept_terms', olive.token, { p_org: orgId, p_terms_version: access.current_terms.version })).status, 204);
    });

    await t.step('checkout opens a Stripe session for the server price, once', async () => {
      assertEquals((await fn('business-checkout', undefined, { campaign_id: campaignId })).status, 401);
      assertEquals((await fn('business-checkout', ana.token, { campaign_id: campaignId })).status, 404, 'outsiders can\'t buy it');
      const first = await fn('business-checkout', olive.token, { campaign_id: campaignId });
      assertEquals(first.status, 200, JSON.stringify(first.body));
      assertMatch(first.body.checkout_url, /^https:\/\/checkout\.stripe\.test\//);
      orderId = first.body.order_id;
      const create = stripeCalls.find((c) => c.path === '/v1/checkout/sessions')!;
      assertEquals(create.params.get('line_items[0][price_data][unit_amount]'), '6000', '$60.00 computed by the server');
      assertEquals(create.params.get('line_items[0][price_data][currency]'), 'usd');
      assertEquals(create.params.get('metadata[order_id]'), orderId);
      assertEquals(create.params.get('payment_intent_data[metadata][order_id]'), orderId);
      assertEquals(create.idempotency, `checkout-${orderId}`);
      assertMatch(create.auth ?? '', /^Bearer sk_test_/);
      assertEquals(create.params.get('success_url'), `http://127.0.0.1:3100/campaigns/${campaignId}?checkout=success`);
      sessionId = [...sessions.keys()][0];

      const again = await fn('business-checkout', olive.token, { campaign_id: campaignId });
      assertEquals([again.body.reused, again.body.checkout_url], [true, first.body.checkout_url]);
      assertEquals(stripeCalls.filter((c) => c.path === '/v1/checkout/sessions').length, 1, 'no second session');
    });

    const completed = (id: string, created = Math.floor(Date.now() / 1000)) => ({
      id, object: 'event', type: 'checkout.session.completed', created, livemode: false,
      data: { object: { id: sessionId, object: 'checkout.session', amount_total: 6000, currency: 'usd',
        payment_status: 'paid', metadata: { order_id: orderId }, client_reference_id: orderId } },
    });

    await t.step('webhooks are authenticated by signature and confirmed with the Stripe API', async () => {
      assertEquals((await sendWebhook(completed(`evt_bad_${run}`), { secret: 'whsec_not_the_right_one' })).status, 400);
      assertEquals((await sendWebhook(completed(`evt_tamper_${run}`), { tamper: true })).status, 400);
      assertEquals((await sendWebhook(completed(`evt_old_${run}`), { timestamp: Math.floor(Date.now() / 1000) - 600 })).status, 400);
      assertEquals((await sendWebhook({ ...completed(`evt_live_${run}`), livemode: true })).body.result, 'wrong_mode');
      assertEquals((await sendWebhook({ ...completed(`evt_other_${run}`), type: 'customer.created' })).body.result, 'ignored');

      // The event says "paid" but Stripe's API doesn't agree yet: nothing is recorded as paid.
      const early = await sendWebhook(completed(`evt_early_${run}`));
      assertEquals(early.status, 200);
      assertEquals((await serviceSelect('campaign_orders', `order_id=eq.${orderId}&select=amount_paid_minor`))[0].amount_paid_minor, 0,
        'a webhook body alone never marks an order paid');

      paidSessions.add(sessionId);
      const paid = await sendWebhook(completed(`evt_paid_${run}`));
      assertEquals([paid.status, paid.body.result], [200, 'processed']);
      const order = (await serviceSelect('campaign_orders', `order_id=eq.${orderId}&select=*`))[0];
      assertEquals([order.payment_status, order.amount_paid_minor, order.provider_fee_minor], ['paid', 6000, 204]);
      assert(order.settlement_available_on, 'the settlement date comes from the balance transaction');
      assert(stripeCalls.some((c) => c.method === 'GET' && c.path === `/v1/checkout/sessions/${sessionId}`
        && c.params.get('expand[0]') === 'payment_intent.latest_charge.balance_transaction'));
      assertEquals((await sendWebhook(completed(`evt_paid_${run}`))).body.result, 'duplicate', 'redelivery is safe');
    });

    await t.step('finance verifies settled funds and refunds through the provider', async () => {
      assertEquals((await rpc('admin_verify_funding', olive.token, { p_order: orderId })).body?.message, 'forbidden');
      assertEquals((await rpc('admin_verify_funding', fin.token, { p_order: orderId })).body.result, 'verified');
      const budget = (await serviceSelect('campaign_budgets', `campaign_id=eq.${campaignId}&select=*`))[0];
      assertEquals([budget.reward_pool_minor, budget.service_fee_minor], [3000, 3000]);

      assertEquals((await fn('finance-refund', olive.token, { order_id: orderId, amount_minor: 1000, reason: 'Trying it' })).status, 403);
      const refund = await fn('finance-refund', fin.token, { order_id: orderId, amount_minor: 1000, reason: 'Customer asked for one slot back' });
      assertEquals([refund.status, refund.body.status], [200, 'submitted'], JSON.stringify(refund.body));
      const call = stripeCalls.find((c) => c.path === '/v1/refunds')!;
      assertEquals([call.params.get('payment_intent'), call.params.get('amount')], [`pi_${sessionId}`, '1000']);
      assertEquals(call.idempotency, `refund-${refund.body.refund_request_id}`);
      assertEquals((await serviceSelect('campaign_orders', `order_id=eq.${orderId}&select=amount_refunded_minor`))[0].amount_refunded_minor, 0,
        'the refund only counts once Stripe confirms it');
      const event = { id: `evt_refund_${run}`, object: 'event', type: 'charge.refunded', created: Math.floor(Date.now() / 1000), livemode: false,
        data: { object: { id: `ch_${sessionId}`, object: 'charge', payment_intent: `pi_${sessionId}`, amount_refunded: 1000, currency: 'usd', metadata: { order_id: orderId } } } };
      assertEquals((await sendWebhook(event)).body.result, 'processed');
      assertEquals((await serviceSelect('campaign_orders', `order_id=eq.${orderId}&select=payment_status`))[0].payment_status, 'partially_refunded');
    });

    await t.step('real campaigns stay off; sandbox campaigns run in development', async () => {
      // The refund paused nothing yet (no obligations), but the campaign is no longer fully funded.
      const blocked = await rpc('business_activate_campaign', olive.token, { p_campaign: campaignId });
      assertEquals(blocked.body?.message, 'activation_blocked');
    });

    let sandboxOrg = '';
    let sandboxCampaign = '';
    const listeners: Person[] = [];

    await t.step('fifteen people join a five-slot sandbox campaign at once: exactly five get in', async () => {
      sandboxOrg = (await rpc('business_create_organization', olive.token, {
        p_name: `Olive Test Studio ${run}`, p_type: 'record_label', p_country: 'US', p_sandbox: true,
      })).body;
      sandboxCampaign = (await rpc('business_save_campaign', olive.token, {
        p_org: sandboxOrg, p_campaign: null, p_input: {
          campaign_type: 'sponsored_listening', campaign_name: 'Sandbox · personal listening',
          campaign_description: 'A clearly labelled test campaign with test funding.',
          starts_at: new Date(Date.now() - 60_000).toISOString(), ends_at: new Date(Date.now() + 3 * 86400_000).toISOString(),
          maximum_participants: 5, reward_per_completion_minor: 500, min_listen_seconds: 30,
          consent: { purpose: 'Testing the listening campaign flow end to end.' },
        },
      })).body;
      assertEquals((await serviceRpc('dev_approve_sandbox_campaign', { p_campaign: sandboxCampaign })).status, 204);
      const terms = (await rpc('my_commercial_access', olive.token)).body.current_terms.version;
      await rpc('business_accept_terms', olive.token, { p_org: sandboxOrg, p_terms_version: terms });
      assertEquals((await rpc('business_sandbox_pay', olive.token, { p_campaign: sandboxCampaign })).body.sandbox, true);
      assertEquals((await rpc('business_activate_campaign', olive.token, { p_campaign: sandboxCampaign })).body, 'active');

      for (let i = 0; i < 15; i++) listeners.push(await person(`fan${i}`));
      const listed = (await rpc('available_campaigns', listeners[0].token)).body as any[];
      const offer = listed.find((c) => c.campaign_id === sandboxCampaign);
      assertEquals([offer.is_sandbox, offer.slots_remaining, offer.reward_per_completion_minor], [true, 5, 500]);
      const results = await Promise.all(listeners.map((l) =>
        rpc('join_campaign', l.token, { p_campaign: sandboxCampaign, p_consent_hash: offer.consent_hash, p_age_confirmed: true, p_country: 'US' })));
      const joined = results.filter((r) => r.status === 200);
      const full = results.filter((r) => r.body?.message === 'campaign_full');
      assertEquals([joined.length, full.length], [5, 10], JSON.stringify(results.map((r) => r.body?.message ?? r.status)));
      const budget = (await serviceSelect('campaign_budgets', `campaign_id=eq.${sandboxCampaign}&select=*`))[0];
      assertEquals([budget.reserved_slots, budget.reserved_minor], [5, 2500]);
      (listeners as any).joined = joined.map((r) => r.body.participation_id);
      (listeners as any).winners = results.map((r, i) => (r.status === 200 ? listeners[i] : null)).filter(Boolean);
    });

    await t.step('a listener submits their listen and gets a (sandbox) reward commitment', async () => {
      const winner: Person = (listeners as any).winners[0];
      const participation: string = (listeners as any).joined[0];
      const device = crypto.randomUUID();
      assertEquals((await fn('register-device', winner.token, { device_id: device, device_name: 'Android phone', platform: 'android' })).status, 200);
      const now = Date.now();
      const session = {
        local_session_id: `campaign-${run}`, started_at: new Date(now - 50_000).toISOString(), ended_at: new Date(now - 5_000).toISOString(),
        elapsed_playback_ms: 44_000, media_duration_ms: 44_000, unique_content_played_ms: 44_000, completion_percentage: 100,
        session_status: 'completed', reached_end: true, speed_min: 1, speed_max: 1, client_flags: [], origin: 'signed_in', policy_version: 1,
      };
      assertEquals((await fn('campaign-submit', winner.token, { participation_id: participation, session })).status, 400, 'a session needs its device');
      assertEquals((await fn('campaign-submit', ana.token, { participation_id: participation, device_id: device, session })).status, 404);
      const res = await fn('campaign-submit', winner.token, { participation_id: participation, device_id: device, session, feedback: {} });
      assertEquals(res.status, 200, JSON.stringify(res.body));
      assertEquals([res.body.result, res.body.reward_minor, res.body.is_sandbox], ['accepted', 500, true]);
      const mine = (await call('/rest/v1/campaign_reward_commitments?select=amount_minor,withdrawable,is_sandbox', { token: winner.token })).body;
      assertEquals(mine, [{ amount_minor: 500, withdrawable: false, is_sandbox: true }]);
      const report = (await rpc('business_report', olive.token, { p_org: sandboxOrg, p_granularity: 'day' })).body as any[];
      assertEquals(report.reduce((n, r) => n + r.approved_completions, 0), 1, 'the business report counts it');
      const leak = (await call('/rest/v1/campaign_participations?select=user_id', { token: olive.token })).body;
      assertEquals(leak, [], 'the business never sees who took part');
    });

    await t.step('artist discovery audio is fingerprinted by the server and only shared with participants', async () => {
      const artist = (await rpc('business_save_campaign', olive.token, {
        p_org: sandboxOrg, p_campaign: null, p_input: {
          campaign_type: 'artist_discovery', campaign_name: 'Sandbox · artist discovery',
          campaign_description: 'Hear a new track and tell the artist what you think.',
          starts_at: new Date(Date.now() - 60_000).toISOString(), ends_at: new Date(Date.now() + 3 * 86400_000).toISOString(),
          maximum_participants: 2, reward_per_completion_minor: 750,
          track: { title: 'Morning Walk', artist: 'Sunny Hills', rights_holder: 'Olive Test Studio', rights_basis: 'own_rights', rights_confirmed: true },
          feedback_questions: [{ id: 'first_impression', kind: 'scale', prompt: 'Your first impression?', scale_max: 5 }],
          consent: { purpose: 'Honest feedback for an independent artist.' },
        },
      })).body;
      const path = `${sandboxOrg}/${artist}/track.mp3`;
      const notMp3 = await call(`/storage/v1/object/campaign-audio/${path}`, {
        method: 'POST', token: olive.token, headers: { 'Content-Type': 'audio/mpeg' }, body: enc.encode('definitely not audio'),
      });
      assertEquals(notMp3.status, 200, JSON.stringify(notMp3.body));
      assertEquals((await fn('campaign-asset', olive.token, { action: 'finalize', campaign_id: artist })).body.error.code, 'not_mp3');

      const mp3 = await Deno.readFile(new URL('../../../test/fixtures/Sunny Hills - Morning Walk.mp3', import.meta.url));
      const upload = await call(`/storage/v1/object/campaign-audio/${path}`, {
        method: 'PUT', token: olive.token, headers: { 'Content-Type': 'audio/mpeg', 'x-upsert': 'true' }, body: mp3,
      });
      assertEquals(upload.status, 200, JSON.stringify(upload.body));
      const outsiderUpload = await call(`/storage/v1/object/campaign-audio/${path}`, {
        method: 'PUT', token: ana.token, headers: { 'Content-Type': 'audio/mpeg', 'x-upsert': 'true' }, body: mp3,
      });
      assert(outsiderUpload.status >= 400, 'outsiders can\'t upload campaign audio');
      const finalized = await fn('campaign-asset', olive.token, { action: 'finalize', campaign_id: artist });
      assertEquals(finalized.body.sha256, await sha256(mp3), 'the fingerprint is the real file\'s SHA-256');

      assertEquals((await rpc('business_submit_campaign', olive.token, { p_campaign: artist })).body, 'submitted_for_review');
      await serviceRpc('dev_approve_sandbox_campaign', { p_campaign: artist });
      await rpc('business_sandbox_pay', olive.token, { p_campaign: artist });
      assertEquals((await rpc('business_activate_campaign', olive.token, { p_campaign: artist })).body, 'active');

      assertEquals((await call(`/storage/v1/object/authenticated/campaign-audio/${path}`, { token: ana.token })).status >= 400, true,
        'listeners can\'t read the bucket directly');
      const offer = ((await rpc('available_campaigns', ana.token)).body as any[]).find((c) => c.campaign_id === artist);
      assertEquals(offer.track, { title: 'Morning Walk', artist: 'Sunny Hills' });
      const joined = await rpc('join_campaign', ana.token, { p_campaign: artist, p_consent_hash: offer.consent_hash, p_age_confirmed: true, p_country: 'US' });
      const link = await fn('campaign-asset', ana.token, { action: 'download_url', participation_id: joined.body.participation_id });
      assertEquals(link.status, 200, JSON.stringify(link.body));
      const downloaded = new Uint8Array(await (await fetch(link.body.url)).arrayBuffer());
      assertEquals(await sha256(downloaded), link.body.sha256, 'participants get exactly the fingerprinted file');
      const stranger = await fn('campaign-asset', listeners[14].token, { action: 'download_url', participation_id: joined.body.participation_id });
      assertEquals(stranger.status, 404);
    });

    await t.step('BitLabs callbacks: off by default, then verified, recorded once and reversible', async () => {
      const signedQuery = async (query: string) => `${query}&hash=${await hmacHex('SHA-1', BITLABS_SECRET, `${BITLABS_URL}?${query}`)}`;
      const get = (query: string) => fetch(`${URL_}/functions/v1/bitlabs-callback?${query}`).then(async (r) => ({ status: r.status, body: await r.json() }));
      assertEquals((await get(await signedQuery('uid=mb_000000000000000000000000&tx=t1&type=COMPLETE&raw=1.00'))).status, 503);

      await sql(`update private.commercial_flags set enabled = true where flag = 'partner_bitlabs';
                 update private.partner_configs set partner_status = 'enabled', terms_verified_at = now() where provider = 'bitlabs';`);
      try {
        const uid = (await rpc('my_partner_identity', ana.token, { p_provider: 'bitlabs' })).body;
        assertMatch(uid, /^mb_[a-f0-9]{24}$/);
        const query = `uid=${uid}&tx=tx_${run}&type=COMPLETE&raw=1.25&offer=survey_1`;
        assertEquals((await get(`${query}&hash=${'0'.repeat(40)}`)).status, 401, 'a bad signature is refused');
        assertEquals((await get(await signedQuery(query))).body.result, 'stored');
        assertEquals((await get(await signedQuery(query))).body.result, 'duplicate');
        assertEquals((await get(await signedQuery(`uid=${uid}&tx=tx_${run}&type=RECONCILIATION&raw=-1.25`))).body.result, 'updated');
        assertEquals((await get(await signedQuery(`uid=mb_${'1'.repeat(24)}&tx=tx2_${run}&type=COMPLETE&raw=1.00`))).status, 404);
        const rows = await serviceSelect('partner_conversions', `external_transaction_id=eq.tx_${run}&select=revenue_minor,conversion_status`);
        assertEquals(rows, [{ revenue_minor: 125, conversion_status: 'reversed' }]);
      } finally {
        await sql(`update private.commercial_flags set enabled = false where flag = 'partner_bitlabs';
                   update private.partner_configs set partner_status = 'prepared' where provider = 'bitlabs';`);
      }
    });

    await t.step('maintenance needs the service key', async () => {
      assertEquals((await fn('commercial-maintenance', olive.token, {})).status, 403);
      const res = await fn('commercial-maintenance', SERVICE_KEY.split('.').length === 3 ? SERVICE_KEY : undefined, {}, SERVICE_KEY);
      assertEquals(res.status, 200, JSON.stringify(res.body));
      assert('expired_reservations' in res.body);
    });

    await fakeStripe.shutdown();
  },
});
