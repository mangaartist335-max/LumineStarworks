-- MoneyBeats Phase 5, part 3: campaign orders, payments and funding.
--
-- A business buys a campaign through a server-created order. The payment
-- provider (Stripe, in test mode during Phase 5) confirms payment through
-- signed webhooks; the server re-checks with the provider's API, records
-- each event once, and applies it to the order whatever order events arrive
-- in. Confirmed payments are still "unsettled" until finance verifies the
-- funds have settled; only verified funding becomes a campaign's listener
-- reward pool. Nothing here pays anyone: reward commitments (part 4) are
-- records of what a funded campaign owes, not wallet balances.

-- ---------------------------------------------------------------- orders

create table public.campaign_orders (
  order_id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.commercial_campaigns (campaign_id) on delete restrict,
  organization_id uuid not null references public.organizations (organization_id) on delete restrict,
  provider text not null,
  livemode boolean not null default false,
  provider_reference text,
  provider_payment_intent text,
  provider_charge text,
  checkout_url text,
  checkout_expires_at timestamptz,
  gross_amount_minor bigint not null,
  currency text not null,
  payment_status text not null default 'created',
  amount_paid_minor bigint not null default 0,
  amount_refunded_minor bigint not null default 0,
  amount_disputed_minor bigint not null default 0,
  amount_dispute_lost_minor bigint not null default 0,
  -- The provider's own processing fee for this payment (from its balance
  -- transaction), so reports can show real costs. Null until known.
  provider_fee_minor bigint,
  needs_attention text,
  settlement_available_on timestamptz,
  funding_verified_at timestamptz,
  funding_verified_by uuid references auth.users (id) on delete set null,
  is_sandbox boolean not null default false,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  paid_at timestamptz,
  constraint orders_provider check (provider in ('stripe', 'sandbox')),
  constraint orders_sandbox_provider check ((provider = 'sandbox') = is_sandbox),
  constraint orders_sandbox_not_live check (not (is_sandbox and livemode)),
  constraint orders_amounts check (
    gross_amount_minor > 0
    and amount_paid_minor between 0 and gross_amount_minor
    and amount_refunded_minor between 0 and gross_amount_minor
    and amount_disputed_minor between 0 and gross_amount_minor
    and amount_dispute_lost_minor between 0 and gross_amount_minor
    and (provider_fee_minor is null or provider_fee_minor between 0 and gross_amount_minor)
  ),
  constraint orders_currency check (currency ~ '^[A-Z]{3}$'),
  constraint orders_status check (payment_status in (
    'created', 'checkout_open', 'processing', 'paid', 'failed', 'expired', 'cancelled',
    'refunded', 'partially_refunded', 'disputed'
  )),
  constraint orders_attention check (needs_attention is null or needs_attention in (
    'amount_mismatch', 'currency_mismatch', 'duplicate_payment', 'mode_mismatch'
  )),
  constraint orders_verified_paid check (funding_verified_at is null or amount_paid_minor > 0),
  constraint orders_reference_length check (
    coalesce(char_length(provider_reference), 0) <= 255 and coalesce(char_length(provider_payment_intent), 0) <= 255
    and coalesce(char_length(provider_charge), 0) <= 255 and coalesce(char_length(checkout_url), 0) <= 2048
  )
);

create unique index campaign_orders_provider_reference on public.campaign_orders (provider, provider_reference)
  where provider_reference is not null;
create index campaign_orders_payment_intent on public.campaign_orders (provider_payment_intent)
  where provider_payment_intent is not null;
create index campaign_orders_campaign on public.campaign_orders (campaign_id, created_at desc);
create index campaign_orders_org on public.campaign_orders (organization_id, created_at desc);
-- One open checkout per campaign at a time.
create unique index campaign_orders_one_open on public.campaign_orders (campaign_id)
  where payment_status in ('created', 'checkout_open', 'processing');

create trigger campaign_orders_touch
  before update on public.campaign_orders
  for each row execute function private.touch_updated_at();

-- Provider facts only ever move forward: once paid, an order can't become
-- unpaid, and refunded or lost amounts never shrink.
create or replace function private.guard_order_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.campaign_id <> old.campaign_id or new.organization_id <> old.organization_id
    or new.provider <> old.provider or new.gross_amount_minor <> old.gross_amount_minor
    or new.currency <> old.currency or new.is_sandbox <> old.is_sandbox or new.livemode <> old.livemode then
    raise exception 'order_identity_immutable' using errcode = '42501';
  end if;
  if new.amount_paid_minor < old.amount_paid_minor
    or new.amount_refunded_minor < old.amount_refunded_minor
    or new.amount_dispute_lost_minor < old.amount_dispute_lost_minor
    or (old.funding_verified_at is not null and new.funding_verified_at is distinct from old.funding_verified_at) then
    raise exception 'order_facts_monotonic' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger campaign_orders_guard
  before update on public.campaign_orders
  for each row execute function private.guard_order_update();

-- --------------------------------------------------- provider records

-- Every provider event, once. Raw payloads aren't kept: only the fields
-- needed for processing and reconciliation (no card details ever arrive
-- in these events, and none are stored).
create table private.payment_events (
  payment_event_id bigint generated always as identity primary key,
  provider text not null,
  external_event_id text not null,
  event_type text not null,
  order_id uuid references public.campaign_orders (order_id) on delete set null,
  livemode boolean not null default false,
  provider_created_at timestamptz,
  summary jsonb not null default '{}'::jsonb,
  confirmed_by_api boolean not null default false,
  processing_status text not null default 'received',
  processing_note text,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  constraint payment_events_unique unique (provider, external_event_id),
  constraint payment_events_status check (processing_status in (
    'received', 'processed', 'ignored', 'unmatched', 'rejected'
  )),
  constraint payment_events_summary check (pg_column_size(summary) <= 4096)
);

