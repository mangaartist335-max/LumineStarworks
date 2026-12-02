-- MoneyBeats Phase 5 database tests (pgTAP). Run with: supabase test db
--
-- A small cast covers the commercial rules end to end:
--   olive  owns "Olive Records"     mark  is its manager   ivy  its analyst
--   nora   owns another business (and also listens)
--   ana, ben, cara listen           uma has an unconfirmed email
--   rita   reviews campaigns        fin   is finance       adam is an administrator
-- Everything runs inside one transaction and is rolled back.

begin;
select no_plan();

-- ------------------------------------------------------------- set-up

create temporary table cids (name text primary key, value uuid);
insert into cids values
  ('olive', '0a000000-0000-4000-8000-000000000001'),
  ('mark',  '0a000000-0000-4000-8000-000000000002'),
  ('ivy',   '0a000000-0000-4000-8000-000000000003'),
  ('nora',  '0a000000-0000-4000-8000-000000000004'),
  ('ana',   '0a000000-0000-4000-8000-000000000005'),
  ('ben',   '0a000000-0000-4000-8000-000000000006'),
  ('cara',  '0a000000-0000-4000-8000-000000000007'),
  ('uma',   '0a000000-0000-4000-8000-000000000008'),
  ('rita',  '0a000000-0000-4000-8000-000000000009'),
  ('fin',   '0a000000-0000-4000-8000-00000000000a'),
  ('adam',  '0a000000-0000-4000-8000-00000000000b'),
  ('ana_phone',  'da000000-0000-4000-8000-000000000005'),
  ('nora_phone', 'da000000-0000-4000-8000-000000000004'),
  ('cara_phone', 'da000000-0000-4000-8000-000000000007'),
  ('ana_laptop', 'db000000-0000-4000-8000-000000000005');

insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_user_meta_data, created_at, updated_at)
select '00000000-0000-0000-0000-000000000000', value, 'authenticated', 'authenticated',
       name || '@example.test', '', case when name = 'uma' then null else now() end,
       jsonb_build_object('username', name || '_mb', 'display_name', initcap(name)), now(), now()
from cids where name not like '%_phone';

insert into private.platform_roles (user_id, role) values
  ('0a000000-0000-4000-8000-000000000009', 'campaign_reviewer'),
  ('0a000000-0000-4000-8000-00000000000a', 'finance_admin'),
  ('0a000000-0000-4000-8000-00000000000b', 'moneybeats_admin');

create temporary table vals (name text primary key, value text);
grant select on cids to authenticated, service_role;
grant select, insert, update on vals to authenticated, service_role;

create function pg_temp.login(who text, aal text default 'aal1') returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object(
    'sub', (select value from cids where name = who)::text, 'role', 'authenticated', 'aal', aal)::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

create function pg_temp.v(key text) returns uuid language sql stable as $$
  select value::uuid from vals where name = key;
$$;

create function pg_temp.id(who text) returns uuid language sql stable as $$
  select value from cids where name = who;
$$;

-- A listening summary in the shape the apps send.
create function pg_temp.session(local_id text, start_offset_s integer, end_offset_s integer,
  elapsed_ms bigint, media_ms bigint, unique_ms bigint, completion numeric, status text,
  speed numeric default 1.0, flags text[] default '{}', fingerprint text default null)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'local_session_id', local_id,
    'track_fingerprint', fingerprint,
    'started_at', now() - make_interval(secs => start_offset_s),
    'ended_at', now() - make_interval(secs => end_offset_s),
    'elapsed_playback_ms', elapsed_ms,
    'media_duration_ms', media_ms,
    'unique_content_played_ms', unique_ms,
    'completion_percentage', completion,
    'session_status', status,
    'reached_end', status = 'completed',
    'speed_min', speed,
    'speed_max', speed,
    'client_flags', to_jsonb(flags),
    'origin', 'signed_in',
    'policy_version', 1
  );
$$;

grant execute on function pg_temp.login(text, text) to authenticated, service_role;
grant execute on function pg_temp.v(text) to authenticated, service_role;
grant execute on function pg_temp.id(text) to authenticated, service_role;
grant execute on function pg_temp.session(text, integer, integer, bigint, bigint, bigint, numeric, text, numeric, text[], text)
  to authenticated, service_role;

-- --------------------------------------------- server-only boundaries

select ok(
  not has_function_privilege('authenticated', 'public.create_campaign_order(uuid, uuid, text, boolean)', 'execute')
  and not has_function_privilege('authenticated', 'public.process_payment_event(text, jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.attach_checkout_session(uuid, text, text, timestamptz)', 'execute')
  and not has_function_privilege('authenticated', 'public.submit_campaign_activity(uuid, uuid, uuid, jsonb, jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.record_partner_conversion(text, text, text, text, bigint, text, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.run_commercial_maintenance()', 'execute')
  and not has_function_privilege('authenticated', 'public.finalize_campaign_asset(uuid, uuid, text, text, bigint)', 'execute')
  and not has_function_privilege('authenticated', 'public.dev_approve_sandbox_campaign(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.participant_campaign_asset(uuid, uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.mark_refund_request(uuid, text, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.commercial_runtime_settings()', 'execute')
  and not has_function_privilege('authenticated', 'public.set_billing_customer(uuid, text, boolean, text)', 'execute')
  and not has_function_privilege('anon', 'public.join_campaign(uuid, text, boolean, text)', 'execute')
  and not has_function_privilege('anon', 'public.business_create_organization(text, text, text, text, text, boolean)', 'execute'),
  'payment, submission, partner and maintenance functions are server-only; anon can call nothing commercial'
);

select ok(
  not has_function_privilege('service_role', 'private.bootstrap_platform_admin(text)', 'execute')
  and not has_function_privilege('authenticated', 'private.bootstrap_platform_admin(text)', 'execute'),
  'the first administrator can only be bootstrapped from a privileged database session'
);

select is_empty(
  $$ select table_name || ':' || privilege_type from information_schema.role_table_grants
     where grantee = 'authenticated' and table_schema = 'public'
       and table_name in ('organizations', 'organization_members', 'organization_invitations', 'commercial_agreements',
         'commercial_campaigns', 'campaign_state_history', 'campaign_orders', 'campaign_budgets',
         'campaign_budget_records', 'campaign_participations', 'campaign_submissions',
         'campaign_reward_commitments', 'partner_conversions')
       and privilege_type <> 'SELECT' $$,
  'signed-in users can only read commercial tables; every change goes through checked functions'
);

