-- MoneyBeats Phase 5, part 5: partner integrations, reporting and the
-- development sandbox.
--
-- Partner activities (BitLabs first) are prepared but switched off. When
-- active, conversions are only recorded from verified server-to-server
-- callbacks, never from a client SDK, and in Phase 5 they create no
-- listener rewards at all. Rewarded advertising is never cash-convertible.
--
-- Reports only use recorded data. Sandbox figures are always reported
-- separately and labelled, so they can't be mistaken for real revenue.

-- ------------------------------------------------------------ partners

create table private.partner_configs (
  provider text primary key,
  partner_status text not null default 'prepared',
  sandbox boolean not null default true,
  terms_verified_at timestamptz,
  terms_note text not null default '',
  publisher_account_reference text,
  updated_by uuid references auth.users (id) on delete set null,
  updated_at timestamptz not null default now(),
  constraint partner_provider check (provider in ('bitlabs')),
  constraint partner_status check (partner_status in ('prepared', 'enabled', 'disabled')),
  constraint partner_enabled_needs_terms check (partner_status <> 'enabled' or terms_verified_at is not null)
);

insert into private.partner_configs (provider, terms_note) values (
  'bitlabs',
  'Prepared only. Before enabling: verify BitLabs'' current publisher terms allow MoneyBeats'' model, obtain an '
  || 'approved publisher account, review app store rules, and configure the server-to-server callback secret.'
);

-- Partners see a random id per person, never the account id or email.
create table private.partner_identities (
  user_id uuid not null references auth.users (id) on delete cascade,
  provider text not null,
  partner_uid text not null unique,
  created_at timestamptz not null default now(),
  primary key (user_id, provider)
);

create table public.partner_conversions (
  conversion_id uuid primary key default gen_random_uuid(),
  provider text not null,
  external_transaction_id text not null,
  user_id uuid not null references auth.users (id) on delete cascade,
  activity_reference text,
  conversion_type text not null,
  revenue_minor bigint not null default 0,
  currency text not null default 'USD',
  conversion_status text not null,
  is_sandbox boolean not null default false,
  settlement_id uuid,
  received_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint partner_conversions_unique unique (provider, external_transaction_id),
  constraint partner_conversions_provider check (provider in ('bitlabs')),
  constraint partner_conversions_type check (conversion_type in ('complete', 'screenout', 'start_bonus', 'reconciliation', 'other')),
  constraint partner_conversions_status check (conversion_status in ('pending', 'confirmed', 'reversed', 'rejected')),
  constraint partner_conversions_revenue check (revenue_minor between 0 and 1000000),
  constraint partner_conversions_currency check (currency ~ '^[A-Z]{3}$'),
  constraint partner_conversions_lengths check (
    char_length(external_transaction_id) between 1 and 128 and coalesce(char_length(activity_reference), 0) <= 128
  )
);

create index partner_conversions_user on public.partner_conversions (user_id, received_at desc);

create table private.partner_settlements (
  settlement_id uuid primary key default gen_random_uuid(),
  provider text not null,
  period_start date not null,
  period_end date not null,
  amount_minor bigint not null,
  currency text not null,
  provider_reference text,
  note text,
  recorded_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint settlements_period check (period_end >= period_start),
  constraint settlements_amount check (amount_minor >= 0)
);

create or replace function private.partner_active(p_provider text)
returns boolean
language sql
stable
set search_path = ''
as $$
  select private.flag('partner_' || p_provider)
    and coalesce((select partner_status = 'enabled' from private.partner_configs where provider = p_provider), false);
$$;

