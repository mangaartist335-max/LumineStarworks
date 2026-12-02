// Unit tests for the Phase 5 commercial helpers (no network needed).
//   deno test --config supabase/functions/deno.json supabase/functions/tests/

import { assert, assertEquals, assertRejects, assertThrows } from 'jsr:@std/assert@1';
import { HttpError } from '../_shared/http.ts';
import {
  formEncode,
  keyMode,
  normaliseEvent,
  parseSignatureHeader,
  readStripeConfig,
  signForTest,
  verifyStripeWebhook,
  type StripeEvent,
} from '../_shared/stripe.ts';
import { decimalToMinor, hmacSha1Hex, parseBitlabsCallback, unsignedUrl, verifyBitlabsHash } from '../_shared/partners.ts';
import {
  businessSiteUrl,
  looksLikeMp3,
  validateAssetRequest,
  validateRefundRequest,
  validateSubmission,
} from '../_shared/commerce.ts';

const enc = (s: string) => new TextEncoder().encode(s);

// Generated with Stripe's official Node library (stripe@23,
// webhooks.generateTestHeaderStringAsync), which also verified it.
const VECTOR = {
  payload: '{"id":"evt_test_vector","object":"event","type":"checkout.session.completed","created":1795000000,"livemode":false,"data":{"object":{"id":"cs_test_vector"}}}',
  header: 't=1795000000,v1=2cf7a753275b7cd9d03375e51b563bfc5e7cf75d475d9ce5e15395e4514c8b44',
  secret: 'whsec_moneybeats_test_vector',
  timestamp: 1795000000,
};

Deno.test('Stripe signatures match the official library', async () => {
  assertEquals(await signForTest(VECTOR.payload, VECTOR.secret, VECTOR.timestamp), VECTOR.header);
  const event = await verifyStripeWebhook(enc(VECTOR.payload), VECTOR.header, VECTOR.secret, { nowSeconds: VECTOR.timestamp + 10 });
  assertEquals(event.id, 'evt_test_vector');
});

Deno.test('Stripe webhooks with a wrong secret, tampered body or old timestamp are refused', async () => {
  const opts = { nowSeconds: VECTOR.timestamp + 10 };
  await assertRejects(() => verifyStripeWebhook(enc(VECTOR.payload), VECTOR.header, 'whsec_someone_else', opts), HttpError, 'does not match');
  await assertRejects(() => verifyStripeWebhook(enc(VECTOR.payload.replace('false', 'true')), VECTOR.header, VECTOR.secret, opts), HttpError, 'does not match');
  await assertRejects(() => verifyStripeWebhook(enc(VECTOR.payload), VECTOR.header, VECTOR.secret, { nowSeconds: VECTOR.timestamp + 301 }), HttpError, 'too old');
  await assertRejects(() => verifyStripeWebhook(enc(VECTOR.payload), null, VECTOR.secret, opts), HttpError, 'Missing');
  await assertRejects(() => verifyStripeWebhook(enc(VECTOR.payload), 't=abc,v1=zz', VECTOR.secret, opts), HttpError, 'Missing');
});

Deno.test('any one matching v1 signature is enough (secret rotation)', async () => {
  const good = (await signForTest(VECTOR.payload, VECTOR.secret, VECTOR.timestamp)).split('v1=')[1];
  const header = `t=${VECTOR.timestamp},v1=${'0'.repeat(64)},v0=ignored,v1=${good}`;
  const parsed = parseSignatureHeader(header)!;
  assertEquals(parsed.signatures.length, 2);
  await verifyStripeWebhook(enc(VECTOR.payload), header, VECTOR.secret, { nowSeconds: VECTOR.timestamp });
});

Deno.test('a correctly signed body that is not an event is refused', async () => {
  const body = '{"hello":"world"}';
  const header = await signForTest(body, VECTOR.secret, VECTOR.timestamp);
  await assertRejects(() => verifyStripeWebhook(enc(body), header, VECTOR.secret, { nowSeconds: VECTOR.timestamp }), HttpError, 'unexpected shape');
});

const event = (type: string, object: Record<string, unknown>): StripeEvent =>
  ({ id: 'evt_1', type, created: 1795000000, livemode: false, data: { object } });