-- ------------------------------------------- business registration

select pg_temp.login('uma');
select throws_ok(
  $$ select public.business_create_organization('Uma Sounds', 'independent_artist', 'US') $$,
  'P0001', 'email_not_confirmed', 'an unconfirmed email can''t register a business');

select pg_temp.login('olive');
insert into vals select 'org', public.business_create_organization(
  'Olive Records', 'record_label', 'us', 'https://olive.example', 'An independent label.')::text;
select throws_ok(
  $$ select public.business_create_organization('Bad Type', 'casino', 'US') $$,
  'P0001', 'invalid_field', 'organization types come from a fixed list');
select is((select verification_status from public.organizations where organization_id = pg_temp.v('org')),
  'pending_review', 'a new business waits for MoneyBeats review');
select is((select organization_role from public.organization_members
           where organization_id = pg_temp.v('org') and user_id = pg_temp.id('olive')),
  'owner', 'the person who registers becomes the owner');
select is((select country_code from public.organizations where organization_id = pg_temp.v('org')),
  'US', 'country codes are normalised');
insert into vals select 'sandbox_org', public.business_create_organization(
  'Olive Test Studio', 'record_label', 'US', null, null, true)::text;
select is((select verification_status || '/' || is_sandbox::text from public.organizations
           where organization_id = pg_temp.v('sandbox_org')),
  'approved/true', 'a sandbox organization (development only) is approved at once and marked as sandbox');

select throws_ok(
  $$ insert into public.organizations (organization_name, organization_type, country_code) values ('Sneaky', 'other', 'US') $$,
  '42501', null, 'organizations can''t be inserted directly');
select throws_ok(
  $$ insert into public.organization_members (organization_id, user_id, organization_role)
     values (pg_temp.v('org'), pg_temp.id('ben'), 'owner') $$,
  '42501', null, 'nobody can add themselves (or anyone) to an organization directly');
reset role;

-- Production deployments never allow sandbox organizations.
update private.deployment_settings set environment = 'production';
select pg_temp.login('olive');
select throws_ok(
  $$ select public.business_create_organization('Prod Sandbox', 'other', 'US', null, null, true) $$,
  'P0001', 'sandbox_unavailable', 'sandbox organizations can''t be created in production');
reset role;
update private.deployment_settings set environment = 'development';

-- --------------------------------------------------------- members

select pg_temp.login('olive');
insert into vals select 'invite_mark', public.business_invite_member(pg_temp.v('org'), 'MARK@example.test', 'manager') ->> 'token';
insert into vals select 'invite_ivy', public.business_invite_member(pg_temp.v('org'), 'ivy@example.test', 'analyst') ->> 'token';
select is((select count(*)::int from public.organization_invitations where organization_id = pg_temp.v('org')), 2,
  'owners can see their invitations');
select throws_ok(
  $$ select token_hash from public.organization_invitations $$,
  '42501', null, 'but only a hash of each code is stored, and even that column is hidden');
reset role;

select pg_temp.login('ben');
select throws_ok(
  format($$ select public.accept_organization_invitation(%L) $$, (select value from vals where name = 'invite_mark')),
  'P0001', 'invitation_wrong_account', 'an invitation only works for the invited email');
reset role;
select pg_temp.login('mark');
select is(public.accept_organization_invitation((select value from vals where name = 'invite_mark')),
  pg_temp.v('org'), 'the invited manager joins');
select throws_ok(
  format($$ select public.accept_organization_invitation(%L) $$, (select value from vals where name = 'invite_mark')),
  'P0001', 'invitation_invalid', 'an invitation works once');
select throws_ok(
  $$ select public.business_invite_member(pg_temp.v('org'), 'x@example.test', 'owner') $$,
  'P0001', 'forbidden', 'managers can''t invite people');
reset role;
select pg_temp.login('ivy');
select lives_ok($$ select public.accept_organization_invitation((select value from vals where name = 'invite_ivy')) $$,
  'the analyst joins');
reset role;

select pg_temp.login('olive');
select throws_ok(
  $$ select public.business_remove_member(pg_temp.v('org'), pg_temp.id('olive')) $$,
  'P0001', 'last_owner', 'the last owner can''t leave');
select throws_ok(
  $$ select public.business_update_member_role(pg_temp.v('org'), pg_temp.id('olive'), 'analyst') $$,
  'P0001', 'last_owner', 'or demote themselves');
select is((select count(*)::int from public.business_members(pg_temp.v('org'))), 3, 'the team list shows three people');
reset role;

-- Nobody can make themselves staff.
select pg_temp.login('olive', 'aal2');
select throws_ok($$ select public.admin_grant_platform_role('olive@example.test', 'moneybeats_admin') $$,
  'P0001', 'forbidden', 'a business owner can''t grant staff roles');
select throws_ok($$ insert into private.platform_roles (user_id, role) values (auth.uid(), 'finance_admin') $$,
  '42501', null, 'the staff role table can''t be reached');
select throws_ok($$ select public.admin_list_organizations() $$, 'P0001', 'forbidden', 'or staff tools');
reset role;
select pg_temp.login('adam', 'aal2');
select throws_ok($$ select public.admin_grant_platform_role('adam@example.test', 'finance_admin') $$,
  'P0001', 'forbidden', 'even administrators can''t grant roles to themselves');
reset role;

-- Staff tools need a second factor.
select pg_temp.login('rita');
select throws_ok($$ select public.admin_list_campaigns() $$, 'P0001', 'mfa_required', 'staff tools need MFA (aal2)');
reset role;

-- ------------------------------------------------- organization isolation

select pg_temp.login('nora');
insert into vals select 'nora_org', public.business_create_organization('Nora Audio', 'audio_manufacturer', 'GB')::text;
select is((select count(*)::int from public.organizations where organization_id = pg_temp.v('org')), 0,
  'another business can''t see Olive Records');
select throws_ok(
  $$ select public.business_save_campaign(pg_temp.v('org'), null, '{}'::jsonb) $$,
  'P0001', 'forbidden', 'or create campaigns for it');
select throws_ok($$ select public.business_dashboard(pg_temp.v('org')) $$, 'P0001', 'forbidden', 'or read its dashboard');
reset role;

-- ---------------------------------------------------------- pricing

select pg_temp.login('olive');
select is(public.quote_campaign_price(1000, 100) ->> 'total_price_minor', '200000',
  '$10 x 100 participants costs $2,000.00');