-- The caller's partner id (created on first use), only while the partner is
-- active.
create or replace function public.my_partner_identity(p_provider text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
  pid text;
begin
  if not private.partner_active(p_provider) then
    perform private.fail('partner_unavailable');
  end if;
  insert into private.partner_identities (user_id, provider, partner_uid)
  values (uid, p_provider, 'mb_' || encode(extensions.gen_random_bytes(12), 'hex'))
  on conflict (user_id, provider) do nothing;
  select partner_uid into pid from private.partner_identities where user_id = uid and provider = p_provider;
  return pid;
end;
$$;

-- Records one verified partner callback (server only). Status only moves
-- forward: pending -> confirmed -> reversed. Replays return 'duplicate'.
create or replace function public.record_partner_conversion(
  p_provider text,
  p_partner_uid text,
  p_transaction_id text,
  p_type text,
  p_revenue_minor bigint,
  p_currency text,
  p_activity text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  cfg private.partner_configs;
  uid uuid;
  existing public.partner_conversions;
  next_status text;
begin
  select * into cfg from private.partner_configs where provider = p_provider;
  if not private.partner_active(p_provider) then
    return jsonb_build_object('result', 'disabled');
  end if;
  select user_id into uid from private.partner_identities where provider = p_provider and partner_uid = p_partner_uid;
  if uid is null then
    return jsonb_build_object('result', 'unknown_user');
  end if;
  next_status := case when p_type = 'reconciliation' then 'reversed' else 'confirmed' end;

  select * into existing from public.partner_conversions
  where provider = p_provider and external_transaction_id = p_transaction_id
  for update;
  if found then
    if existing.user_id <> uid then
      return jsonb_build_object('result', 'rejected', 'reason', 'user_mismatch');
    end if;
    if existing.conversion_status = next_status or existing.conversion_status = 'reversed' then
      return jsonb_build_object('result', 'duplicate');
    end if;
    update public.partner_conversions set conversion_status = next_status, updated_at = now()
    where conversion_id = existing.conversion_id;
    perform private.audit(null, 'partner_provider', null, 'partner_conversion_' || next_status, 'partner_conversion',
      existing.conversion_id::text, jsonb_build_object('provider', p_provider));
    return jsonb_build_object('result', 'updated', 'status', next_status);
  end if;

  insert into public.partner_conversions (
    provider, external_transaction_id, user_id, activity_reference, conversion_type, revenue_minor,
    currency, conversion_status, is_sandbox
  ) values (
    p_provider, p_transaction_id, uid, p_activity, p_type, greatest(coalesce(p_revenue_minor, 0), 0),
    upper(coalesce(p_currency, 'USD')), next_status, cfg.sandbox
  ) returning * into existing;
  perform private.audit(null, 'partner_provider', null, 'partner_conversion_recorded', 'partner_conversion',
    existing.conversion_id::text, jsonb_build_object('provider', p_provider, 'type', p_type, 'sandbox', cfg.sandbox));
  return jsonb_build_object('result', 'stored', 'status', next_status);
end;
$$;

create or replace function public.admin_partner_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'finance_admin']);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'provider', cfg.provider,
      'partner_status', cfg.partner_status,
      'flag_enabled', private.flag('partner_' || cfg.provider),
      'active', private.partner_active(cfg.provider),
      'sandbox', cfg.sandbox,
      'terms_verified_at', cfg.terms_verified_at,
      'terms_note', cfg.terms_note,
      'publisher_account_reference', cfg.publisher_account_reference,
      'conversions', (
        select coalesce(jsonb_object_agg(x.conversion_status, jsonb_build_object('count', x.n, 'revenue_minor', x.revenue)), '{}'::jsonb)
        from (select conversion_status, count(*) as n, sum(revenue_minor) as revenue
              from public.partner_conversions where provider = cfg.provider group by conversion_status) x
      ),
      'settlements', (
        select coalesce(jsonb_agg(jsonb_build_object(
          'settlement_id', s.settlement_id, 'period_start', s.period_start, 'period_end', s.period_end,
          'amount_minor', s.amount_minor, 'currency', s.currency, 'provider_reference', s.provider_reference,
          'created_at', s.created_at) order by s.period_end desc), '[]'::jsonb)
        from private.partner_settlements s where s.provider = cfg.provider
      )
    ))
    from private.partner_configs cfg
  ), '[]'::jsonb);