Deno.test('events are normalised to the fields the database needs', () => {
  const order = '6f1c3a1e-1111-4111-8111-111111111111';
  assertEquals(normaliseEvent(event('checkout.session.completed', {
    id: 'cs_1', payment_intent: 'pi_1', amount_total: 6000, currency: 'usd', payment_status: 'paid',
    metadata: { order_id: order }, customer_details: { email: 'never@stored.test' },
  })), {
    id: 'evt_1', type: 'checkout.session.completed', created: 1795000000, livemode: false,
    order_id: order, checkout_session_id: 'cs_1', payment_intent_id: 'pi_1', amount_total: 6000,
    currency: 'USD', payment_status: 'paid',
  });
  const refund = normaliseEvent(event('charge.refunded', { id: 'ch_1', payment_intent: { id: 'pi_1' }, amount_refunded: 3000, currency: 'usd' }));
  assertEquals([refund.charge_id, refund.payment_intent_id, refund.amount_refunded], ['ch_1', 'pi_1', 3000]);
  const dispute = normaliseEvent(event('charge.dispute.closed', { id: 'dp_1', charge: 'ch_1', amount: 1000, status: 'won', currency: 'usd' }));
  assertEquals([dispute.dispute_id, dispute.dispute_status, dispute.dispute_amount], ['dp_1', 'won', 1000]);
  assertEquals(normaliseEvent(event('checkout.session.completed', { id: 'cs_2', client_reference_id: 'not-a-uuid' })).order_id, undefined);
});

Deno.test('Stripe parameters are form-encoded with nested keys', () => {
  assertEquals(
    formEncode({ mode: 'payment', line_items: [{ price_data: { unit_amount: 6000, product_data: { name: 'A & B' } } }], skip: undefined }),
    'mode=payment&line_items%5B0%5D%5Bprice_data%5D%5Bunit_amount%5D=6000&line_items%5B0%5D%5Bprice_data%5D%5Bproduct_data%5D%5Bname%5D=A%20%26%20B',
  );
  assertEquals(formEncode({ expand: ['payment_intent.latest_charge'] }), 'expand%5B0%5D=payment_intent.latest_charge');
});

Deno.test('live keys are refused unless live mode is switched on, and the API base is fixed outside development', () => {
  assertEquals(keyMode('sk_test_abc123'), 'test');
  assertEquals(keyMode('rk_live_abc123'), 'live');
  assertEquals(keyMode('pk_test_abc123'), 'unknown');
  const get = (values: Record<string, string>) => (name: string) => values[name];
  assertThrows(() => readStripeConfig({ environment: 'production', stripe_live_mode: false }, get({ STRIPE_SECRET_KEY: 'sk_live_x1' })), HttpError, 'Live payments');
  assertThrows(() => readStripeConfig({ environment: 'production', stripe_live_mode: false }, get({})), HttpError, 'not set up');
  assertThrows(() => readStripeConfig({ environment: 'production', stripe_live_mode: true }, get({ STRIPE_SECRET_KEY: 'sk_test_x1' })), HttpError);
  const prod = readStripeConfig({ environment: 'production', stripe_live_mode: false },
    get({ STRIPE_SECRET_KEY: 'sk_test_x1', STRIPE_API_BASE: 'http://evil.test' }));
  assertEquals(prod.apiBase, 'https://api.stripe.com');
  const dev = readStripeConfig({ environment: 'development', stripe_live_mode: false },
    get({ STRIPE_SECRET_KEY: 'sk_test_x1', STRIPE_API_BASE: 'http://host.docker.internal:54399/' }));
  assertEquals([dev.apiBase, dev.livemode], ['http://host.docker.internal:54399', false]);
});

Deno.test('checkout return URLs must be HTTPS (localhost only in development)', () => {
  assertEquals(businessSiteUrl('production', 'https://business.moneybeats.example/'), 'https://business.moneybeats.example');
  assertEquals(businessSiteUrl('development', 'http://127.0.0.1:3100'), 'http://127.0.0.1:3100');
  assertThrows(() => businessSiteUrl('production', 'http://127.0.0.1:3100'), HttpError);
  assertThrows(() => businessSiteUrl('production', 'https://x.example/"onload=1'), HttpError);
  assertThrows(() => businessSiteUrl('production', undefined), HttpError);
});