select is(public.quote_campaign_price(1000, 100) ->> 'listener_budget_minor', '100000', 'with $1,000.00 for listener rewards');
select is(public.quote_campaign_price(1000, 100) ->> 'service_fee_minor', '100000', 'and $1,000.00 MoneyBeats service allocation');
select is(public.quote_campaign_price(750, 100) ->> 'total_price_minor', '150000', '$7.50 x 100 costs $1,500.00');
select is(public.quote_campaign_price(500, 100) ->> 'total_price_minor', '100000', '$5.00 x 100 costs $1,000.00');
select is(public.quote_campaign_price(333, 7) ->> 'service_fee_minor', '2331', 'integer cents, no rounding drift');
select throws_ok($$ select public.quote_campaign_price(50, 10) $$, 'P0001', 'invalid_field', 'rewards below the policy minimum are refused');
select throws_ok($$ select public.quote_campaign_price(1000, 10, 'EUR') $$, 'P0001', 'invalid_field', 'only policy currencies are allowed');
reset role;

-- --------------------------------------------------------- campaigns

select pg_temp.login('mark');
insert into vals select 'camp', public.business_save_campaign(pg_temp.v('org'), null, jsonb_build_object(
  'campaign_type', 'sponsored_listening',
  'campaign_name', 'Personal Listening Study',
  'campaign_description', 'Listen to one of your own songs and tell us how it felt.',
  'commercial_objective', 'Understand how people enjoy their own music.',
  'available_countries', jsonb_build_array('US', 'CA'),
  'starts_at', now() - interval '1 minute',
  'ends_at', now() + interval '20 days',
  'maximum_participants', 3,
  'reward_per_completion_minor', 1000,
  'currency', 'USD',
  'min_listen_seconds', 60,
  'feedback_questions', jsonb_build_array(jsonb_build_object(
    'id', 'enjoyment', 'kind', 'scale', 'prompt', 'How much did you enjoy it?', 'scale_max', 5)),
  'consent', jsonb_build_object('purpose', 'To understand how people enjoy their own music.', 'retention_days', 365)
))::text;
select is((select listener_budget_minor::text || '/' || service_fee_minor || '/' || total_price_minor
           from public.commercial_campaigns where campaign_id = pg_temp.v('camp')),
  '3000/3000/6000', 'the server prices the campaign ($30 rewards + $30 service = $60)');
select is((select campaign_status from public.commercial_campaigns where campaign_id = pg_temp.v('camp')),
  'draft', 'new campaigns start as drafts');
select is((select consent -> 'data_collected' from public.commercial_campaigns where campaign_id = pg_temp.v('camp')),
  '["eligibility_confirmation", "listening_summary", "feedback_answers"]'::jsonb,
  'the consent lists exactly what is collected');
select throws_ok(
  $$ select public.business_save_campaign(pg_temp.v('org'), null, jsonb_build_object(
       'campaign_type', 'partner_activity', 'campaign_name', 'Survey wall',
       'campaign_description', 'Partner surveys for listeners', 'starts_at', now(), 'ends_at', now() + interval '1 day',
       'maximum_participants', 10, 'reward_per_completion_minor', 500,
       'consent', jsonb_build_object('purpose', 'Partner survey participation'))) $$,
  'P0001', 'invalid_field', 'partner activities can''t be sold as campaigns in Phase 5');
select is(public.business_submit_campaign(pg_temp.v('camp')), 'submitted_for_review', 'the manager submits it for review');
reset role;

select pg_temp.login('ivy');
select is((select campaign_name from public.commercial_campaigns where campaign_id = pg_temp.v('camp')),
  'Personal Listening Study', 'analysts can read their organization''s campaigns');
select throws_ok($$ select public.business_withdraw_campaign(pg_temp.v('camp')) $$, 'P0001', 'forbidden',
  'but analysts can''t change them');
reset role;

select pg_temp.login('rita', 'aal2');
select is(public.admin_review_campaign(pg_temp.v('camp'), 'approve', 'Clear and honest.'), 'approved', 'the reviewer approves it');
select is((select approved_terms ->> 'total_price_minor' from public.commercial_campaigns where campaign_id = pg_temp.v('camp')),
  '6000', 'approval records the exact terms reviewed');
reset role;

select throws_ok(
  $$ update public.commercial_campaigns set reward_per_completion_minor = 2000 where campaign_id = pg_temp.v('camp') $$,
  '42501', 'campaign_terms_locked', 'approved terms can''t change, even from the server');
select throws_ok(
  $$ update public.commercial_campaigns set campaign_status = 'active' where campaign_id = pg_temp.v('camp') $$,
  'P0001', 'invalid_transition', 'status changes must follow the lifecycle, even from the server');
select is((select array_agg(to_status order by history_id) from public.campaign_state_history
           where campaign_id = pg_temp.v('camp')),
  array['draft', 'submitted_for_review', 'approved'], 'every status change is kept in the history');

-- A new pricing policy doesn't change campaigns priced earlier.
select pg_temp.login('fin', 'aal2');
select is(public.admin_create_pricing_policy(jsonb_build_object(
  'listener_allocation_bps', 6000, 'min_reward_minor', 100, 'max_reward_minor', 10000,
  'suggested_rewards_minor', jsonb_build_array(500, 750, 1000), 'min_participants', 1, 'max_participants', 100000,
  'minimum_participant_age', 18, 'currencies', jsonb_build_array('USD'), 'max_campaign_days', 180,
  'disclosure', 'Test policy disclosure text for version two.')), 2, 'finance publishes pricing version 2');
reset role;
select is((select pricing_policy_version::text || '/' || total_price_minor from public.commercial_campaigns
           where campaign_id = pg_temp.v('camp')), '1/6000', 'the approved campaign keeps version 1 and its price');
select throws_ok($$ update private.pricing_policies set listener_allocation_bps = 9000 where version = 1 $$,
  '42501', 'pricing_policy_immutable', 'published pricing versions can''t be edited');
select pg_temp.login('olive');
select is(public.quote_campaign_price(1000, 100) ->> 'total_price_minor', '166667', 'new quotes use version 2 (60% to listeners)');
reset role;
update private.pricing_policies set is_active = false where version = 2;
update private.pricing_policies set is_active = true where version = 1;

-- -------------------------------------------------------- funding