end;
$$;

create or replace function public.admin_update_partner_config(
  p_provider text,
  p_status text,
  p_sandbox boolean,
  p_terms_note text,
  p_publisher_reference text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin']);
  v_note text := private.clean_paragraphs(p_terms_note, 'terms_note', 10, 1000);
begin
  if p_status not in ('prepared', 'enabled', 'disabled') then
    perform private.fail('invalid_field', 'status');
  end if;
  update private.partner_configs set
    partner_status = p_status,
    sandbox = coalesce(p_sandbox, sandbox),
    terms_note = v_note,
    terms_verified_at = case when p_status = 'enabled' then coalesce(terms_verified_at, now()) else terms_verified_at end,
    publisher_account_reference = coalesce(private.clean_text(p_publisher_reference, 'publisher_reference', 0, 100),
                                           publisher_account_reference),
    updated_by = auth.uid(),
    updated_at = now()
  where provider = p_provider;
  if not found then
    perform private.fail('not_found', 'provider');
  end if;
  perform private.audit(auth.uid(), actor_role, null, 'partner_config_changed', 'partner', p_provider,
    jsonb_build_object('status', p_status, 'sandbox', p_sandbox));
end;
$$;

create or replace function public.admin_record_partner_settlement(
  p_provider text,
  p_period_start date,
  p_period_end date,
  p_amount_minor bigint,
  p_currency text,
  p_reference text,
  p_note text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin', 'finance_admin']);
  sid uuid;
begin
  insert into private.partner_settlements (
    provider, period_start, period_end, amount_minor, currency, provider_reference, note, recorded_by
  ) values (
    p_provider, p_period_start, p_period_end, p_amount_minor, upper(p_currency),
    private.clean_text(p_reference, 'reference', 0, 100), private.clean_paragraphs(p_note, 'note', 0, 500), auth.uid()
  ) returning settlement_id into sid;
  update public.partner_conversions set settlement_id = sid, updated_at = now()
  where provider = p_provider and conversion_status = 'confirmed' and settlement_id is null
    and received_at >= p_period_start and received_at < p_period_end + 1;
  perform private.audit(auth.uid(), actor_role, null, 'partner_settlement_recorded', 'partner_settlement', sid::text,
    jsonb_build_object('provider', p_provider, 'amount_minor', p_amount_minor));
  return sid;
exception
  when check_violation then
    perform private.fail('invalid_field', 'settlement');
    return null;
end;
$$;

-- ---------------------------------------------------- business reports

create or replace function private.money_summary(p_org uuid, p_sandbox boolean)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'currency', t.currency,
    'campaign_purchases', t.purchases,
    'total_paid_minor', t.paid,
    'refunds_minor', t.refunded,
    'disputed_minor', t.disputed,
    'unsettled_minor', t.unsettled,
    'verified_funding_minor', t.verified,
    'allocated_reward_funding_minor', t.pool,
    'available_funding_minor', t.available,
    'reserved_rewards_minor', t.reserved,
    'committed_rewards_minor', t.committed,
    'service_allocation_minor', t.service
  ) order by t.currency), '[]'::jsonb)
  from (
    select b.currency,
           (select count(*) from public.campaign_orders o
            where o.organization_id = p_org and o.currency = b.currency and o.amount_paid_minor > 0
              and o.is_sandbox = p_sandbox and o.needs_attention is null) as purchases,
           sum(b.confirmed_payments_minor) as paid,
           sum(b.refunded_minor) as refunded,
           sum(b.disputed_minor) as disputed,
           sum(b.unsettled_payments_minor) as unsettled,
           sum(b.verified_funding_minor) as verified,
           sum(b.reward_pool_minor) as pool,
           sum(greatest(b.reward_pool_minor - b.held_minor - b.reserved_minor - b.committed_minor, 0)) as available,
           sum(b.reserved_minor) as reserved,
           sum(b.committed_minor) as committed,
           sum(b.service_fee_minor) as service
    from public.campaign_budgets b
    where b.organization_id = p_org and b.is_sandbox = p_sandbox
    group by b.currency
  ) t;