Deno.test('decimal amounts become exact cents', () => {
  assertEquals(decimalToMinor('1.23'), 123);
  assertEquals(decimalToMinor('0.105'), 11);
  assertEquals(decimalToMinor('0.1049'), 10);
  assertEquals(decimalToMinor('7'), 700);
  assertEquals(decimalToMinor('0.000001'), 0);
  assertThrows(() => decimalToMinor('1e3'), HttpError);
  assertThrows(() => decimalToMinor('-1.00'), HttpError);
  assertThrows(() => decimalToMinor('99999999'), HttpError);
  assertThrows(() => decimalToMinor(null), HttpError);
});

Deno.test('BitLabs callbacks are verified over the URL without its hash', async () => {
  const base = 'https://project.supabase.co/functions/v1/bitlabs-callback';
  const query = 'uid=mb_0123456789abcdef01234567&tx=tx_42&type=COMPLETE&raw=1.25&offer=o_9';
  const secret = 'bitlabs-app-secret-for-tests';
  const hash = await hmacSha1Hex(secret, `${base}?${query}`);
  assertEquals(unsignedUrl(base, `?${query}&hash=${hash}`), { signed: `${base}?${query}`, hash });
  assert(await verifyBitlabsHash(base, `?${query}&hash=${hash}`, secret));
  assert(!await verifyBitlabsHash(base, `?${query.replace('1.25', '9.25')}&hash=${hash}`, secret));
  assert(!await verifyBitlabsHash(base, `?${query}`, secret));
  assert(!await verifyBitlabsHash(base, `?${query}&hash=${hash}`, 'another-secret-value'));
  const parsed = parseBitlabsCallback(new URLSearchParams(query));
  assertEquals(parsed, { partnerUid: 'mb_0123456789abcdef01234567', transactionId: 'tx_42', type: 'complete', revenueMinor: 125, activity: 'o_9' });
  assertEquals(parseBitlabsCallback(new URLSearchParams(query.replace('COMPLETE', 'RECONCILIATION'))).type, 'reconciliation');
  assertThrows(() => parseBitlabsCallback(new URLSearchParams('uid=1234&tx=1')), HttpError);
});

Deno.test('commercial request shapes are validated', () => {
  const participation = '6f1c3a1e-1111-4111-8111-111111111111';
  const device = '6f1c3a1e-2222-4222-8222-222222222222';
  assertEquals(validateSubmission({ participation_id: participation, feedback: { enjoyment: 5 } }).session, null);
  assertThrows(() => validateSubmission({ participation_id: participation, session: { local_session_id: 'x' } }), HttpError);
  const ok = validateSubmission({
    participation_id: participation, device_id: device,
    session: {
      local_session_id: 's-1', started_at: '2026-11-29T10:00:00Z', ended_at: '2026-11-29T10:02:00Z',
      elapsed_playback_ms: 110000, media_duration_ms: 110000, unique_content_played_ms: 110000,
      completion_percentage: 100, session_status: 'completed', origin: 'signed_in', policy_version: 1,
    },
  });
  assertEquals(ok.session?.local_session_id, 's-1');
  assertThrows(() => validateSubmission({ participation_id: participation, session: ok.session }), HttpError);
  assertEquals(validateRefundRequest({ order_id: participation, amount_minor: 500, reason: 'Unused budget' }).amountMinor, 500);
  assertThrows(() => validateRefundRequest({ order_id: participation, amount_minor: 5.5, reason: 'x' }), HttpError);
  assertEquals(validateAssetRequest({ action: 'download_url', participation_id: participation }),
    { action: 'download_url', participationId: participation });
  assertThrows(() => validateAssetRequest({ action: 'delete', campaign_id: participation }), HttpError);
});

Deno.test('MP3 detection accepts ID3 tags and frame syncs only', () => {
  assert(looksLikeMp3(new Uint8Array([0x49, 0x44, 0x33, 4, 0])));
  assert(looksLikeMp3(new Uint8Array([0xff, 0xfb, 0x90, 0x64])));
  assert(!looksLikeMp3(new Uint8Array([0x89, 0x50, 0x4e, 0x47])));
  assert(!looksLikeMp3(new Uint8Array([0xff])));
});