set local role service_role;
select throws_ok(
  $$ select public.create_campaign_order(pg_temp.id('mark'), pg_temp.v('camp'), 'stripe', false) $$,
  'P0001', 'organization_not_approved', 'checkout waits for the business to be approved');
reset role;

select pg_temp.login('rita', 'aal2');
select is(public.admin_review_organization(pg_temp.v('org'), 'approve', 'Verified label.'), 'approved', 'the reviewer approves Olive Records');
reset role;

set local role service_role;
select throws_ok(
  $$ select public.create_campaign_order(pg_temp.id('mark'), pg_temp.v('camp'), 'stripe', false) $$,
  'P0001', 'agreement_missing', 'checkout also needs the business terms accepted');
select throws_ok(
  $$ select public.create_campaign_order(pg_temp.id('ivy'), pg_temp.v('camp'), 'stripe', false) $$,
  'P0001', 'forbidden', 'analysts can''t buy campaigns');
reset role;
select pg_temp.login('olive');
select lives_ok($$ select public.business_accept_terms(pg_temp.v('org'), 'business-terms-2026-11-draft') $$, 'the owner accepts the terms');
reset role;

set local role service_role;
select throws_ok(
  $$ select public.create_campaign_order(pg_temp.id('mark'), pg_temp.v('camp'), 'stripe', true) $$,
  'P0001', 'live_payments_disabled', 'live-mode payments stay off');
select throws_ok(
  $$ select public.create_campaign_order(pg_temp.id('mark'), pg_temp.v('camp'), 'sandbox', false) $$,
  'P0001', 'invalid_field', 'a real campaign can''t be paid with sandbox funding');
insert into vals select 'order', public.create_campaign_order(pg_temp.id('mark'), pg_temp.v('camp'), 'stripe', false) ->> 'order_id';
select is((public.create_campaign_order(pg_temp.id('mark'), pg_temp.v('camp'), 'stripe', false) ->> 'reused')::boolean,
  true, 'asking again reuses the open order (no duplicate checkouts)');
select lives_ok($$ select public.attach_checkout_session(pg_temp.v('order'), 'cs_test_1', 'https://checkout.stripe.com/c/pay/cs_test_1', now() + interval '1 day') $$,
  'the checkout session is attached');
reset role;
select is((select campaign_status from public.commercial_campaigns where campaign_id = pg_temp.v('camp')),
  'awaiting_funding', 'the campaign now awaits funding');
select is((select gross_amount_minor from public.campaign_orders where order_id = pg_temp.v('order')),
  6000::bigint, 'the order amount comes from the server price');

set local role service_role;
select is(public.process_payment_event('stripe', jsonb_build_object(
  'id', 'evt_unknown', 'type', 'checkout.session.completed', 'created', extract(epoch from now()),
  'livemode', false, 'checkout_session_id', 'cs_nobody', 'amount_total', 6000, 'currency', 'usd', 'payment_status', 'paid'
)) ->> 'result', 'unmatched', 'events for unknown orders are recorded as unmatched, not applied');
select is(public.process_payment_event('stripe', jsonb_build_object(
  'id', 'evt_live', 'type', 'checkout.session.completed', 'created', extract(epoch from now()),
  'livemode', true, 'order_id', pg_temp.v('order'), 'amount_total', 6000, 'currency', 'usd', 'payment_status', 'paid'
)) ->> 'result', 'rejected', 'a live-mode event can''t pay a test-mode order');
reset role;
update public.campaign_orders set needs_attention = null where order_id = pg_temp.v('order');

set local role service_role;
select is(public.process_payment_event('stripe', jsonb_build_object(
  'id', 'evt_paid', 'type', 'checkout.session.completed', 'created', extract(epoch from now()),
  'livemode', false, 'order_id', pg_temp.v('order'), 'checkout_session_id', 'cs_test_1',
  'payment_intent_id', 'pi_test_1', 'charge_id', 'ch_test_1',
  'amount_total', 6000, 'currency', 'usd', 'payment_status', 'paid', 'provider_fee', 204
)) ->> 'payment_status', 'paid', 'a verified checkout event marks the order paid');
select is(public.process_payment_event('stripe', jsonb_build_object(
  'id', 'evt_paid', 'type', 'checkout.session.completed', 'created', extract(epoch from now()),
  'livemode', false, 'order_id', pg_temp.v('order'), 'amount_total', 6000, 'currency', 'usd', 'payment_status', 'paid'
)) ->> 'result', 'duplicate', 'the same event twice is processed once');
reset role;

select is((select confirmed_payments_minor::text || '/' || unsettled_payments_minor || '/' || reward_pool_minor
           from public.campaign_budgets where campaign_id = pg_temp.v('camp')),
  '6000/6000/0', 'a confirmed payment is unsettled and funds no rewards yet');
select is((select count(*)::int from public.campaign_budget_records
           where campaign_id = pg_temp.v('camp') and record_type = 'payment_confirmed'), 1, 'one payment record');

select pg_temp.login('fin', 'aal2');
select throws_ok($$ select public.admin_verify_funding(pg_temp.v('order')) $$, 'P0001', 'funds_not_settled',
  'finance can''t verify funds that haven''t settled');
select is(public.admin_verify_funding(pg_temp.v('order'), true, 'Checked the Stripe balance: settled.') ->> 'result',
  'verified', 'finance verifies the settled funds');
reset role;
select is((select reward_pool_minor::text || '/' || service_fee_minor || '/' || unsettled_payments_minor
           from public.campaign_budgets where campaign_id = pg_temp.v('camp')),
  '3000/3000/0', 'verified funding becomes the $30 reward pool and the $30 service allocation');
select is((select campaign_status from public.commercial_campaigns where campaign_id = pg_temp.v('camp')),
  'funding_received', 'the campaign is funded');

-- Real-money campaigns stay off until switched on (and the switch refuses
-- outside production or while the terms are a draft).
select pg_temp.login('mark');
select throws_ok($$ select public.business_activate_campaign(pg_temp.v('camp')) $$, 'P0001', 'activation_blocked',
  'a real campaign can''t go live while production campaigns are switched off');
reset role;
select pg_temp.login('adam', 'aal2');
select throws_ok($$ select public.admin_set_flag('production_campaigns', true, 'Trying to launch from development.') $$,
  'P0001', 'production_only', 'the switch can''t be turned on outside production');
reset role;
select pg_temp.login('olive', 'aal2');
select throws_ok($$ select public.admin_set_flag('production_campaigns', true, 'Not staff at all, just trying.') $$,
  'P0001', 'forbidden', 'and only administrators can touch it');