create index payment_events_order on private.payment_events (order_id, provider_created_at);
create index payment_events_status on private.payment_events (processing_status, received_at desc);

create table private.payment_disputes (
  dispute_id text primary key,
  provider text not null,
  order_id uuid not null references public.campaign_orders (order_id) on delete restrict,
  amount_minor bigint not null,
  dispute_status text not null,
  last_event_created timestamptz not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint disputes_amount check (amount_minor > 0)
);

create table private.billing_customers (
  organization_id uuid not null references public.organizations (organization_id) on delete cascade,
  provider text not null,
  livemode boolean not null,
  customer_id text not null,
  created_at timestamptz not null default now(),
  primary key (organization_id, provider, livemode)
);

create table private.refund_requests (
  refund_request_id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.campaign_orders (order_id) on delete restrict,
  amount_minor bigint not null,
  reason text not null,
  requested_by uuid references auth.users (id) on delete set null,
  request_status text not null default 'requested',
  provider_refund_id text,
  failure text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint refund_amount check (amount_minor > 0),
  constraint refund_status check (request_status in ('requested', 'submitted', 'failed'))
);

-- ---------------------------------------------------------------- budgets

-- Each campaign's funding position, always derived from its orders and
-- participations inside one locked transaction.
create table public.campaign_budgets (
  campaign_id uuid primary key references public.commercial_campaigns (campaign_id) on delete cascade,
  organization_id uuid not null references public.organizations (organization_id) on delete cascade,
  currency text not null,
  reward_per_completion_minor bigint not null,
  maximum_participants integer not null,
  confirmed_payments_minor bigint not null default 0,
  unsettled_payments_minor bigint not null default 0,
  verified_funding_minor bigint not null default 0,
  refunded_minor bigint not null default 0,
  disputed_minor bigint not null default 0,
  dispute_lost_minor bigint not null default 0,
  reward_pool_minor bigint not null default 0,
  held_minor bigint not null default 0,
  service_fee_minor bigint not null default 0,
  reserved_minor bigint not null default 0,
  committed_minor bigint not null default 0,
  reserved_slots integer not null default 0,
  committed_slots integer not null default 0,
  is_sandbox boolean not null default false,
  updated_at timestamptz not null default now(),
  constraint budgets_non_negative check (
    confirmed_payments_minor >= 0 and unsettled_payments_minor >= 0 and verified_funding_minor >= 0
    and refunded_minor >= 0 and disputed_minor >= 0 and dispute_lost_minor >= 0
    and reward_pool_minor >= 0 and held_minor >= 0 and service_fee_minor >= 0
    and reserved_minor >= 0 and committed_minor >= 0 and reserved_slots >= 0 and committed_slots >= 0
  ),
  -- Slots and money always agree, and capacity can never be exceeded.
  constraint budgets_slot_amounts check (
    reserved_minor = reserved_slots * reward_per_completion_minor
    and committed_minor = committed_slots * reward_per_completion_minor
  ),
  constraint budgets_capacity check (reserved_slots + committed_slots <= maximum_participants)
);

-- New obligations (reservations or commitments) must fit inside the usable
-- reward pool. (A refund or dispute can shrink the pool afterwards; that
-- pauses the campaign instead.)
create or replace function private.guard_budget_obligations()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.reserved_minor + new.committed_minor > old.reserved_minor + old.committed_minor
    and new.reserved_minor + new.committed_minor > new.reward_pool_minor - new.held_minor then
    raise exception 'budget_exceeded' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

create trigger campaign_budgets_obligations
  before update on public.campaign_budgets
  for each row execute function private.guard_budget_obligations();

-- Append-only record of every change to a campaign's money.
create table public.campaign_budget_records (
  budget_record_id bigint generated always as identity primary key,
  campaign_id uuid not null references public.commercial_campaigns (campaign_id) on delete cascade,
  organization_id uuid not null references public.organizations (organization_id) on delete cascade,
  record_type text not null,
  amount_minor bigint not null,
  currency text not null,
  order_id uuid references public.campaign_orders (order_id) on delete set null,
  participation_id uuid,
  funding_reference text not null unique,
  is_sandbox boolean not null default false,
  note text,
  created_at timestamptz not null default now(),
  constraint budget_records_type check (record_type in (
    'payment_confirmed', 'payment_refunded', 'dispute_opened', 'dispute_won', 'dispute_lost',
    'funding_verified', 'reward_reserved', 'reservation_released', 'reward_committed', 'commitment_reversed'
  )),
  constraint budget_records_amount check (amount_minor > 0),
  constraint budget_records_currency check (currency ~ '^[A-Z]{3}$'),
  constraint budget_records_reference check (char_length(funding_reference) between 1 and 200)
);

create index campaign_budget_records_campaign on public.campaign_budget_records (campaign_id, budget_record_id);
create index campaign_budget_records_org_time on public.campaign_budget_records (organization_id, created_at);

create trigger campaign_budget_records_append_only
  before update or delete on public.campaign_budget_records
  for each row execute function private.forbid_changes();

create or replace function private.budget_record(
  p_campaign public.commercial_campaigns,
  p_type text,
  p_amount bigint,
  p_reference text,
  p_order uuid default null,
  p_participation uuid default null,
  p_note text default null
)
returns void
language plpgsql
set search_path = ''
as $$
begin
  if p_amount is null or p_amount <= 0 then
    return;
  end if;
  insert into public.campaign_budget_records (
    campaign_id, organization_id, record_type, amount_minor, currency, order_id,
    participation_id, funding_reference, is_sandbox, note
  ) values (
    p_campaign.campaign_id, p_campaign.organization_id, p_type, p_amount, p_campaign.currency, p_order,
    p_participation, p_reference, p_campaign.is_sandbox, p_note
  ) on conflict (funding_reference) do nothing;