$$;

-- The business dashboard: real recorded figures only. Sandbox figures are
-- returned separately.
create or replace function public.business_dashboard(p_org uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  org public.organizations;
begin
  perform private.require_org_role(p_org, array['owner', 'manager', 'analyst']);
  select * into org from public.organizations where organization_id = p_org;
  return jsonb_build_object(
    'organization', jsonb_build_object(
      'organization_id', org.organization_id, 'organization_name', org.organization_name,
      'verification_status', org.verification_status, 'is_sandbox', org.is_sandbox,
      'review_note', org.review_note
    ),
    'money', private.money_summary(p_org, org.is_sandbox),
    'campaigns_by_status', coalesce((
      select jsonb_object_agg(campaign_status, n) from (
        select campaign_status, count(*) as n from public.commercial_campaigns
        where organization_id = p_org group by campaign_status
      ) x
    ), '{}'::jsonb),
    'active_campaigns', (select count(*) from public.commercial_campaigns
                         where organization_id = p_org and campaign_status = 'active'),
    'activity', (
      select jsonb_build_object(
        'participants_joined', count(distinct p.participation_id),
        'completed_activities', count(s.submission_id),
        'approved_completions', count(s.submission_id) filter (where s.assessment_status = 'accepted'),
        'rejected_attempts', count(s.submission_id) filter (where s.assessment_status = 'rejected'),
        'in_review', count(s.submission_id) filter (where s.assessment_status = 'needs_review')
      )
      from public.campaign_participations p
      join public.commercial_campaigns c on c.campaign_id = p.campaign_id
      left join public.campaign_submissions s on s.participation_id = p.participation_id
      where c.organization_id = p_org
    ),
    'campaigns', coalesce((
      select jsonb_agg(jsonb_build_object(
        'campaign_id', c.campaign_id,
        'campaign_name', c.campaign_name,
        'campaign_type', c.campaign_type,
        'campaign_status', c.campaign_status,
        'is_sandbox', c.is_sandbox,
        'reward_per_completion_minor', c.reward_per_completion_minor,
        'currency', c.currency,
        'maximum_participants', c.maximum_participants,
        'reserved_slots', coalesce(b.reserved_slots, 0),
        'committed_slots', coalesce(b.committed_slots, 0),
        'completion_rate', case when c.maximum_participants > 0
                                then round(100.0 * coalesce(b.committed_slots, 0) / c.maximum_participants, 1) end,
        'starts_at', c.starts_at,
        'ends_at', c.ends_at
      ) order by c.created_at desc)
      from public.commercial_campaigns c
      left join public.campaign_budgets b on b.campaign_id = c.campaign_id
      where c.organization_id = p_org and c.campaign_status <> 'archived'
    ), '[]'::jsonb)
  );
end;
$$;

-- Activity over time (day, week or month buckets) for an organization or
-- one of its campaigns. Counts and amounts only, no personal data.
create or replace function public.business_report(
  p_org uuid,
  p_campaign uuid default null,
  p_granularity text default 'day',
  p_from timestamptz default null,
  p_to timestamptz default null
)
returns table (
  bucket_start timestamptz,
  participants_joined bigint,
  submissions bigint,
  approved_completions bigint,
  rejected_attempts bigint,
  in_review bigint,
  committed_rewards_minor bigint,
  payments_minor bigint,
  refunds_minor bigint
)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  unit text := case when p_granularity in ('day', 'week', 'month') then p_granularity else 'day' end;
  from_ts timestamptz := coalesce(p_from, now() - interval '90 days');
  to_ts timestamptz := coalesce(p_to, now() + interval '1 day');
begin
  perform private.require_org_role(p_org, array['owner', 'manager', 'analyst']);
  if p_campaign is not null and private.campaign_org(p_campaign) is distinct from p_org then
    perform private.fail('not_found', 'campaign');
  end if;
  if to_ts - from_ts > interval '800 days' then
    perform private.fail('invalid_field', 'range');
  end if;
  return query
    with buckets as (
      select generate_series(date_trunc(unit, from_ts), date_trunc(unit, to_ts), ('1 ' || unit)::interval) as b
    ),
    campaigns as (
      select campaign_id from public.commercial_campaigns
      where organization_id = p_org and (p_campaign is null or campaign_id = p_campaign)
    )
    select bk.b,
      (select count(*) from public.campaign_participations p
       where p.campaign_id in (select campaign_id from campaigns) and date_trunc(unit, p.created_at) = bk.b),
      (select count(*) from public.campaign_submissions s
       where s.campaign_id in (select campaign_id from campaigns) and date_trunc(unit, s.submitted_at) = bk.b),
      (select count(*) from public.campaign_submissions s
       where s.campaign_id in (select campaign_id from campaigns) and s.assessment_status = 'accepted'
         and date_trunc(unit, s.submitted_at) = bk.b),
      (select count(*) from public.campaign_submissions s
       where s.campaign_id in (select campaign_id from campaigns) and s.assessment_status = 'rejected'
         and date_trunc(unit, s.submitted_at) = bk.b),
      (select count(*) from public.campaign_submissions s
       where s.campaign_id in (select campaign_id from campaigns) and s.assessment_status = 'needs_review'
         and date_trunc(unit, s.submitted_at) = bk.b),
      (select coalesce(sum(r.amount_minor), 0)::bigint from public.campaign_budget_records r
       where r.campaign_id in (select campaign_id from campaigns) and r.record_type = 'reward_committed'
         and date_trunc(unit, r.created_at) = bk.b),
      (select coalesce(sum(r.amount_minor), 0)::bigint from public.campaign_budget_records r
       where r.campaign_id in (select campaign_id from campaigns) and r.record_type = 'payment_confirmed'
         and date_trunc(unit, r.created_at) = bk.b),
      (select coalesce(sum(r.amount_minor), 0)::bigint from public.campaign_budget_records r
       where r.campaign_id in (select campaign_id from campaigns) and r.record_type = 'payment_refunded'
         and date_trunc(unit, r.created_at) = bk.b)
    from buckets bk
    order by bk.b;
end;
$$;

-- Aggregated answers to a campaign's questions. Free-text answers are only
-- shown once enough people answered that no single answer stands out.
create or replace function public.business_feedback_summary(p_campaign uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  c public.commercial_campaigns;
  q jsonb;
  out_items jsonb := '[]'::jsonb;
  answered integer;
  min_for_text constant integer := 5;
begin
  select * into c from public.commercial_campaigns where campaign_id = p_campaign;
  if not found then
    perform private.fail('not_found', 'campaign');
  end if;
  perform private.require_org_role(c.organization_id, array['owner', 'manager', 'analyst']);
  for q in select * from jsonb_array_elements(c.feedback_questions) loop
    select count(*) into answered from public.campaign_submissions s
    where s.campaign_id = p_campaign and s.assessment_status = 'accepted' and s.feedback ? (q ->> 'id');
    out_items := out_items || jsonb_build_object(
      'id', q ->> 'id',
      'prompt', q ->> 'prompt',
      'kind', q ->> 'kind',
      'responses', answered,
      'choices', case when q ->> 'kind' = 'single_choice' then (
        select coalesce(jsonb_object_agg(x.answer, x.n), '{}'::jsonb) from (
          select s.feedback ->> (q ->> 'id') as answer, count(*) as n
          from public.campaign_submissions s
          where s.campaign_id = p_campaign and s.assessment_status = 'accepted' and s.feedback ? (q ->> 'id')
          group by 1
        ) x) end,
      'average', case when q ->> 'kind' = 'scale' then (
        select round(avg((s.feedback ->> (q ->> 'id'))::numeric), 2)
        from public.campaign_submissions s
        where s.campaign_id = p_campaign and s.assessment_status = 'accepted' and s.feedback ? (q ->> 'id')) end,
      'texts', case when q ->> 'kind' = 'text' and answered >= min_for_text then (
        select coalesce(jsonb_agg(t.answer), '[]'::jsonb) from (
          select s.feedback ->> (q ->> 'id') as answer
          from public.campaign_submissions s
          where s.campaign_id = p_campaign and s.assessment_status = 'accepted' and s.feedback ? (q ->> 'id')
          order by md5(s.submission_id::text) limit 200
        ) t) end,
      'texts_hidden_until', case when q ->> 'kind' = 'text' and answered < min_for_text then min_for_text end
    );
  end loop;
  return jsonb_build_object('campaign_id', p_campaign, 'is_sandbox', c.is_sandbox, 'questions', out_items);
end;
$$;

-- ------------------------------------------------------- staff reports

create or replace function public.admin_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin', 'campaign_reviewer', 'finance_admin']);
begin
  return jsonb_build_object(
    'your_roles', (select jsonb_agg(role) from private.platform_roles where user_id = auth.uid() and revoked_at is null),
    'environment', private.environment(),
    'organizations_pending', (select count(*) from public.organizations where verification_status = 'pending_review'),
    'campaigns_in_review', (select count(*) from public.commercial_campaigns where campaign_status = 'submitted_for_review'),
    'orders_awaiting_verification', (select count(*) from public.campaign_orders
      where amount_paid_minor > 0 and funding_verified_at is null and needs_attention is null and not is_sandbox),
    'orders_needing_attention', (select count(*) from public.campaign_orders where needs_attention is not null),
    'submissions_in_review', (select count(*) from public.campaign_submissions where assessment_status = 'needs_review'),
    'unmatched_payment_events', (select count(*) from private.payment_events where processing_status in ('unmatched', 'rejected')),
    'flags', (select jsonb_object_agg(flag, enabled) from private.commercial_flags),
    'terms', to_jsonb(private.current_terms())
  );
end;
$$;

-- MoneyBeats' own commercial figures. Gross revenue, reward allocation,
-- provider fees and the service allocation are shown separately; operating
-- expenses aren't recorded here, so no profit figure is claimed.
create or replace function public.admin_commercial_report(p_from timestamptz default null, p_to timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'finance_admin']);
  return (
    select jsonb_build_object(
      'real', coalesce(jsonb_agg(row_to_json(t)) filter (where not t.is_sandbox), '[]'::jsonb),
      'sandbox', coalesce(jsonb_agg(row_to_json(t)) filter (where t.is_sandbox), '[]'::jsonb),
      'note', 'Operating expenses and taxes are not recorded here, so this is not a profit figure.'
    )
    from (
      select o.is_sandbox, o.currency,
             count(*) filter (where o.amount_paid_minor > 0) as paid_orders,
             coalesce(sum(o.amount_paid_minor), 0) as gross_payments_minor,
             coalesce(sum(o.amount_paid_minor) filter (where o.funding_verified_at is not null), 0) as verified_minor,
             coalesce(sum(o.amount_refunded_minor), 0) as refunds_minor,
             coalesce(sum(o.amount_dispute_lost_minor), 0) as disputes_lost_minor,
             coalesce(sum(o.amount_disputed_minor), 0) as disputes_open_minor,
             coalesce(sum(o.provider_fee_minor), 0) as provider_fees_minor,
             (select coalesce(sum(b.reward_pool_minor), 0) from public.campaign_budgets b
              where b.is_sandbox = o.is_sandbox and b.currency = o.currency) as reward_allocation_minor,
             (select coalesce(sum(b.committed_minor), 0) from public.campaign_budgets b
              where b.is_sandbox = o.is_sandbox and b.currency = o.currency) as committed_rewards_minor,
             (select coalesce(sum(b.service_fee_minor), 0) from public.campaign_budgets b
              where b.is_sandbox = o.is_sandbox and b.currency = o.currency) as service_allocation_minor
      from public.campaign_orders o
      where (p_from is null or o.created_at >= p_from) and (p_to is null or o.created_at < p_to)
        and o.needs_attention is null
      group by o.is_sandbox, o.currency
    ) t
  );
end;
$$;

-- ------------------------------------------------------- dev sandbox

-- Development only: approves a sandbox campaign (used by the sandbox seed
-- script, tool/sandbox_seed.ts). Refuses anywhere but a development
-- database and for anything but sandbox campaigns.
create or replace function public.dev_approve_sandbox_campaign(p_campaign uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.commercial_campaigns;
begin
  if private.environment() <> 'development' then
    perform private.fail('development_only');
  end if;
  select * into c from public.commercial_campaigns where campaign_id = p_campaign for update;
  if not found or not c.is_sandbox then
    perform private.fail('not_found', 'sandbox_campaign');
  end if;
  if c.campaign_status = 'draft' then
    perform private.set_campaign_status(p_campaign, 'submitted_for_review', null, 'system', 'sandbox_seed');
  end if;
  update public.commercial_campaigns set approved_at = now(), review_note = 'Sandbox seed: approved automatically.',
    approved_terms = jsonb_build_object('pricing_policy_version', c.pricing_policy_version,
      'total_price_minor', c.total_price_minor, 'consent_hash', c.consent_hash, 'sandbox_seed', true)
  where campaign_id = p_campaign;
  perform private.set_campaign_status(p_campaign, 'approved', null, 'system', 'sandbox_seed');
end;
$$;

-- ------------------------------------------------------------- policies

alter table public.partner_conversions enable row level security;

create policy "Partner conversions: read your own"
  on public.partner_conversions for select to authenticated
  using ((select auth.uid()) = user_id);

revoke all on table public.partner_conversions from anon, authenticated;
-- People see their own activity status, not the publisher revenue.
grant select (conversion_id, provider, activity_reference, conversion_type, conversion_status, received_at)
  on table public.partner_conversions to authenticated;

-- ---------------------------------------------------------------- grants

revoke all on function public.my_partner_identity(text) from public, anon;
revoke all on function public.admin_partner_overview() from public, anon;
revoke all on function public.admin_update_partner_config(text, text, boolean, text, text) from public, anon;
revoke all on function public.admin_record_partner_settlement(text, date, date, bigint, text, text, text) from public, anon;
revoke all on function public.business_dashboard(uuid) from public, anon;
revoke all on function public.business_report(uuid, uuid, text, timestamptz, timestamptz) from public, anon;
revoke all on function public.business_feedback_summary(uuid) from public, anon;
revoke all on function public.admin_overview() from public, anon;
revoke all on function public.admin_commercial_report(timestamptz, timestamptz) from public, anon;
grant execute on function public.my_partner_identity(text) to authenticated;
grant execute on function public.admin_partner_overview() to authenticated;
grant execute on function public.admin_update_partner_config(text, text, boolean, text, text) to authenticated;
grant execute on function public.admin_record_partner_settlement(text, date, date, bigint, text, text, text) to authenticated;
grant execute on function public.business_dashboard(uuid) to authenticated;
grant execute on function public.business_report(uuid, uuid, text, timestamptz, timestamptz) to authenticated;
grant execute on function public.business_feedback_summary(uuid) to authenticated;
grant execute on function public.admin_overview() to authenticated;
grant execute on function public.admin_commercial_report(timestamptz, timestamptz) to authenticated;

revoke all on function public.record_partner_conversion(text, text, text, text, bigint, text, text) from public, anon, authenticated;
revoke all on function public.dev_approve_sandbox_campaign(uuid) from public, anon, authenticated;
grant execute on function public.record_partner_conversion(text, text, text, text, bigint, text, text) to service_role;
grant execute on function public.dev_approve_sandbox_campaign(uuid) to service_role;