reset role;

-- For the rest of this test, pretend the launch approvals exist.
update private.commercial_flags set enabled = true where flag = 'production_campaigns';
update private.business_terms set is_draft = false where is_current;

select pg_temp.login('mark');
select is(public.business_activate_campaign(pg_temp.v('camp')), 'active', 'with approvals in place, the campaign goes live');
reset role;

-- --------------------------------------------------------- joining

select pg_temp.login('ana');
select ok(exists (select 1 from public.available_campaigns() x where (x ->> 'campaign_id')::uuid = pg_temp.v('camp')),
  'listeners see the funded campaign');
select throws_ok($$ select public.join_campaign(pg_temp.v('camp'), repeat('0', 64), true, 'US') $$,
  'P0001', 'consent_outdated', 'joining needs consent to the current terms');
select throws_ok(
  $$ select public.join_campaign(pg_temp.v('camp'), (select consent_hash from public.campaign_budgets b
       join public.commercial_campaigns c using (campaign_id) where c.campaign_id = pg_temp.v('camp')), false, 'US') $$,
  'P0001', null, 'joining needs the age confirmation');
reset role;
insert into vals select 'consent', consent_hash from public.commercial_campaigns where campaign_id = pg_temp.v('camp');

select pg_temp.login('ana');
select throws_ok($$ select public.join_campaign(pg_temp.v('camp'), (select value from vals where name = 'consent'), true, 'FR') $$,
  'P0001', 'not_eligible', 'the campaign is only open in the US and Canada');
insert into vals select 'ana_part', public.join_campaign(pg_temp.v('camp'), (select value from vals where name = 'consent'), true, 'us') ->> 'participation_id';
select is(public.join_campaign(pg_temp.v('camp'), (select value from vals where name = 'consent'), true, 'US') ->> 'result',
  'already_joined', 'joining twice keeps the same reservation');
reset role;

select pg_temp.login('mark');
select throws_ok($$ select public.join_campaign(pg_temp.v('camp'), (select value from vals where name = 'consent'), true, 'US') $$,
  'P0001', 'own_campaign', 'people can''t join their own organization''s campaigns');
reset role;
select pg_temp.login('ben');
insert into vals select 'ben_part', public.join_campaign(pg_temp.v('camp'), (select value from vals where name = 'consent'), true, 'CA') ->> 'participation_id';
reset role;
select pg_temp.login('cara');
insert into vals select 'cara_part', public.join_campaign(pg_temp.v('camp'), (select value from vals where name = 'consent'), true, 'US') ->> 'participation_id';
reset role;
select pg_temp.login('nora');
select throws_ok($$ select public.join_campaign(pg_temp.v('camp'), (select value from vals where name = 'consent'), true, 'US') $$,
  'P0001', 'campaign_full', 'a fourth person can''t join a 3-person campaign');
reset role;

select is((select reserved_slots::text || '/' || reserved_minor from public.campaign_budgets where campaign_id = pg_temp.v('camp')),
  '3/3000', 'three funded slots are reserved');
select throws_ok(
  $$ update public.campaign_budgets set reserved_slots = reserved_slots + 1, reserved_minor = reserved_minor + 1000
     where campaign_id = pg_temp.v('camp') $$,
  'P0001', 'budget_exceeded', 'the database itself refuses obligations beyond the funded reward pool');
select throws_ok(
  $$ update public.campaign_budgets set reserved_slots = reserved_slots + 1, reserved_minor = reserved_minor + 1000,
       reward_pool_minor = reward_pool_minor + 100000
     where campaign_id = pg_temp.v('camp') $$,
  '23514', null, 'and more reservations than participants, however much money there is');

-- Reservations expire and their slots come back.
update public.campaign_participations set reservation_expires_at = now() - interval '1 minute'
where participation_id = pg_temp.v('cara_part');
set local role service_role;
select is((public.run_commercial_maintenance() ->> 'expired_reservations')::int, 1, 'maintenance expires the stale reservation');
reset role;
select is((select participation_status from public.campaign_participations where participation_id = pg_temp.v('cara_part')),
  'expired', 'the reservation is marked expired');
select pg_temp.login('nora');
insert into vals select 'nora_part', public.join_campaign(pg_temp.v('camp'), (select value from vals where name = 'consent'), true, 'US') ->> 'participation_id';
select is((select count(*)::int from public.campaign_participations), 1, 'listeners only see their own participations');
reset role;

select pg_temp.login('ben');
select is(public.withdraw_participation(pg_temp.v('ben_part')), 'withdrawn', 'a listener can withdraw');
reset role;
select pg_temp.login('cara');
insert into vals select 'cara_part2', public.join_campaign(pg_temp.v('camp'), (select value from vals where name = 'consent'), true, 'US') ->> 'participation_id';
reset role;
select is((select reserved_slots from public.campaign_budgets where campaign_id = pg_temp.v('camp')), 3,
  'released slots can be taken again');

-- ------------------------------------------------------ submissions

set local role service_role;
select public.register_device(pg_temp.id('ana'), pg_temp.id('ana_phone'), 'Android phone', 'android', null);
select public.register_device(pg_temp.id('nora'), pg_temp.id('nora_phone'), 'Android phone', 'android', null);
select public.register_device(pg_temp.id('cara'), pg_temp.id('cara_phone'), 'Web browser', 'web', null);

select throws_ok(
  $$ select public.submit_campaign_activity(pg_temp.id('ana'), pg_temp.v('ana_part'), pg_temp.id('ana_phone'),
       pg_temp.session('ana-1', 90, 5, 80000, 80000, 80000, 100, 'completed'), '{}'::jsonb) $$,
  'P0001', 'feedback_missing', 'required feedback must be answered');
select is(public.submit_campaign_activity(pg_temp.id('ana'), pg_temp.v('ana_part'), pg_temp.id('ana_phone'),
  pg_temp.session('ana-1', 90, 5, 80000, 80000, 80000, 100, 'completed'), '{"enjoyment": 5}'::jsonb) ->> 'result',
  'accepted', 'a consistent listen that meets the requirements is accepted');
select throws_ok(
  $$ select public.submit_campaign_activity(pg_temp.id('ben'), pg_temp.v('ana_part'), pg_temp.id('ana_phone'),
       pg_temp.session('ana-2', 90, 5, 80000, 80000, 80000, 100, 'completed'), '{"enjoyment": 4}'::jsonb) $$,
  'P0001', 'not_found', 'nobody can submit for someone else''s participation');