end;
$$;

-- Locks (creating if needed) a campaign's budget row.
create or replace function private.lock_budget(p_campaign uuid)
returns public.campaign_budgets
language plpgsql
set search_path = ''
as $$
declare
  b public.campaign_budgets;
  c public.commercial_campaigns;
begin
  select * into b from public.campaign_budgets where campaign_id = p_campaign for update;
  if found then
    return b;
  end if;
  select * into c from public.commercial_campaigns where campaign_id = p_campaign;
  insert into public.campaign_budgets (
    campaign_id, organization_id, currency, reward_per_completion_minor, maximum_participants, is_sandbox
  ) values (
    c.campaign_id, c.organization_id, c.currency, c.reward_per_completion_minor, c.maximum_participants, c.is_sandbox
  ) on conflict (campaign_id) do nothing;
  select * into b from public.campaign_budgets where campaign_id = p_campaign for update;
  return b;
end;
$$;

-- Recomputes a campaign's funding from its orders. The listener share of
-- any amount follows the campaign's own split (listener budget / price).
-- If refunds or disputes leave the pool smaller than what's already
-- reserved and committed, the campaign is paused for finance to resolve.
create or replace function private.recompute_campaign_budget(p_campaign uuid)
returns public.campaign_budgets
language plpgsql
set search_path = ''
as $$
declare
  b public.campaign_budgets := private.lock_budget(p_campaign);
  c public.commercial_campaigns;
  s record;
  pool bigint;
  held bigint;
begin
  select * into c from public.commercial_campaigns where campaign_id = p_campaign;
  select
    coalesce(sum(amount_paid_minor), 0) as confirmed,
    coalesce(sum(amount_paid_minor) filter (where funding_verified_at is not null), 0) as verified_gross,
    coalesce(sum(amount_refunded_minor), 0) as refunded,
    coalesce(sum(amount_disputed_minor), 0) as disputed,
    coalesce(sum(amount_dispute_lost_minor), 0) as lost,
    coalesce(sum(greatest(amount_paid_minor - amount_refunded_minor - amount_dispute_lost_minor, 0))
      filter (where funding_verified_at is not null), 0) as verified_net,
    coalesce(sum(amount_disputed_minor) filter (where funding_verified_at is not null), 0) as verified_disputed
  into s
  from public.campaign_orders
  where campaign_id = p_campaign and needs_attention is null;

  pool := (s.verified_net * c.listener_budget_minor) / c.total_price_minor;
  held := least((s.verified_disputed * c.listener_budget_minor) / c.total_price_minor, pool);

  update public.campaign_budgets set
    confirmed_payments_minor = s.confirmed,
    unsettled_payments_minor = greatest(s.confirmed - s.verified_gross, 0),
    verified_funding_minor = s.verified_gross,
    refunded_minor = s.refunded,
    disputed_minor = s.disputed,
    dispute_lost_minor = s.lost,
    reward_pool_minor = pool,
    held_minor = held,
    service_fee_minor = greatest(s.verified_net - pool, 0),
    updated_at = now()
  where campaign_id = p_campaign
  returning * into b;

  if b.reserved_minor + b.committed_minor > b.reward_pool_minor - b.held_minor
    and c.campaign_status in ('active', 'scheduled') then
    perform private.set_campaign_status(p_campaign, 'paused', null, 'system', 'funding_shortfall');
  end if;
  return b;
end;
$$;