select is(public.submit_campaign_activity(pg_temp.id('nora'), pg_temp.v('nora_part'), pg_temp.id('nora_phone'),
  pg_temp.session('nora-1', 110, 90, 20000, 200000, 20000, 10, 'skipped'), '{"enjoyment": 2}'::jsonb) -> 'reason_codes',
  '["completion_below_requirement", "listening_too_short"]'::jsonb, 'a short listen is rejected with the reasons');
select is((select participation_status from public.campaign_participations where participation_id = pg_temp.v('nora_part')),
  'in_progress', 'and can be tried again while the reservation lasts');
select is(public.submit_campaign_activity(pg_temp.id('nora'), pg_temp.v('nora_part'), pg_temp.id('nora_phone'),
  pg_temp.session('nora-2', 85, 40, 40000, 60000, 60000, 100, 'completed', 1.5), '{"enjoyment": 3}'::jsonb) -> 'reason_codes',
  '["speed_outside_range"]'::jsonb, 'playing faster than the campaign allows is rejected');

select is(public.submit_campaign_activity(pg_temp.id('cara'), pg_temp.v('cara_part2'), pg_temp.id('cara_phone'),
  pg_temp.session('cara-1', 90, 5, 80000, 80000, 80000, 100, 'completed', 1.0, array['seek_jump']), '{"enjoyment": 4}'::jsonb) ->> 'result',
  'needs_review', 'a listen with integrity notes goes to a person for review');
reset role;

select is((select committed_slots::text || '/' || committed_minor || '/' || reserved_slots
           from public.campaign_budgets where campaign_id = pg_temp.v('camp')),
  '1/1000/2', 'one reward is committed and two slots stay reserved');
select pg_temp.login('ana');
select is((select amount_minor::text || '/' || withdrawable::text || '/' || commitment_status
           from public.campaign_reward_commitments), '1000/false/committed',
  'Ana sees her $10.00 reward commitment, which can''t be withdrawn');
select is((select (x ->> 'participation_status') from public.my_participations() x), 'approved', 'her participation is approved');
reset role;
select pg_temp.login('olive');
select is((select count(*)::int from public.campaign_participations) + (select count(*)::int from public.campaign_reward_commitments)
          + (select count(*)::int from public.campaign_submissions), 0,
  'the business can''t see who took part, what they submitted or what they''re owed');
select is((public.business_dashboard(pg_temp.v('org')) -> 'activity' ->> 'approved_completions')::int, 1,
  'it sees the totals instead');
reset role;
select throws_ok($$ update public.campaign_reward_commitments set withdrawable = true $$,
  '23514', null, 'even the server can''t make a commitment withdrawable in Phase 5');
select is((select count(*)::int from public.listening_session_assessments where financially_eligible), 0,
  'listening records themselves are still never marked eligible for money');

insert into vals select 'cara_sub', submission_id from public.campaign_submissions where participation_id = pg_temp.v('cara_part2');
select pg_temp.login('rita', 'aal2');
select is(public.admin_review_submission(pg_temp.v('cara_sub'), 'accept', 'Looks fine.'),
  'accepted', 'the reviewer accepts the flagged submission');
select is((select count(*)::int from public.admin_list_participations(pg_temp.v('camp')) where participant_tag ~ '^[a-f0-9]{10}$'),
  5, 'reviewers see pseudonymous participant tags, not identities');
reset role;
select is((select committed_slots from public.campaign_budgets where campaign_id = pg_temp.v('camp')), 2, 'two rewards are committed');

-- --------------------------------------- refunds and disputes (out of order)

set local role service_role;
select is(public.process_payment_event('stripe', jsonb_build_object(
  'id', 'evt_refund_late', 'type', 'charge.refunded', 'created', extract(epoch from now()) + 10,
  'livemode', false, 'payment_intent_id', 'pi_test_1', 'charge_id', 'ch_test_1', 'amount_refunded', 3000, 'currency', 'usd'
)) ->> 'payment_status', 'partially_refunded', 'a refund is applied');
select is(public.process_payment_event('stripe', jsonb_build_object(
  'id', 'evt_refund_early', 'type', 'charge.refunded', 'created', extract(epoch from now()) + 5,
  'livemode', false, 'payment_intent_id', 'pi_test_1', 'amount_refunded', 1000, 'currency', 'usd'
)) ->> 'result', 'processed', 'an older refund event arriving late is accepted');
reset role;
select is((select amount_refunded_minor from public.campaign_orders where order_id = pg_temp.v('order')), 3000::bigint,
  'but it never lowers the refunded amount');
select is((select reward_pool_minor from public.campaign_budgets where campaign_id = pg_temp.v('camp')), 1500::bigint,
  'the refund shrinks the reward pool by its listener share');
select is((select campaign_status from public.commercial_campaigns where campaign_id = pg_temp.v('camp')), 'paused',
  'a pool smaller than what''s owed pauses the campaign');

set local role service_role;
select is(public.process_payment_event('stripe', jsonb_build_object(
  'id', 'evt_dispute_open', 'type', 'charge.dispute.created', 'created', extract(epoch from now()) + 20,
  'livemode', false, 'payment_intent_id', 'pi_test_1', 'dispute_id', 'dp_1', 'dispute_amount', 1000,
  'dispute_status', 'needs_response', 'currency', 'usd'
)) ->> 'payment_status', 'disputed', 'a dispute marks the order disputed');
select is(public.process_payment_event('stripe', jsonb_build_object(
  'id', 'evt_dispute_stale', 'type', 'charge.dispute.updated', 'created', extract(epoch from now()) + 15,
  'livemode', false, 'payment_intent_id', 'pi_test_1', 'dispute_id', 'dp_1', 'dispute_amount', 1000,
  'dispute_status', 'warning_closed', 'currency', 'usd'
)) ->> 'note', 'stale_dispute_update', 'an older dispute update is ignored');
select is(public.process_payment_event('stripe', jsonb_build_object(
  'id', 'evt_dispute_won', 'type', 'charge.dispute.closed', 'created', extract(epoch from now()) + 30,
  'livemode', false, 'payment_intent_id', 'pi_test_1', 'dispute_id', 'dp_1', 'dispute_amount', 1000,
  'dispute_status', 'won', 'currency', 'usd'
)) ->> 'payment_status', 'partially_refunded', 'a won dispute releases the hold');
reset role;
select is((select array_agg(record_type order by budget_record_id) from public.campaign_budget_records
           where order_id = pg_temp.v('order')),
  array['payment_confirmed', 'funding_verified', 'payment_refunded', 'dispute_opened', 'dispute_won'],
  'each money change is recorded once, in order');
select throws_ok($$ update public.campaign_budget_records set amount_minor = 1 $$, '42501', 'append_only',
  'budget records can''t be edited');
select throws_ok($$ delete from public.campaign_budget_records $$, '42501', 'append_only', 'or deleted');

select pg_temp.login('fin', 'aal2');
select is((select matches from public.admin_reconciliation() where order_id = pg_temp.v('order')), true,
  'reconciliation finds the order and its records in agreement');
select is((public.admin_commercial_report() -> 'real' -> 0 ->> 'provider_fees_minor')::bigint, 204::bigint,
  'the commercial report shows provider fees separately');
reset role;

-- ------------------------------------------------------------ sandbox

update private.commercial_flags set enabled = false where flag = 'production_campaigns';
select pg_temp.login('olive');
insert into vals select 'sbx', public.business_save_campaign(pg_temp.v('sandbox_org'), null, jsonb_build_object(
  'campaign_type', 'sponsored_listening', 'campaign_name', 'Sandbox listening',
  'campaign_description', 'A clearly labelled test campaign.', 'starts_at', now() - interval '1 minute',
  'ends_at', now() + interval '5 days', 'maximum_participants', 2, 'reward_per_completion_minor', 500,
  'consent', jsonb_build_object('purpose', 'Testing the campaign flow end to end.')))::text;
select is((select is_sandbox from public.commercial_campaigns where campaign_id = pg_temp.v('sbx')), true,
  'campaigns of a sandbox organization are sandbox campaigns');
select throws_ok($$ select public.business_sandbox_pay(pg_temp.v('camp')) $$, 'P0001', null,
  'sandbox funding can''t pay for a real campaign');
reset role;
set local role service_role;
select lives_ok($$ select public.dev_approve_sandbox_campaign(pg_temp.v('sbx')) $$, 'the dev seed can approve sandbox campaigns');
select throws_ok($$ select public.dev_approve_sandbox_campaign(pg_temp.v('camp')) $$, 'P0001', 'not_found',
  'but never a real one');
reset role;
select pg_temp.login('olive');
select lives_ok($$ select public.business_accept_terms(pg_temp.v('sandbox_org'), 'business-terms-2026-11-draft') $$,
  'the sandbox organization accepts the terms');
select is(public.business_sandbox_pay(pg_temp.v('sbx')) ->> 'sandbox', 'true', 'sandbox funding pays for the test campaign');
select is(public.business_activate_campaign(pg_temp.v('sbx')), 'active',
  'a sandbox campaign can go live in development, even with production campaigns off');
reset role;
select is((select is_sandbox::text || '/' || provider || '/' || (funding_verified_at is not null)::text
           from public.campaign_orders where campaign_id = pg_temp.v('sbx')), 'true/sandbox/true',
  'its order is marked sandbox');
select pg_temp.login('fin', 'aal2');
select throws_ok($$ select public.admin_verify_funding((select order_id from public.campaign_orders where campaign_id = pg_temp.v('sbx'))) $$,
  'P0001', 'invalid_state', 'sandbox orders never go through real funding verification');
select is(jsonb_array_length(public.admin_commercial_report() -> 'sandbox'), 1, 'sandbox money is reported separately');
select ok(not exists (select 1 from jsonb_array_elements(public.admin_commercial_report() -> 'real') x
                      where (x ->> 'is_sandbox')::boolean), 'and never as real revenue');
reset role;

select pg_temp.login('ana');
select is((select (x ->> 'is_sandbox')::boolean from public.available_campaigns() x
           where (x ->> 'campaign_id')::uuid = pg_temp.v('sbx')), true, 'listeners see the sandbox campaign, labelled as sandbox');
insert into vals select 'ana_sbx', public.join_campaign(pg_temp.v('sbx'),
  (select x ->> 'consent_hash' from public.available_campaigns() x where (x ->> 'campaign_id')::uuid = pg_temp.v('sbx')),
  true, 'US') ->> 'participation_id';
reset role;
set local role service_role;
-- (A second device, so this listen doesn't overlap her earlier one.)
select public.register_device(pg_temp.id('ana'), pg_temp.id('ana_laptop'), 'Linux computer', 'linux', null);
select is(public.submit_campaign_activity(pg_temp.id('ana'), pg_temp.v('ana_sbx'), pg_temp.id('ana_laptop'),
  pg_temp.session('ana-sbx', 80, 2, 70000, 70000, 70000, 100, 'completed'), '{}'::jsonb) - 'submission_id',
  '{"result": "accepted", "currency": "USD", "is_sandbox": true, "reason_codes": [], "reward_minor": 500,
    "attempts_left": 0, "participation_status": "approved"}'::jsonb,
  'a sandbox completion is accepted and says it is sandbox');
reset role;
select is((select is_sandbox::text || '/' || withdrawable::text from public.campaign_reward_commitments
           where participation_id = pg_temp.v('ana_sbx')), 'true/false', 'its commitment is sandbox and not withdrawable');

-- Research campaigns can be questions only (no listening step).
select pg_temp.login('olive');
insert into vals select 'research', public.business_save_campaign(pg_temp.v('sandbox_org'), null, jsonb_build_object(
  'campaign_type', 'commercial_research', 'campaign_name', 'Sandbox research',
  'campaign_description', 'Two quick questions about your listening.', 'starts_at', now() - interval '1 minute',
  'ends_at', now() + interval '5 days', 'maximum_participants', 2, 'reward_per_completion_minor', 300,
  'feedback_questions', jsonb_build_array(
    jsonb_build_object('id', 'when', 'kind', 'single_choice', 'prompt', 'When do you listen most?',
      'options', jsonb_build_array('Mornings', 'Evenings')),
    jsonb_build_object('id', 'mood', 'kind', 'scale', 'prompt', 'Does music lift your mood?', 'scale_max', 5)),
  'consent', jsonb_build_object('purpose', 'Learning how music fits into everyday life.')))::text;