-- Moves an approved campaign forward once its listener budget is fully
-- covered by verified funding.
create or replace function private.mark_funded_if_ready(p_campaign uuid, p_actor uuid, p_actor_role text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  c public.commercial_campaigns;
  b public.campaign_budgets;
begin
  select * into c from public.commercial_campaigns where campaign_id = p_campaign for update;
  select * into b from public.campaign_budgets where campaign_id = p_campaign;
  if c.campaign_status = 'awaiting_funding' and b.reward_pool_minor - b.held_minor >= c.listener_budget_minor then
    perform private.set_campaign_status(p_campaign, 'funding_received', p_actor, p_actor_role, 'funding_verified');
  end if;
end;
$$;

-- ------------------------------------------------------ order creation

-- Creates (or reuses) the open order for a campaign purchase. Server only:
-- the business-checkout Edge Function calls this with the verified user.
create or replace function public.create_campaign_order(
  p_user uuid,
  p_campaign uuid,
  p_provider text,
  p_livemode boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.commercial_campaigns;
  org public.organizations;
  v_role text;
  o public.campaign_orders;
begin
  select * into c from public.commercial_campaigns where campaign_id = p_campaign for update;
  if not found then
    perform private.fail('not_found', 'campaign');
  end if;
  v_role := private.org_role(c.organization_id, p_user);
  if v_role is null then
    perform private.fail('not_found', 'campaign');
  end if;
  if v_role not in ('owner', 'manager') then
    perform private.fail('forbidden', 'organization_role_required');
  end if;
  if c.campaign_status not in ('approved', 'awaiting_funding') then
    perform private.fail('invalid_state', c.campaign_status);
  end if;
  select * into org from public.organizations where organization_id = c.organization_id;
  if org.verification_status <> 'approved' then
    perform private.fail('organization_not_approved');
  end if;
  if not private.has_current_agreement(c.organization_id) then
    perform private.fail('agreement_missing');
  end if;
  if (p_provider = 'sandbox') <> c.is_sandbox then
    perform private.fail('invalid_field', 'provider');
  end if;
  if c.is_sandbox and not private.sandbox_allowed() then
    perform private.fail('sandbox_unavailable');
  end if;
  if p_livemode and not private.flag('stripe_live_mode') then
    perform private.fail('live_payments_disabled');
  end if;
  if exists (
    select 1 from public.campaign_orders
    where campaign_id = p_campaign and amount_paid_minor > 0 and needs_attention is null
      and amount_refunded_minor < amount_paid_minor
  ) then
    perform private.fail('already_paid');
  end if;

  select * into o from public.campaign_orders
  where campaign_id = p_campaign and payment_status in ('created', 'checkout_open', 'processing')
  for update;
  if found then
    if o.payment_status = 'checkout_open' and o.checkout_expires_at is not null and o.checkout_expires_at < now() then
      update public.campaign_orders set payment_status = 'expired' where order_id = o.order_id;
    elsif o.provider = p_provider and o.livemode = p_livemode then
      return to_jsonb(o) || jsonb_build_object('reused', true);
    else
      perform private.fail('order_open');
    end if;
  end if;

  insert into public.campaign_orders (
    campaign_id, organization_id, provider, livemode, gross_amount_minor, currency, is_sandbox, created_by
  ) values (
    p_campaign, c.organization_id, p_provider, p_livemode, c.total_price_minor, c.currency, c.is_sandbox, p_user
  ) returning * into o;

  if c.campaign_status = 'approved' then
    perform private.set_campaign_status(p_campaign, 'awaiting_funding', p_user, 'business_' || v_role, 'order_created');
  end if;
  perform private.lock_budget(p_campaign);
  perform private.audit(p_user, 'business_' || v_role, c.organization_id, 'order_created', 'order',
    o.order_id::text, jsonb_build_object('provider', p_provider, 'amount_minor', o.gross_amount_minor, 'currency', o.currency));
  return to_jsonb(o) || jsonb_build_object(
    'reused', false,
    'campaign_name', c.campaign_name,
    'organization_name', org.organization_name
  );
end;
$$;

create or replace function public.attach_checkout_session(
  p_order uuid,
  p_session_id text,
  p_url text,
  p_expires_at timestamptz
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.campaign_orders set
    provider_reference = p_session_id,
    checkout_url = p_url,
    checkout_expires_at = p_expires_at,
    payment_status = case when payment_status = 'created' then 'checkout_open' else payment_status end
  where order_id = p_order and provider_reference is null;
  if not found then
    perform private.fail('invalid_state', 'order');
  end if;
end;
$$;

create or replace function public.get_billing_customer(p_org uuid, p_provider text, p_livemode boolean)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select customer_id from private.billing_customers
  where organization_id = p_org and provider = p_provider and livemode = p_livemode;
$$;

create or replace function public.set_billing_customer(p_org uuid, p_provider text, p_livemode boolean, p_customer text)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into private.billing_customers (organization_id, provider, livemode, customer_id)
  values (p_org, p_provider, p_livemode, p_customer)
  on conflict (organization_id, provider, livemode) do nothing;
$$;

-- What the payment functions need to know about the deployment.
create or replace function public.commercial_runtime_settings()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'environment', private.environment(),
    'stripe_live_mode', private.flag('stripe_live_mode'),
    'production_campaigns', private.flag('production_campaigns'),
    'partner_bitlabs', private.flag('partner_bitlabs')
  );
$$;

-- --------------------------------------------------- event processing

create or replace function private.derive_order_status(o public.campaign_orders)
returns text
language sql
immutable
set search_path = ''
as $$
  select case
    when o.amount_paid_minor = 0 then o.payment_status
    when o.amount_disputed_minor > 0 then 'disputed'
    when o.amount_refunded_minor + o.amount_dispute_lost_minor >= o.amount_paid_minor then 'refunded'
    when o.amount_refunded_minor > 0 then 'partially_refunded'
    else 'paid'
  end;
$$;

-- Applies one provider event (already signature-checked by the webhook
-- function and normalised to a small JSON object). Idempotent: an event id
-- is processed once, and replays return 'duplicate'. Order-independent:
-- payment, refund and dispute facts are stored as cumulative values that
-- only move forward, and dispute updates older than the latest seen are
-- ignored.
create or replace function public.process_payment_event(p_provider text, p_event jsonb)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  ev_id text := p_event ->> 'id';
  ev_type text := p_event ->> 'type';
  ev_created timestamptz := to_timestamp(coalesce((p_event ->> 'created')::double precision, extract(epoch from now())));
  ev_live boolean := coalesce((p_event ->> 'livemode')::boolean, false);
  ev_row_id bigint;
  ref_order uuid;
  o public.campaign_orders;
  before_o public.campaign_orders;
  c public.commercial_campaigns;
  amount bigint;
  cur text := upper(coalesce(p_event ->> 'currency', ''));
  outcome text := 'processed';
  v_note text;
  d private.payment_disputes;
  open_total bigint;
  lost_total bigint;
  actor_role text := case when p_provider = 'sandbox' then 'system' else 'payment_provider' end;
begin
  if p_provider not in ('stripe', 'sandbox') or coalesce(ev_id, '') = '' or coalesce(ev_type, '') = ''
    or char_length(ev_id) > 255 or char_length(ev_type) > 100 then
    perform private.fail('invalid_event');
  end if;

  insert into private.payment_events (
    provider, external_event_id, event_type, livemode, provider_created_at, confirmed_by_api, summary
  ) values (
    p_provider, ev_id, ev_type, ev_live, ev_created,
    coalesce((p_event ->> 'confirmed_by_api')::boolean, false),
    jsonb_strip_nulls(jsonb_build_object(
      'checkout_session_id', p_event ->> 'checkout_session_id',
      'payment_intent_id', p_event ->> 'payment_intent_id',
      'charge_id', p_event ->> 'charge_id',
      'amount', p_event ->> 'amount_total',
      'currency', nullif(cur, ''),
      'payment_status', p_event ->> 'payment_status',
      'amount_refunded', p_event ->> 'amount_refunded',
      'dispute_id', p_event ->> 'dispute_id',
      'dispute_status', p_event ->> 'dispute_status',
      'dispute_amount', p_event ->> 'dispute_amount'
    ))
  )
  on conflict on constraint payment_events_unique do nothing
  returning payment_event_id into ev_row_id;

  if ev_row_id is null then
    return jsonb_build_object('result', 'duplicate');
  end if;

  -- Find the order: our own id (sent as metadata) first, then the
  -- provider's references.
  if coalesce(p_event ->> 'order_id', '') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
    ref_order := (p_event ->> 'order_id')::uuid;
  end if;
  select * into o from public.campaign_orders
  where provider = p_provider and (
    order_id = ref_order
    or (p_event ->> 'checkout_session_id' is not null and provider_reference = p_event ->> 'checkout_session_id')
    or (p_event ->> 'payment_intent_id' is not null and provider_payment_intent = p_event ->> 'payment_intent_id')
  )
  order by (order_id = ref_order) desc nulls last
  limit 1
  for update;

  if not found then
    update private.payment_events set processing_status = 'unmatched', processed_at = now()
    where payment_event_id = ev_row_id;
    return jsonb_build_object('result', 'unmatched');
  end if;

  update private.payment_events set order_id = o.order_id where payment_event_id = ev_row_id;
  select * into c from public.commercial_campaigns where campaign_id = o.campaign_id;
  before_o := o;

  if ev_live <> o.livemode then
    update public.campaign_orders set needs_attention = coalesce(needs_attention, 'mode_mismatch') where order_id = o.order_id;
    update private.payment_events set processing_status = 'rejected', processing_note = 'mode_mismatch', processed_at = now()
    where payment_event_id = ev_row_id;
    perform private.audit(null, actor_role, o.organization_id, 'payment_event_rejected', 'order', o.order_id::text,
      jsonb_build_object('reason', 'mode_mismatch', 'event_type', ev_type));
    return jsonb_build_object('result', 'rejected', 'reason', 'mode_mismatch');
  end if;

  -- Provider references are recorded whenever an event carries them.
  o.provider_payment_intent := coalesce(o.provider_payment_intent, p_event ->> 'payment_intent_id');
  o.provider_charge := coalesce(o.provider_charge, p_event ->> 'charge_id');
  o.provider_reference := coalesce(o.provider_reference, p_event ->> 'checkout_session_id');
  if p_event ->> 'settlement_available_on' is not null then
    o.settlement_available_on := to_timestamp((p_event ->> 'settlement_available_on')::double precision);
  end if;
  if p_event ->> 'provider_fee' is not null then
    o.provider_fee_minor := (p_event ->> 'provider_fee')::bigint;
  end if;

  if ev_type in ('checkout.session.completed', 'checkout.session.async_payment_succeeded') then
    amount := (p_event ->> 'amount_total')::bigint;
    if p_event ->> 'payment_status' = 'paid' then
      if cur <> o.currency then
        o.needs_attention := coalesce(o.needs_attention, 'currency_mismatch');
        outcome := 'rejected'; v_note := 'currency_mismatch';
      elsif amount is distinct from o.gross_amount_minor then
        o.needs_attention := coalesce(o.needs_attention, 'amount_mismatch');
        outcome := 'rejected'; v_note := 'amount_mismatch';
      elsif o.amount_paid_minor = 0 and exists (
        select 1 from public.campaign_orders x
        where x.campaign_id = o.campaign_id and x.order_id <> o.order_id
          and x.amount_paid_minor > 0 and x.needs_attention is null
      ) then
        o.needs_attention := coalesce(o.needs_attention, 'duplicate_payment');
        o.amount_paid_minor := amount;
        o.paid_at := coalesce(o.paid_at, ev_created);
        v_note := 'duplicate_payment';
      elsif o.amount_paid_minor = 0 then
        o.amount_paid_minor := amount;
        o.paid_at := ev_created;
        o.payment_status := 'paid';
        perform private.budget_record(c, 'payment_confirmed', amount, p_provider || ':' || ev_id, o.order_id);
      end if;
    elsif ev_type = 'checkout.session.completed' and o.payment_status in ('created', 'checkout_open') then
      o.payment_status := 'processing';
    end if;
  elsif ev_type = 'checkout.session.async_payment_failed' then
    if o.amount_paid_minor = 0 then
      o.payment_status := 'failed';
    end if;
  elsif ev_type = 'checkout.session.expired' then
    if o.amount_paid_minor = 0 and o.payment_status in ('created', 'checkout_open', 'processing') then
      o.payment_status := 'expired';
    end if;
  elsif ev_type = 'charge.refunded' then
    amount := least(greatest(o.amount_refunded_minor, coalesce((p_event ->> 'amount_refunded')::bigint, 0)), o.gross_amount_minor);
    if amount > o.amount_refunded_minor then
      perform private.budget_record(c, 'payment_refunded', amount - o.amount_refunded_minor,
        p_provider || ':' || ev_id, o.order_id);
      o.amount_refunded_minor := amount;
    end if;
  elsif ev_type like 'charge.dispute.%' then
    if coalesce(p_event ->> 'dispute_id', '') = '' then
      perform private.fail('invalid_event', 'dispute_id');
    end if;
    select * into d from private.payment_disputes where dispute_id = p_event ->> 'dispute_id' for update;
    if not found then
      insert into private.payment_disputes (dispute_id, provider, order_id, amount_minor, dispute_status, last_event_created)
      values (p_event ->> 'dispute_id', p_provider, o.order_id,
              least(greatest(coalesce((p_event ->> 'dispute_amount')::bigint, 1), 1), o.gross_amount_minor),
              coalesce(p_event ->> 'dispute_status', 'needs_response'), ev_created);
    elsif ev_created >= d.last_event_created and d.dispute_status not in ('won', 'lost') then
      update private.payment_disputes set
        dispute_status = coalesce(p_event ->> 'dispute_status', dispute_status),
        amount_minor = least(greatest(coalesce((p_event ->> 'dispute_amount')::bigint, amount_minor), 1), o.gross_amount_minor),
        last_event_created = ev_created,
        updated_at = now()
      where dispute_id = d.dispute_id;
    else
      v_note := 'stale_dispute_update';
    end if;
    select
      coalesce(sum(amount_minor) filter (where dispute_status not in ('won', 'lost', 'warning_closed', 'prevented')), 0),
      coalesce(sum(amount_minor) filter (where dispute_status = 'lost'), 0)
    into open_total, lost_total
    from private.payment_disputes where order_id = o.order_id;
    if open_total > o.amount_disputed_minor then
      perform private.budget_record(c, 'dispute_opened', open_total - o.amount_disputed_minor, p_provider || ':' || ev_id || ':open', o.order_id);
    end if;
    if lost_total > o.amount_dispute_lost_minor then
      perform private.budget_record(c, 'dispute_lost', lost_total - o.amount_dispute_lost_minor, p_provider || ':' || ev_id || ':lost', o.order_id);
    end if;
    if open_total < o.amount_disputed_minor and lost_total = o.amount_dispute_lost_minor then
      perform private.budget_record(c, 'dispute_won', o.amount_disputed_minor - open_total, p_provider || ':' || ev_id || ':won', o.order_id);
    end if;
    o.amount_disputed_minor := least(open_total, o.gross_amount_minor);
    o.amount_dispute_lost_minor := greatest(least(lost_total, o.gross_amount_minor), o.amount_dispute_lost_minor);
  else
    outcome := 'ignored';
  end if;

  o.payment_status := private.derive_order_status(o);

  update public.campaign_orders set
    provider_payment_intent = o.provider_payment_intent,
    provider_charge = o.provider_charge,
    provider_reference = o.provider_reference,
    settlement_available_on = o.settlement_available_on,
    provider_fee_minor = o.provider_fee_minor,
    payment_status = o.payment_status,
    amount_paid_minor = o.amount_paid_minor,
    amount_refunded_minor = o.amount_refunded_minor,
    amount_disputed_minor = o.amount_disputed_minor,
    amount_dispute_lost_minor = o.amount_dispute_lost_minor,
    needs_attention = o.needs_attention,
    paid_at = o.paid_at,
    checkout_url = case when o.amount_paid_minor > 0 then null else checkout_url end
  where order_id = o.order_id;

  perform private.recompute_campaign_budget(o.campaign_id);

  update private.payment_events set processing_status = outcome, processing_note = v_note, processed_at = now()
  where payment_event_id = ev_row_id;

  if outcome <> 'ignored' then
    perform private.audit(null, actor_role, o.organization_id, 'payment_event_' || outcome, 'order', o.order_id::text,
      jsonb_strip_nulls(jsonb_build_object(
        'event_type', ev_type,
        'status_before', before_o.payment_status,
        'status_after', o.payment_status,
        'note', v_note
      )));
  end if;
  return jsonb_build_object('result', outcome, 'order_id', o.order_id, 'payment_status', o.payment_status, 'note', v_note);
exception
  when invalid_text_representation or numeric_value_out_of_range then
    perform private.fail('invalid_event', 'field');
    return null;
end;
$$;

-- ------------------------------------------------- funding verification

-- Finance confirms a payment's funds have settled before they can back
-- reward commitments. With Stripe the settlement date comes from the
-- balance transaction; without one, finance must confirm they checked the
-- provider's dashboard.
create or replace function public.admin_verify_funding(
  p_order uuid,
  p_settlement_confirmed boolean default false,
  p_note text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin', 'finance_admin']);
  o public.campaign_orders;
  c public.commercial_campaigns;
  v_note text := private.clean_paragraphs(p_note, 'note', 0, 500);
begin
  select * into o from public.campaign_orders where order_id = p_order for update;
  if not found then
    perform private.fail('not_found', 'order');
  end if;
  if o.is_sandbox then
    perform private.fail('invalid_state', 'sandbox_orders_verify_automatically');
  end if;
  if o.funding_verified_at is not null then
    return jsonb_build_object('result', 'already_verified');
  end if;
  if o.amount_paid_minor = 0 or o.needs_attention is not null or o.payment_status not in ('paid', 'partially_refunded') then
    perform private.fail('invalid_state', coalesce(o.needs_attention, o.payment_status));
  end if;
  if (o.settlement_available_on is null or o.settlement_available_on > now())
    and not (coalesce(p_settlement_confirmed, false) and char_length(coalesce(v_note, '')) >= 10) then
    perform private.fail('funds_not_settled');
  end if;

  update public.campaign_orders set funding_verified_at = now(), funding_verified_by = auth.uid()
  where order_id = p_order;
  select * into c from public.commercial_campaigns where campaign_id = o.campaign_id;
  perform private.budget_record(c, 'funding_verified', o.amount_paid_minor - o.amount_refunded_minor,
    'verify:' || p_order::text, p_order, null, v_note);
  perform private.recompute_campaign_budget(o.campaign_id);
  perform private.mark_funded_if_ready(o.campaign_id, auth.uid(), actor_role);
  perform private.audit(auth.uid(), actor_role, o.organization_id, 'funding_verified', 'order', p_order::text,
    jsonb_build_object('amount_minor', o.amount_paid_minor, 'note', v_note));
  return jsonb_build_object('result', 'verified');
end;
$$;

-- ---------------------------------------------------- sandbox payments

-- Development and staging only: "pays" for a sandbox campaign with test
-- funding. The payment goes through the same event processing as Stripe,
-- marked as sandbox, and can never fund a real campaign or reach a wallet.
create or replace function public.business_sandbox_pay(p_campaign uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
  o jsonb;
  ord public.campaign_orders;
  c public.commercial_campaigns;
  res jsonb;
begin
  if not private.sandbox_allowed() then
    perform private.fail('sandbox_unavailable');
  end if;
  o := public.create_campaign_order(uid, p_campaign, 'sandbox', false);
  select * into ord from public.campaign_orders where order_id = (o ->> 'order_id')::uuid for update;
  if ord.payment_status in ('created', 'checkout_open') then
    update public.campaign_orders set provider_reference = coalesce(provider_reference, 'sandbox_cs_' || replace(ord.order_id::text, '-', ''))
    where order_id = ord.order_id;
    res := public.process_payment_event('sandbox', jsonb_build_object(
      'id', 'sandbox_evt_' || replace(gen_random_uuid()::text, '-', ''),
      'type', 'checkout.session.completed',
      'created', extract(epoch from now()),
      'livemode', false,
      'order_id', ord.order_id,
      'amount_total', ord.gross_amount_minor,
      'currency', ord.currency,
      'payment_status', 'paid',
      'payment_intent_id', 'sandbox_pi_' || replace(ord.order_id::text, '-', '')
    ));
  end if;

  -- Sandbox funds count as settled at once (they're test money).
  update public.campaign_orders set funding_verified_at = now(), settlement_available_on = now()
  where order_id = ord.order_id and funding_verified_at is null and amount_paid_minor > 0 and needs_attention is null;
  if found then
    select * into c from public.commercial_campaigns where campaign_id = ord.campaign_id;
    perform private.budget_record(c, 'funding_verified', ord.gross_amount_minor, 'verify:' || ord.order_id::text,
      ord.order_id, null, 'Sandbox test funding');
  end if;
  perform private.recompute_campaign_budget(ord.campaign_id);
  perform private.mark_funded_if_ready(ord.campaign_id, uid, 'system');
  select * into ord from public.campaign_orders where order_id = ord.order_id;
  return jsonb_build_object('order_id', ord.order_id, 'payment_status', ord.payment_status, 'sandbox', true);
end;
$$;

-- ------------------------------------------------------------- refunds

-- Finance asks for a refund. For Stripe orders the finance-refund Edge
-- Function then calls the provider with this request's id as the
-- idempotency key; the refund only counts once the provider's
-- charge.refunded event arrives. Sandbox refunds are applied directly.
create or replace function public.admin_request_refund(p_order uuid, p_amount_minor bigint, p_reason text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin', 'finance_admin']);
  o public.campaign_orders;
  pending bigint;
  req private.refund_requests;
  v_reason text := private.clean_paragraphs(p_reason, 'reason', 5, 300);
begin
  select * into o from public.campaign_orders where order_id = p_order for update;
  if not found then
    perform private.fail('not_found', 'order');
  end if;
  select coalesce(sum(amount_minor), 0) into pending from private.refund_requests
  where order_id = p_order and request_status in ('requested', 'submitted') and provider_refund_id is null;
  if p_amount_minor is null or p_amount_minor <= 0
    or p_amount_minor > o.amount_paid_minor - o.amount_refunded_minor - o.amount_dispute_lost_minor - pending then
    perform private.fail('invalid_field', 'amount_minor');
  end if;
  insert into private.refund_requests (order_id, amount_minor, reason, requested_by)
  values (p_order, p_amount_minor, v_reason, auth.uid())
  returning * into req;
  perform private.audit(auth.uid(), actor_role, o.organization_id, 'refund_requested', 'order', p_order::text,
    jsonb_build_object('amount_minor', p_amount_minor, 'reason', v_reason, 'request', req.refund_request_id));

  if o.is_sandbox then
    perform public.process_payment_event('sandbox', jsonb_build_object(
      'id', 'sandbox_refund_' || replace(req.refund_request_id::text, '-', ''),
      'type', 'charge.refunded',
      'created', extract(epoch from now()),
      'livemode', false,
      'order_id', o.order_id,
      'amount_refunded', o.amount_refunded_minor + p_amount_minor,
      'currency', o.currency
    ));
    update private.refund_requests set request_status = 'submitted',
      provider_refund_id = 'sandbox_re_' || replace(req.refund_request_id::text, '-', ''), updated_at = now()
    where refund_request_id = req.refund_request_id;
    return jsonb_build_object('refund_request_id', req.refund_request_id, 'provider', 'sandbox', 'status', 'applied');
  end if;

  return jsonb_build_object(
    'refund_request_id', req.refund_request_id,
    'provider', o.provider,
    'livemode', o.livemode,
    'payment_intent', o.provider_payment_intent,
    'amount_minor', p_amount_minor,
    'currency', o.currency,
    'status', 'requested'
  );
end;
$$;

create or replace function public.mark_refund_request(p_request uuid, p_provider_refund_id text, p_failure text)
returns void
language sql
security definer
set search_path = ''
as $$
  update private.refund_requests set
    request_status = case when p_failure is null then 'submitted' else 'failed' end,
    provider_refund_id = p_provider_refund_id,
    failure = left(p_failure, 200),
    updated_at = now()
  where refund_request_id = p_request;
$$;

-- ------------------------------------------------------ reconciliation

-- Orders with provider facts next to the budget records written for them,
-- so finance can spot anything that doesn't add up.
create or replace function public.admin_reconciliation(p_from timestamptz default null, p_to timestamptz default null)
returns table (
  order_id uuid,
  campaign_id uuid,
  campaign_name text,
  organization_name text,
  provider text,
  livemode boolean,
  is_sandbox boolean,
  payment_status text,
  currency text,
  gross_amount_minor bigint,
  amount_paid_minor bigint,
  amount_refunded_minor bigint,
  amount_disputed_minor bigint,
  amount_dispute_lost_minor bigint,
  recorded_paid_minor bigint,
  recorded_refunded_minor bigint,
  recorded_lost_minor bigint,
  needs_attention text,
  settlement_available_on timestamptz,
  funding_verified_at timestamptz,
  matches boolean,
  created_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'finance_admin']);
  return query
    select o.order_id, o.campaign_id, c.campaign_name, org.organization_name, o.provider, o.livemode, o.is_sandbox,
           o.payment_status, o.currency, o.gross_amount_minor, o.amount_paid_minor, o.amount_refunded_minor,
           o.amount_disputed_minor, o.amount_dispute_lost_minor,
           coalesce(r.paid, 0), coalesce(r.refunded, 0), coalesce(r.lost, 0),
           o.needs_attention, o.settlement_available_on, o.funding_verified_at,
           (o.needs_attention is not null or coalesce(r.paid, 0) = o.amount_paid_minor)
             and coalesce(r.refunded, 0) = o.amount_refunded_minor
             and coalesce(r.lost, 0) = o.amount_dispute_lost_minor,
           o.created_at
    from public.campaign_orders o
    join public.commercial_campaigns c on c.campaign_id = o.campaign_id
    join public.organizations org on org.organization_id = o.organization_id
    left join lateral (
      select
        (sum(amount_minor) filter (where record_type = 'payment_confirmed'))::bigint as paid,
        (sum(amount_minor) filter (where record_type = 'payment_refunded'))::bigint as refunded,
        (sum(amount_minor) filter (where record_type = 'dispute_lost'))::bigint as lost
      from public.campaign_budget_records br where br.order_id = o.order_id
    ) r on true
    where (p_from is null or o.created_at >= p_from) and (p_to is null or o.created_at < p_to)
    order by o.created_at desc
    limit 1000;
end;
$$;

create or replace function public.admin_payment_events(p_status text default null, p_limit integer default 200)
returns table (
  payment_event_id bigint,
  provider text,
  external_event_id text,
  event_type text,
  order_id uuid,
  livemode boolean,
  confirmed_by_api boolean,
  processing_status text,
  processing_note text,
  provider_created_at timestamptz,
  received_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'finance_admin']);
  return query
    select e.payment_event_id, e.provider, e.external_event_id, e.event_type, e.order_id, e.livemode,
           e.confirmed_by_api, e.processing_status, e.processing_note, e.provider_created_at, e.received_at
    from private.payment_events e
    where p_status is null or e.processing_status = p_status
    order by e.payment_event_id desc
    limit least(greatest(coalesce(p_limit, 200), 1), 1000);
end;
$$;

-- ------------------------------------------------------------- policies

alter table public.campaign_orders enable row level security;
alter table public.campaign_budgets enable row level security;
alter table public.campaign_budget_records enable row level security;

create policy "Orders: organization members and staff read"
  on public.campaign_orders for select to authenticated
  using (private.is_org_member(organization_id) or private.is_staff((select auth.uid())));

create policy "Budgets: organization members and staff read"
  on public.campaign_budgets for select to authenticated
  using (private.is_org_member(organization_id) or private.is_staff((select auth.uid())));

create policy "Budget records: organization members and staff read"
  on public.campaign_budget_records for select to authenticated
  using (private.is_org_member(organization_id) or private.is_staff((select auth.uid())));

revoke all on table public.campaign_orders, public.campaign_budgets, public.campaign_budget_records from anon, authenticated;
grant select on table public.campaign_orders, public.campaign_budgets, public.campaign_budget_records to authenticated;

-- ---------------------------------------------------------------- grants

revoke all on function public.create_campaign_order(uuid, uuid, text, boolean) from public, anon, authenticated;
revoke all on function public.attach_checkout_session(uuid, text, text, timestamptz) from public, anon, authenticated;
revoke all on function public.get_billing_customer(uuid, text, boolean) from public, anon, authenticated;
revoke all on function public.set_billing_customer(uuid, text, boolean, text) from public, anon, authenticated;
revoke all on function public.commercial_runtime_settings() from public, anon, authenticated;
revoke all on function public.process_payment_event(text, jsonb) from public, anon, authenticated;
revoke all on function public.mark_refund_request(uuid, text, text) from public, anon, authenticated;
grant execute on function public.create_campaign_order(uuid, uuid, text, boolean) to service_role;
grant execute on function public.attach_checkout_session(uuid, text, text, timestamptz) to service_role;
grant execute on function public.get_billing_customer(uuid, text, boolean) to service_role;
grant execute on function public.set_billing_customer(uuid, text, boolean, text) to service_role;
grant execute on function public.commercial_runtime_settings() to service_role;
grant execute on function public.process_payment_event(text, jsonb) to service_role;
grant execute on function public.mark_refund_request(uuid, text, text) to service_role;

revoke all on function public.admin_verify_funding(uuid, boolean, text) from public, anon;
revoke all on function public.business_sandbox_pay(uuid) from public, anon;
revoke all on function public.admin_request_refund(uuid, bigint, text) from public, anon;
revoke all on function public.admin_reconciliation(timestamptz, timestamptz) from public, anon;
revoke all on function public.admin_payment_events(text, integer) from public, anon;
grant execute on function public.admin_verify_funding(uuid, boolean, text) to authenticated;
grant execute on function public.business_sandbox_pay(uuid) to authenticated;
grant execute on function public.admin_request_refund(uuid, bigint, text) to authenticated;
grant execute on function public.admin_reconciliation(timestamptz, timestamptz) to authenticated;
grant execute on function public.admin_payment_events(text, integer) to authenticated;