reset role;
set local role service_role;
select public.dev_approve_sandbox_campaign(pg_temp.v('research'));
reset role;
select pg_temp.login('olive');
select public.business_sandbox_pay(pg_temp.v('research'));
select public.business_activate_campaign(pg_temp.v('research'));
reset role;
select is((select consent -> 'data_collected' from public.commercial_campaigns where campaign_id = pg_temp.v('research')),
  '["eligibility_confirmation", "feedback_answers"]'::jsonb, 'a questions-only campaign collects no listening summary');
select pg_temp.login('cara');
insert into vals select 'cara_research', public.join_campaign(pg_temp.v('research'),
  (select x ->> 'consent_hash' from public.available_campaigns() x where (x ->> 'campaign_id')::uuid = pg_temp.v('research')),
  true, 'US') ->> 'participation_id';
reset role;
set local role service_role;
select throws_ok(
  $$ select public.submit_campaign_activity(pg_temp.id('cara'), pg_temp.v('cara_research'), null, null,
       '{"when": "Afternoons", "mood": 4}'::jsonb) $$,
  'P0001', 'invalid_field', 'answers must be one of the offered choices');
select throws_ok(
  $$ select public.submit_campaign_activity(pg_temp.id('cara'), pg_temp.v('cara_research'), null, null,
       '{"when": "Evenings", "mood": 9}'::jsonb) $$,
  'P0001', 'invalid_field', 'and inside the scale');
select is(public.submit_campaign_activity(pg_temp.id('cara'), pg_temp.v('cara_research'), null, null,
  '{"when": "Evenings", "mood": 4}'::jsonb) ->> 'result', 'accepted',
  'answering a questions-only campaign is accepted without any listening data');
reset role;
select is((select listening_submission_id from public.campaign_submissions where participation_id = pg_temp.v('cara_research')),
  null, 'and no listening record is attached');

-- Sandbox stops existing in production.
update private.deployment_settings set environment = 'production';
select pg_temp.login('cara');
select ok(not exists (select 1 from public.available_campaigns() x where (x ->> 'is_sandbox')::boolean),
  'production never shows sandbox campaigns');
select throws_ok(
  $$ select public.join_campaign(pg_temp.v('sbx'), (select consent_hash from public.commercial_campaigns
       where campaign_id = pg_temp.v('sbx')), true, 'US') $$,
  'P0001', 'campaign_unavailable', 'or lets anyone join them');
reset role;
select pg_temp.login('olive');
select throws_ok($$ select public.business_sandbox_pay(pg_temp.v('sbx')) $$, 'P0001', 'sandbox_unavailable',
  'or accepts sandbox payments');
reset role;
set local role service_role;
select throws_ok($$ select public.dev_approve_sandbox_campaign(pg_temp.v('sbx')) $$, 'P0001', 'development_only',
  'and the dev seed refuses');
reset role;
update private.deployment_settings set environment = 'development';

-- ------------------------------------------------------------ partners

set local role service_role;
select is(public.record_partner_conversion('bitlabs', 'mb_x', 'tx_1', 'complete', 120, 'USD') ->> 'result', 'disabled',
  'partner callbacks are ignored while the partner is switched off');
reset role;
select pg_temp.login('ana');
select throws_ok($$ select public.my_partner_identity('bitlabs') $$, 'P0001', 'partner_unavailable',
  'and listeners get no partner id');
reset role;
update private.commercial_flags set enabled = true where flag = 'partner_bitlabs';
update private.partner_configs set partner_status = 'enabled', terms_verified_at = now() where provider = 'bitlabs';
select pg_temp.login('ana');
insert into vals select 'ana_pid', public.my_partner_identity('bitlabs');
select ok((select value from vals where name = 'ana_pid') ~ '^mb_[a-f0-9]{24}$', 'partners see a random id, not the account');
reset role;
set local role service_role;
select is(public.record_partner_conversion('bitlabs', (select value from vals where name = 'ana_pid'), 'tx_1', 'complete', 120, 'USD') ->> 'result',
  'stored', 'a verified callback is recorded');
select is(public.record_partner_conversion('bitlabs', (select value from vals where name = 'ana_pid'), 'tx_1', 'complete', 120, 'USD') ->> 'result',
  'duplicate', 'a repeated callback is recorded once');
select is(public.record_partner_conversion('bitlabs', (select value from vals where name = 'ana_pid'), 'tx_1', 'reconciliation', 0, 'USD') ->> 'status',
  'reversed', 'a reconciliation reverses it');
select is(public.record_partner_conversion('bitlabs', (select value from vals where name = 'ana_pid'), 'tx_1', 'complete', 120, 'USD') ->> 'result',
  'duplicate', 'and a reversed conversion stays reversed');
select is(public.record_partner_conversion('bitlabs', 'mb_nobody', 'tx_2', 'complete', 120, 'USD') ->> 'result',
  'unknown_user', 'unknown partner ids are refused');
reset role;
select pg_temp.login('ana');
select is((select conversion_status from public.partner_conversions), 'reversed', 'Ana sees her activity status');
select throws_ok($$ select revenue_minor from public.partner_conversions $$, '42501', null,
  'but not the publisher revenue');
reset role;

-- --------------------------------------------------------------- audit

select pg_temp.login('olive');
select ok((select count(*) from public.business_audit_log(pg_temp.v('org'))) >= 10, 'owners see their organization''s activity log');
select ok(not exists (select 1 from public.business_audit_log(pg_temp.v('org')) where actor_role in
  ('moneybeats_admin', 'campaign_reviewer', 'finance_admin')), 'with MoneyBeats staff shown only as "moneybeats_staff"');
reset role;
select pg_temp.login('ivy');
select throws_ok($$ select * from public.business_audit_log(pg_temp.v('org')) $$, 'P0001', 'forbidden',
  'analysts can''t read the activity log');
reset role;
select throws_ok($$ delete from private.commercial_audit_events $$, '42501', 'append_only', 'audit events can''t be deleted');
select ok(exists (select 1 from private.commercial_audit_events where action_type = 'funding_verified'
                  and actor_role = 'finance_admin'), 'staff actions are audited with their role');

-- --------------------------------------------------- account deletion

delete from auth.users where id = pg_temp.id('ana');
select is((select committed_slots::text || '/' || committed_minor from public.campaign_budgets where campaign_id = pg_temp.v('camp')),
  '1/1000', 'deleting an account reverses its commitment and keeps the budget consistent');
select ok(exists (select 1 from public.campaign_budget_records where campaign_id = pg_temp.v('camp')
                  and record_type = 'commitment_reversed'), 'the reversal is recorded');

select * from finish();
rollback;
