-- MoneyBeats Phase 5, part 2: pricing and campaigns.
--
-- Campaigns are created by approved businesses, reviewed by MoneyBeats,
-- funded through a verified payment, and only then shown to listeners.
-- Every amount is an integer in minor units (cents) with an explicit
-- currency; every price is computed here, from a versioned pricing policy,
-- never taken from the client.

-- ------------------------------------------------------------- pricing

create table private.pricing_policies (
  version integer primary key,
  is_active boolean not null default false,
  -- Share of the campaign subtotal reserved for listener rewards, in basis
  -- points (5000 = 50%). The rest is MoneyBeats' gross service allocation.
  listener_allocation_bps integer not null,
  min_reward_minor bigint not null,
  max_reward_minor bigint not null,
  suggested_rewards_minor bigint[] not null,
  min_participants integer not null,
  max_participants integer not null,
  minimum_participant_age integer not null,
  -- Optional pass-through of payment processing costs. Zero means MoneyBeats
  -- pays processing fees out of its service allocation.
  processing_fee_bps integer not null default 0,
  processing_fee_fixed_minor bigint not null default 0,
  currencies text[] not null,
  max_campaign_days integer not null,
  disclosure text not null,
  note text not null default '',
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  constraint pricing_allocation check (listener_allocation_bps between 1000 and 9000),
  constraint pricing_reward_range check (min_reward_minor >= 1 and max_reward_minor >= min_reward_minor and max_reward_minor <= 100000),
  constraint pricing_participant_range check (min_participants >= 1 and max_participants >= min_participants and max_participants <= 1000000),
  constraint pricing_age check (minimum_participant_age between 18 and 99),
  constraint pricing_processing check (processing_fee_bps between 0 and 1000 and processing_fee_fixed_minor between 0 and 10000),
  constraint pricing_currencies check (cardinality(currencies) between 1 and 10),
  constraint pricing_days check (max_campaign_days between 1 and 366)
);

create unique index pricing_policies_one_active on private.pricing_policies (is_active) where is_active;

-- Policies are history: once written, only the active switch may change.
create or replace function private.guard_pricing_policy()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'append_only' using errcode = '42501', detail = 'pricing_policies';
  end if;
  if (to_jsonb(new) - 'is_active') <> (to_jsonb(old) - 'is_active') then
    raise exception 'pricing_policy_immutable' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger pricing_policies_guard
  before update or delete on private.pricing_policies
  for each row execute function private.guard_pricing_policy();

-- Development defaults (to be validated commercially before launch).
insert into private.pricing_policies (
  version, is_active, listener_allocation_bps, min_reward_minor, max_reward_minor,
  suggested_rewards_minor, min_participants, max_participants, minimum_participant_age,
  currencies, max_campaign_days, disclosure, note
) values (
  1, true, 5000, 100, 10000, array[500, 750, 1000]::bigint[], 1, 100000, 18,
  array['USD'], 180,
  'Prices are for commercial campaign services and exclude taxes, which are added at checkout where they apply. '
  || 'Card processing fees are paid by MoneyBeats from its service allocation. Research delivery beyond the '
  || 'standard report is quoted separately. Development defaults, not yet commercially validated.',
  'Phase 5 development default: 50% listener rewards, 50% MoneyBeats gross service allocation.'
);

create or replace function private.active_pricing_policy()
returns private.pricing_policies
language sql
stable
set search_path = ''
as $$
  select * from private.pricing_policies where is_active order by version desc limit 1;
$$;

create or replace function private.pricing_policy(p_version integer)
returns private.pricing_policies
language sql
stable
set search_path = ''
as $$
  select * from private.pricing_policies where version = p_version;
$$;

-- The price of a campaign under a policy. Integer arithmetic only; the
-- service fee rounds up to the next cent so the listener share is never
-- above the configured percentage.
create or replace function private.quote_price(
  p_policy private.pricing_policies,
  p_reward_minor bigint,
  p_participants integer
)
returns table (
  listener_budget_minor bigint,
  service_fee_minor bigint,
  processing_fee_minor bigint,
  total_price_minor bigint
)
language plpgsql
immutable
set search_path = ''
as $$
declare
  budget bigint := p_reward_minor * p_participants;
  bps bigint := p_policy.listener_allocation_bps;
  service bigint;
  processing bigint;
begin
  service := (budget * (10000 - bps) + bps - 1) / bps;
  if p_policy.processing_fee_bps = 0 and p_policy.processing_fee_fixed_minor = 0 then
    processing := 0;
  else
    processing := ((budget + service) * p_policy.processing_fee_bps + 9999) / 10000
                  + p_policy.processing_fee_fixed_minor;
  end if;
  return query select budget, service, processing, budget + service + processing;
end;
$$;

create or replace function private.validate_price_inputs(
  p_policy private.pricing_policies,
  p_reward_minor bigint,
  p_participants integer,
  p_currency text
)
returns void
language plpgsql
volatile
set search_path = ''
as $$
begin
  if p_reward_minor is null or p_reward_minor < p_policy.min_reward_minor or p_reward_minor > p_policy.max_reward_minor then
    perform private.fail('invalid_field', 'reward_per_completion_minor');
  end if;
  if p_participants is null or p_participants < p_policy.min_participants or p_participants > p_policy.max_participants then
    perform private.fail('invalid_field', 'maximum_participants');
  end if;
  if p_currency is null or not (upper(p_currency) = any (p_policy.currencies)) then
    perform private.fail('invalid_field', 'currency');
  end if;
end;
$$;

-- A price quote for MoneyBeats Business, with every line disclosed.
create or replace function public.quote_campaign_price(
  p_reward_minor bigint,
  p_participants integer,
  p_currency text default 'USD'
)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  pol private.pricing_policies := private.active_pricing_policy();
  q record;
begin
  perform private.caller();
  perform private.validate_price_inputs(pol, p_reward_minor, p_participants, p_currency);
  select * into q from private.quote_price(pol, p_reward_minor, p_participants);
  return jsonb_build_object(
    'pricing_policy_version', pol.version,
    'currency', upper(p_currency),
    'reward_per_completion_minor', p_reward_minor,
    'maximum_participants', p_participants,
    'listener_budget_minor', q.listener_budget_minor,
    'service_fee_minor', q.service_fee_minor,
    'processing_fee_minor', q.processing_fee_minor,
    'total_price_minor', q.total_price_minor,
    'listener_allocation_bps', pol.listener_allocation_bps,
    'disclosure', pol.disclosure
  );
end;
$$;

-- The pricing rules businesses see (no internal notes).
create or replace function public.current_pricing_policy()
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  pol private.pricing_policies := private.active_pricing_policy();
begin
  perform private.caller();
  return jsonb_build_object(
    'version', pol.version,
    'listener_allocation_bps', pol.listener_allocation_bps,
    'min_reward_minor', pol.min_reward_minor,
    'max_reward_minor', pol.max_reward_minor,
    'suggested_rewards_minor', to_jsonb(pol.suggested_rewards_minor),
    'min_participants', pol.min_participants,
    'max_participants', pol.max_participants,
    'minimum_participant_age', pol.minimum_participant_age,
    'currencies', to_jsonb(pol.currencies),
    'max_campaign_days', pol.max_campaign_days,
    'processing_fee_bps', pol.processing_fee_bps,
    'processing_fee_fixed_minor', pol.processing_fee_fixed_minor,
    'disclosure', pol.disclosure
  );
end;
$$;

-- Finance staff publish a new pricing version; earlier campaigns keep the
-- version they were priced under.
create or replace function public.admin_create_pricing_policy(p_policy jsonb)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin', 'finance_admin']);
  next_version integer := (select coalesce(max(version), 0) + 1 from private.pricing_policies);
begin
  update private.pricing_policies set is_active = false where is_active;
  insert into private.pricing_policies (
    version, is_active, listener_allocation_bps, min_reward_minor, max_reward_minor,
    suggested_rewards_minor, min_participants, max_participants, minimum_participant_age,
    processing_fee_bps, processing_fee_fixed_minor, currencies, max_campaign_days,
    disclosure, note, created_by
  ) values (
    next_version, true,
    (p_policy ->> 'listener_allocation_bps')::integer,
    (p_policy ->> 'min_reward_minor')::bigint,
    (p_policy ->> 'max_reward_minor')::bigint,
    array(select jsonb_array_elements_text(p_policy -> 'suggested_rewards_minor')::bigint),
    (p_policy ->> 'min_participants')::integer,
    (p_policy ->> 'max_participants')::integer,
    (p_policy ->> 'minimum_participant_age')::integer,
    coalesce((p_policy ->> 'processing_fee_bps')::integer, 0),
    coalesce((p_policy ->> 'processing_fee_fixed_minor')::bigint, 0),
    array(select upper(jsonb_array_elements_text(p_policy -> 'currencies'))),
    (p_policy ->> 'max_campaign_days')::integer,
    private.clean_paragraphs(p_policy ->> 'disclosure', 'disclosure', 20, 1000),
    coalesce(private.clean_paragraphs(p_policy ->> 'note', 'note', 0, 500), ''),
    auth.uid()
  );
  perform private.audit(auth.uid(), actor_role, null, 'pricing_policy_published', 'pricing_policy',
    next_version::text, p_policy);
  return next_version;
exception
  when check_violation or invalid_text_representation or null_value_not_allowed then
    perform private.fail('invalid_field', 'pricing_policy');
    return null;
end;
$$;

create or replace function public.admin_list_pricing_policies()
returns setof jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'finance_admin', 'campaign_reviewer']);
  return query select to_jsonb(p) from private.pricing_policies p order by p.version desc;
end;
$$;

-- Participation rules (also versioned).
create table private.campaign_policies (
  version integer primary key,
  is_active boolean not null default false,
  reservation_minutes integer not null,
  max_attempts integer not null,
  review_hold_days integer not null,
  max_joins_per_campaign integer not null,
  created_at timestamptz not null default now(),
  constraint campaign_policies_ranges check (
    reservation_minutes between 10 and 1440 and max_attempts between 1 and 10
    and review_hold_days between 1 and 60 and max_joins_per_campaign between 1 and 10
  )
);
create unique index campaign_policies_one_active on private.campaign_policies (is_active) where is_active;
insert into private.campaign_policies (version, is_active, reservation_minutes, max_attempts, review_hold_days, max_joins_per_campaign)
values (1, true, 120, 3, 14, 3);

create trigger campaign_policies_guard
  before update or delete on private.campaign_policies
  for each row execute function private.guard_pricing_policy();

create or replace function private.active_campaign_policy()
returns private.campaign_policies
language sql
stable
set search_path = ''
as $$
  select * from private.campaign_policies where is_active order by version desc limit 1;
$$;

-- ------------------------------------------------------------ campaigns

create table public.commercial_campaigns (
  campaign_id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.organizations (organization_id) on delete restrict,
  campaign_type text not null,
  campaign_name text not null,
  campaign_description text not null,
  commercial_objective text,
  available_countries text[] not null default array['*'],
  minimum_age integer not null default 18,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  maximum_participants integer not null,
  reward_per_completion_minor bigint not null,
  currency text not null default 'USD',
  listener_budget_minor bigint not null,
  service_fee_minor bigint not null,
  processing_fee_minor bigint not null default 0,
  total_price_minor bigint not null,
  pricing_policy_version integer not null references private.pricing_policies (version),
  campaign_policy_version integer not null references private.campaign_policies (version),
  requires_listening boolean not null default true,
  required_completion_pct integer not null default 90,
  min_listen_seconds integer not null default 60,
  speed_min numeric(3, 2) not null default 0.75,
  speed_max numeric(3, 2) not null default 1.25,
  replay_policy text not null default 'retry_until_expiry',
  estimated_minutes integer not null default 5,
  track jsonb,
  evaluation jsonb,
  feedback_questions jsonb not null default '[]'::jsonb,
  consent jsonb not null,
  consent_hash text not null,
  audio_asset_path text,
  audio_asset_sha256 text,
  audio_asset_bytes bigint,
  audio_asset_finalized_at timestamptz,
  approved_terms jsonb,
  campaign_status text not null default 'draft',
  status_reason text,
  is_sandbox boolean not null default false,
  review_note text,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  submitted_at timestamptz,
  approved_at timestamptz,
  approved_by uuid references auth.users (id) on delete set null,
  activated_at timestamptz,
  ended_at timestamptz,
  constraint campaigns_type check (campaign_type in (
    'sponsored_listening', 'artist_discovery', 'audio_evaluation', 'commercial_research', 'partner_activity'
  )),
  constraint campaigns_name check (char_length(btrim(campaign_name)) between 3 and 80 and campaign_name !~ '[[:cntrl:]]'),
  constraint campaigns_description check (char_length(campaign_description) between 10 and 2000),
  constraint campaigns_objective check (commercial_objective is null or char_length(commercial_objective) <= 500),
  constraint campaigns_countries check (
    cardinality(available_countries) between 1 and 60
    and (available_countries = array['*'] or array_to_string(available_countries, ',') ~ '^[A-Z]{2}(,[A-Z]{2})*$')
  ),
  constraint campaigns_age check (minimum_age between 18 and 99),
  constraint campaigns_window check (ends_at > starts_at),
  constraint campaigns_participants check (maximum_participants between 1 and 1000000),
  constraint campaigns_money check (
    reward_per_completion_minor > 0
    and listener_budget_minor = reward_per_completion_minor * maximum_participants
    and service_fee_minor >= 0 and processing_fee_minor >= 0
    and total_price_minor = listener_budget_minor + service_fee_minor + processing_fee_minor
  ),
  constraint campaigns_currency check (currency ~ '^[A-Z]{3}$'),
  constraint campaigns_completion check (required_completion_pct between 50 and 100),
  constraint campaigns_listen check (min_listen_seconds between 30 and 3600),
  constraint campaigns_speeds check (speed_min between 0.5 and 2.0 and speed_max between 0.5 and 2.0 and speed_min <= speed_max),
  constraint campaigns_replay check (replay_policy in ('single_attempt', 'retry_until_expiry')),
  constraint campaigns_estimate check (estimated_minutes between 1 and 120),
  constraint campaigns_json_sizes check (
    pg_column_size(feedback_questions) <= 16384 and pg_column_size(consent) <= 8192
    and (track is null or pg_column_size(track) <= 4096)
    and (evaluation is null or pg_column_size(evaluation) <= 16384)
  ),
  constraint campaigns_consent_hash check (consent_hash ~ '^[a-f0-9]{64}$'),
  constraint campaigns_asset check (
    (audio_asset_path is null or audio_asset_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/track\.mp3$')
    and (audio_asset_sha256 is null or audio_asset_sha256 ~ '^[a-f0-9]{64}$')
  ),
  constraint campaigns_status check (campaign_status in (
    'draft', 'submitted_for_review', 'approved', 'awaiting_funding', 'funding_received',
    'scheduled', 'active', 'paused', 'completed', 'expired', 'cancelled', 'archived'
  )),
  constraint campaigns_listening_types check (
    campaign_type not in ('sponsored_listening', 'artist_discovery', 'audio_evaluation') or requires_listening
  )
);

create index commercial_campaigns_org on public.commercial_campaigns (organization_id, created_at desc);
create index commercial_campaigns_status on public.commercial_campaigns (campaign_status, starts_at);

create trigger commercial_campaigns_touch
  before update on public.commercial_campaigns
  for each row execute function private.touch_updated_at();

-- Which status changes are allowed.
create or replace function private.campaign_transition_allowed(p_from text, p_to text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select (p_from, p_to) in (
    ('draft', 'submitted_for_review'), ('draft', 'cancelled'),
    ('submitted_for_review', 'draft'), ('submitted_for_review', 'approved'), ('submitted_for_review', 'cancelled'),
    ('approved', 'awaiting_funding'), ('approved', 'cancelled'),
    ('awaiting_funding', 'funding_received'), ('awaiting_funding', 'approved'), ('awaiting_funding', 'cancelled'),
    ('funding_received', 'scheduled'), ('funding_received', 'active'), ('funding_received', 'cancelled'),
    ('scheduled', 'active'), ('scheduled', 'paused'), ('scheduled', 'expired'), ('scheduled', 'cancelled'),
    ('active', 'paused'), ('active', 'completed'), ('active', 'expired'), ('active', 'cancelled'),
    ('paused', 'active'), ('paused', 'scheduled'), ('paused', 'completed'), ('paused', 'expired'), ('paused', 'cancelled'),
    ('completed', 'archived'), ('expired', 'archived'), ('cancelled', 'archived')
  );
$$;

-- Defense in depth: even server code can't make an invalid status change
-- or move a campaign to another organization, and a campaign's terms can't
-- change after review.
create or replace function private.guard_campaign_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.organization_id is distinct from old.organization_id
    or new.is_sandbox is distinct from old.is_sandbox
    or new.created_by is distinct from old.created_by then
    raise exception 'campaign_identity_immutable' using errcode = '42501';
  end if;
  if new.campaign_status is distinct from old.campaign_status
    and not private.campaign_transition_allowed(old.campaign_status, new.campaign_status) then
    raise exception 'invalid_transition' using errcode = 'P0001',
      detail = old.campaign_status || '->' || new.campaign_status;
  end if;
  if old.campaign_status not in ('draft', 'submitted_for_review')
    and (new.reward_per_completion_minor, new.maximum_participants, new.currency, new.total_price_minor,
         new.listener_budget_minor, new.consent_hash, new.pricing_policy_version, new.campaign_type,
         new.required_completion_pct, new.min_listen_seconds, new.speed_min, new.speed_max,
         new.audio_asset_sha256, new.starts_at, new.ends_at)
      is distinct from
        (old.reward_per_completion_minor, old.maximum_participants, old.currency, old.total_price_minor,
         old.listener_budget_minor, old.consent_hash, old.pricing_policy_version, old.campaign_type,
         old.required_completion_pct, old.min_listen_seconds, old.speed_min, old.speed_max,
         old.audio_asset_sha256, old.starts_at, old.ends_at) then
    raise exception 'campaign_terms_locked' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger commercial_campaigns_guard
  before update on public.commercial_campaigns
  for each row execute function private.guard_campaign_update();

create table public.campaign_state_history (
  history_id bigint generated always as identity primary key,
  campaign_id uuid not null references public.commercial_campaigns (campaign_id) on delete cascade,
  from_status text,
  to_status text not null,
  actor_role text not null,
  reason text,
  created_at timestamptz not null default now()
);

create index campaign_state_history_campaign on public.campaign_state_history (campaign_id, history_id);

create trigger campaign_state_history_append_only
  before update or delete on public.campaign_state_history
  for each row execute function private.forbid_changes();

-- Changes a campaign's status with history and an audit event.
create or replace function private.set_campaign_status(
  p_campaign uuid,
  p_to text,
  p_actor uuid,
  p_actor_role text,
  p_reason text default null
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  c public.commercial_campaigns;
begin
  select * into c from public.commercial_campaigns where campaign_id = p_campaign for update;
  if not found then
    perform private.fail('not_found', 'campaign');
  end if;
  if c.campaign_status = p_to then
    return;
  end if;
  if not private.campaign_transition_allowed(c.campaign_status, p_to) then
    perform private.fail('invalid_transition', c.campaign_status || '->' || p_to);
  end if;
  update public.commercial_campaigns set
    campaign_status = p_to,
    status_reason = p_reason,
    submitted_at = case when p_to = 'submitted_for_review' then now() else submitted_at end,
    activated_at = case when p_to = 'active' and activated_at is null then now() else activated_at end,
    ended_at = case when p_to in ('completed', 'expired', 'cancelled') then now() else ended_at end
  where campaign_id = p_campaign;
  insert into public.campaign_state_history (campaign_id, from_status, to_status, actor_role, reason)
  values (p_campaign, c.campaign_status, p_to, p_actor_role, p_reason);
  perform private.audit(p_actor, p_actor_role, c.organization_id, 'campaign_' || p_to, 'campaign',
    p_campaign::text, jsonb_build_object('from', c.campaign_status, 'reason', p_reason));
end;
$$;

-- --------------------------------------------------- campaign validation

create or replace function private.validate_feedback_questions(p_questions jsonb)
returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  q jsonb;
  ids text[] := '{}'::text[];
  out_questions jsonb := '[]'::jsonb;
  kind text;
  opts jsonb;
  opt jsonb;
  scale_max integer;
begin
  if p_questions is null or p_questions = 'null'::jsonb then
    return '[]'::jsonb;
  end if;
  if jsonb_typeof(p_questions) <> 'array' or jsonb_array_length(p_questions) > 10 then
    perform private.fail('invalid_field', 'feedback_questions');
  end if;
  for q in select * from jsonb_array_elements(p_questions) loop
    if jsonb_typeof(q) <> 'object' or coalesce(q ->> 'id', '') !~ '^[a-z0-9_]{1,30}$' or (q ->> 'id') = any (ids) then
      perform private.fail('invalid_field', 'feedback_questions.id');
    end if;
    ids := ids || (q ->> 'id');
    kind := q ->> 'kind';
    if kind not in ('single_choice', 'scale', 'text') then
      perform private.fail('invalid_field', 'feedback_questions.kind');
    end if;
    opts := null;
    scale_max := null;
    if kind = 'single_choice' then
      opts := q -> 'options';
      if opts is null or jsonb_typeof(opts) <> 'array' or jsonb_array_length(opts) not between 2 and 8 then
        perform private.fail('invalid_field', 'feedback_questions.options');
      end if;
      for opt in select * from jsonb_array_elements(opts) loop
        if jsonb_typeof(opt) <> 'string' or char_length(btrim(opt #>> '{}')) not between 1 and 60
          or (opt #>> '{}') ~ '[[:cntrl:]]' then
          perform private.fail('invalid_field', 'feedback_questions.options');
        end if;
      end loop;
    elsif kind = 'scale' then
      scale_max := coalesce((q ->> 'scale_max')::integer, 5);
      if scale_max not in (5, 7, 10) then
        perform private.fail('invalid_field', 'feedback_questions.scale_max');
      end if;
    end if;
    out_questions := out_questions || jsonb_strip_nulls(jsonb_build_object(
      'id', q ->> 'id',
      'kind', kind,
      'prompt', private.clean_text(q ->> 'prompt', 'feedback_questions.prompt', 3, 200),
      'options', opts,
      'scale_max', scale_max,
      'required', coalesce((q ->> 'required')::boolean, true)
    ));
  end loop;
  return out_questions;
exception
  when invalid_text_representation then
    perform private.fail('invalid_field', 'feedback_questions');
    return null;
end;
$$;

-- What listeners agree to before joining. The data list uses a fixed
-- vocabulary so the app can explain each item plainly.
create or replace function private.validate_consent(p_consent jsonb, p_requires_listening boolean, p_has_questions boolean)
returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  items text[] := array['eligibility_confirmation'];
  retention integer := coalesce((p_consent ->> 'retention_days')::integer, 365);
begin
  if p_consent is not null and jsonb_typeof(p_consent) <> 'object' then
    perform private.fail('invalid_field', 'consent');
  end if;
  if p_requires_listening then
    items := items || array['listening_summary'];
  end if;
  if p_has_questions then
    items := items || array['feedback_answers'];
  end if;
  if retention not between 30 and 730 then
    perform private.fail('invalid_field', 'consent.retention_days');
  end if;
  return jsonb_build_object(
    'data_collected', to_jsonb(items),
    'purpose', private.clean_text(p_consent ->> 'purpose', 'consent.purpose', 10, 300),
    'recipients', 'Combined, anonymous results go to the sponsor. Your name, email and listening history are never shared.',
    'retention_days', retention
  );
exception
  when invalid_text_representation then
    perform private.fail('invalid_field', 'consent');
    return null;
end;
$$;

create or replace function private.validate_track(p_track jsonb)
returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
begin
  if p_track is null or jsonb_typeof(p_track) <> 'object' then
    perform private.fail('invalid_field', 'track');
  end if;
  if coalesce(p_track ->> 'rights_basis', '') not in ('own_rights', 'licensed', 'label_authorized') then
    perform private.fail('invalid_field', 'track.rights_basis');
  end if;
  return jsonb_build_object(
    'title', private.clean_text(p_track ->> 'title', 'track.title', 1, 100),
    'artist', private.clean_text(p_track ->> 'artist', 'track.artist', 1, 100),
    'rights_holder', private.clean_text(p_track ->> 'rights_holder', 'track.rights_holder', 2, 100),
    'rights_basis', p_track ->> 'rights_basis',
    'rights_reference', private.clean_text(p_track ->> 'rights_reference', 'track.rights_reference', 0, 200),
    'rights_confirmed', coalesce((p_track ->> 'rights_confirmed')::boolean, false)
  );
end;
$$;

create or replace function private.validate_evaluation(p_evaluation jsonb)
returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  v jsonb;
  variants jsonb := '[]'::jsonb;
begin
  if p_evaluation is null or jsonb_typeof(p_evaluation -> 'variants') <> 'array'
    or jsonb_array_length(p_evaluation -> 'variants') <> 2 then
    perform private.fail('invalid_field', 'evaluation.variants');
  end if;
  for v in select * from jsonb_array_elements(p_evaluation -> 'variants') loop
    if jsonb_typeof(v -> 'settings') <> 'object' or pg_column_size(v -> 'settings') > 4096 then
      perform private.fail('invalid_field', 'evaluation.settings');
    end if;
    variants := variants || jsonb_build_object(
      'label', case jsonb_array_length(variants) when 0 then 'A' else 'B' end,
      'name', private.clean_text(v ->> 'name', 'evaluation.name', 1, 40),
      'settings', v -> 'settings'
    );
  end loop;
  return jsonb_build_object('variants', variants);
end;
$$;

-- --------------------------------------------------- campaign functions

-- Creates or updates a draft from the business's input and prices it under
-- the active policy. Returns the campaign id.
create or replace function public.business_save_campaign(
  p_org uuid,
  p_campaign uuid,
  p_input jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor text := private.require_org_role(p_org, array['owner', 'manager']);
  org public.organizations;
  existing public.commercial_campaigns;
  pol private.pricing_policies := private.active_pricing_policy();
  cpol private.campaign_policies := private.active_campaign_policy();
  ctype text := p_input ->> 'campaign_type';
  reward bigint;
  participants integer;
  cur text := upper(coalesce(p_input ->> 'currency', 'USD'));
  q record;
  v_questions jsonb;
  v_consent jsonb;
  v_requires_listening boolean;
  starts timestamptz;
  ends timestamptz;
  countries text[];
  v_track jsonb;
  v_evaluation jsonb;
  id uuid := p_campaign;
begin
  perform private.rate_limit('business-save-campaign', 200, 3600);
  if p_input is null or jsonb_typeof(p_input) <> 'object' or pg_column_size(p_input) > 49152 then
    perform private.fail('invalid_field', 'campaign');
  end if;
  select * into org from public.organizations where organization_id = p_org;
  if org.verification_status in ('rejected', 'suspended') then
    perform private.fail('organization_not_allowed', org.verification_status);
  end if;

  if id is not null then
    select * into existing from public.commercial_campaigns where campaign_id = id for update;
    if not found or existing.organization_id <> p_org then
      perform private.fail('not_found', 'campaign');
    end if;
    if existing.campaign_status <> 'draft' then
      perform private.fail('invalid_state', existing.campaign_status);
    end if;
    ctype := coalesce(ctype, existing.campaign_type);
  end if;

  if ctype is null or ctype not in ('sponsored_listening', 'artist_discovery', 'audio_evaluation', 'commercial_research') then
    perform private.fail('invalid_field', 'campaign_type');
  end if;

  begin
    reward := (p_input ->> 'reward_per_completion_minor')::bigint;
    participants := (p_input ->> 'maximum_participants')::integer;
    starts := (p_input ->> 'starts_at')::timestamptz;
    ends := (p_input ->> 'ends_at')::timestamptz;
  exception when others then
    perform private.fail('invalid_field', 'campaign_numbers');
  end;
  perform private.validate_price_inputs(pol, reward, participants, cur);
  if starts is null or ends is null or ends <= starts
    or ends > starts + make_interval(days => pol.max_campaign_days) then
    perform private.fail('invalid_field', 'campaign_window');
  end if;

  if jsonb_typeof(p_input -> 'available_countries') = 'array' then
    countries := array(select upper(btrim(x)) from jsonb_array_elements_text(p_input -> 'available_countries') x);
  else
    countries := array['*'];
  end if;

  v_requires_listening := ctype <> 'commercial_research' or coalesce((p_input ->> 'requires_listening')::boolean, false);
  v_questions := private.validate_feedback_questions(p_input -> 'feedback_questions');
  if ctype = 'commercial_research' and jsonb_array_length(v_questions) = 0 then
    perform private.fail('invalid_field', 'feedback_questions');
  end if;
  if ctype = 'audio_evaluation' then
    v_evaluation := private.validate_evaluation(p_input -> 'evaluation');
    -- Every evaluation asks which version the listener preferred.
    if not exists (select 1 from jsonb_array_elements(v_questions) x where x ->> 'id' = 'preferred_version') then
      v_questions := jsonb_build_array(jsonb_build_object(
        'id', 'preferred_version', 'kind', 'single_choice', 'required', true,
        'prompt', 'Which version sounded better to you?',
        'options', jsonb_build_array('Version A', 'Version B', 'No difference')
      )) || v_questions;
    end if;
  end if;
  if ctype = 'artist_discovery' then
    v_track := private.validate_track(p_input -> 'track');
  end if;
  v_consent := private.validate_consent(p_input -> 'consent', v_requires_listening, jsonb_array_length(v_questions) > 0);

  select * into q from private.quote_price(pol, reward, participants);

  if id is null then
    insert into public.commercial_campaigns (
      organization_id, campaign_type, campaign_name, campaign_description, commercial_objective,
      available_countries, minimum_age, starts_at, ends_at, maximum_participants,
      reward_per_completion_minor, currency, listener_budget_minor, service_fee_minor,
      processing_fee_minor, total_price_minor, pricing_policy_version, campaign_policy_version,
      requires_listening, required_completion_pct, min_listen_seconds, speed_min, speed_max,
      replay_policy, estimated_minutes, track, evaluation, feedback_questions, consent, consent_hash,
      is_sandbox, created_by
    ) values (
      p_org, ctype,
      private.clean_text(p_input ->> 'campaign_name', 'campaign_name', 3, 80),
      private.clean_paragraphs(p_input ->> 'campaign_description', 'campaign_description', 10, 2000),
      private.clean_paragraphs(p_input ->> 'commercial_objective', 'commercial_objective', 0, 500),
      countries,
      greatest(coalesce((p_input ->> 'minimum_age')::integer, pol.minimum_participant_age), pol.minimum_participant_age),
      starts, ends, participants, reward, cur,
      q.listener_budget_minor, q.service_fee_minor, q.processing_fee_minor, q.total_price_minor,
      pol.version, cpol.version, v_requires_listening,
      coalesce((p_input ->> 'required_completion_pct')::integer, 90),
      coalesce((p_input ->> 'min_listen_seconds')::integer, 60),
      coalesce((p_input ->> 'speed_min')::numeric, 0.75),
      coalesce((p_input ->> 'speed_max')::numeric, 1.25),
      coalesce(p_input ->> 'replay_policy', 'retry_until_expiry'),
      coalesce((p_input ->> 'estimated_minutes')::integer, 5),
      v_track, v_evaluation, v_questions, v_consent,
      encode(extensions.digest(v_consent::text, 'sha256'), 'hex'),
      org.is_sandbox, auth.uid()
    ) returning campaign_id into id;
    insert into public.campaign_state_history (campaign_id, from_status, to_status, actor_role, reason)
    values (id, null, 'draft', actor, 'created');
    perform private.audit(auth.uid(), actor, p_org, 'campaign_created', 'campaign', id::text,
      jsonb_build_object('type', ctype, 'sandbox', org.is_sandbox));
  else
    update public.commercial_campaigns set
      campaign_type = ctype,
      campaign_name = private.clean_text(p_input ->> 'campaign_name', 'campaign_name', 3, 80),
      campaign_description = private.clean_paragraphs(p_input ->> 'campaign_description', 'campaign_description', 10, 2000),
      commercial_objective = private.clean_paragraphs(p_input ->> 'commercial_objective', 'commercial_objective', 0, 500),
      available_countries = countries,
      minimum_age = greatest(coalesce((p_input ->> 'minimum_age')::integer, pol.minimum_participant_age), pol.minimum_participant_age),
      starts_at = starts,
      ends_at = ends,
      maximum_participants = participants,
      reward_per_completion_minor = reward,
      currency = cur,
      listener_budget_minor = q.listener_budget_minor,
      service_fee_minor = q.service_fee_minor,
      processing_fee_minor = q.processing_fee_minor,
      total_price_minor = q.total_price_minor,
      pricing_policy_version = pol.version,
      campaign_policy_version = cpol.version,
      requires_listening = v_requires_listening,
      required_completion_pct = coalesce((p_input ->> 'required_completion_pct')::integer, 90),
      min_listen_seconds = coalesce((p_input ->> 'min_listen_seconds')::integer, 60),
      speed_min = coalesce((p_input ->> 'speed_min')::numeric, 0.75),
      speed_max = coalesce((p_input ->> 'speed_max')::numeric, 1.25),
      replay_policy = coalesce(p_input ->> 'replay_policy', 'retry_until_expiry'),
      estimated_minutes = coalesce((p_input ->> 'estimated_minutes')::integer, 5),
      track = v_track,
      evaluation = v_evaluation,
      feedback_questions = v_questions,
      consent = v_consent,
      consent_hash = encode(extensions.digest(v_consent::text, 'sha256'), 'hex'),
      review_note = null
    where campaign_id = id;
    perform private.audit(auth.uid(), actor, p_org, 'campaign_updated', 'campaign', id::text);
  end if;
  return id;
exception
  when check_violation or invalid_text_representation or numeric_value_out_of_range or datetime_field_overflow then
    perform private.fail('invalid_field', 'campaign');
    return null;
end;
$$;

-- Loads a campaign and checks the caller's organization role.
create or replace function private.campaign_for_business(p_campaign uuid, p_roles text[])
returns table (campaign public.commercial_campaigns, actor text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.commercial_campaigns;
begin
  select * into c from public.commercial_campaigns where campaign_id = p_campaign;
  if not found or private.org_role(c.organization_id, private.caller()) is null then
    perform private.fail('not_found', 'campaign');
  end if;
  return query select c, private.require_org_role(c.organization_id, p_roles);
end;
$$;

create or replace function public.business_submit_campaign(p_campaign uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  c public.commercial_campaigns;
  org public.organizations;
begin
  select * into r from private.campaign_for_business(p_campaign, array['owner', 'manager']);
  c := r.campaign;
  select * into org from public.organizations where organization_id = c.organization_id;
  if org.verification_status in ('rejected', 'suspended') then
    perform private.fail('organization_not_allowed', org.verification_status);
  end if;
  if c.campaign_status <> 'draft' then
    perform private.fail('invalid_state', c.campaign_status);
  end if;
  if c.starts_at < now() - interval '5 minutes' then
    perform private.fail('invalid_field', 'starts_at');
  end if;
  if c.campaign_type = 'artist_discovery' then
    if c.audio_asset_finalized_at is null then
      perform private.fail('audio_missing');
    end if;
    if not coalesce((c.track ->> 'rights_confirmed')::boolean, false) then
      perform private.fail('rights_not_confirmed');
    end if;
  end if;
  perform private.set_campaign_status(p_campaign, 'submitted_for_review', auth.uid(), r.actor, 'submitted');
  return 'submitted_for_review';
end;
$$;

create or replace function public.business_withdraw_campaign(p_campaign uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  select * into r from private.campaign_for_business(p_campaign, array['owner', 'manager']);
  if (r.campaign).campaign_status <> 'submitted_for_review' then
    perform private.fail('invalid_state', (r.campaign).campaign_status);
  end if;
  perform private.set_campaign_status(p_campaign, 'draft', auth.uid(), r.actor, 'withdrawn_by_business');
  return 'draft';
end;
$$;

-- Everything a campaign needs before listeners can see it. Returns the
-- first unmet requirement, or null.
create or replace function private.activation_blocker(c public.commercial_campaigns)
returns text
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  org public.organizations;
  b record;
begin
  select * into org from public.organizations where organization_id = c.organization_id;
  if org.verification_status <> 'approved' then
    return 'organization_not_approved';
  end if;
  if c.approved_at is null then
    return 'campaign_not_approved';
  end if;
  if not private.has_current_agreement(c.organization_id) then
    return 'agreement_missing';
  end if;
  if not c.is_sandbox then
    if not private.flag('production_campaigns') then
      return 'production_campaigns_disabled';
    end if;
    if (private.current_terms()).is_draft then
      return 'terms_are_draft';
    end if;
  elsif not private.sandbox_allowed() then
    return 'sandbox_unavailable';
  end if;
  if c.ends_at <= now() then
    return 'campaign_ended';
  end if;
  select reward_pool_minor, held_minor, reserved_minor, committed_minor, committed_slots
  into b from public.campaign_budgets where campaign_id = c.campaign_id;
  if b is null or b.reward_pool_minor - b.held_minor - b.reserved_minor - b.committed_minor
       < c.reward_per_completion_minor * greatest(c.maximum_participants - b.committed_slots, 0) then
    return 'funding_insufficient';
  end if;
  return null;
end;
$$;

create or replace function public.business_activate_campaign(p_campaign uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
  c public.commercial_campaigns;
  blocker text;
  next_status text;
begin
  select * into r from private.campaign_for_business(p_campaign, array['owner', 'manager']);
  select * into c from public.commercial_campaigns where campaign_id = p_campaign for update;
  if c.campaign_status not in ('funding_received', 'paused') then
    perform private.fail('invalid_state', c.campaign_status);
  end if;
  blocker := private.activation_blocker(c);
  if blocker is not null then
    perform private.fail('activation_blocked', blocker);
  end if;
  next_status := case when c.starts_at > now() then 'scheduled' else 'active' end;
  perform private.set_campaign_status(p_campaign, next_status, auth.uid(), r.actor,
    case when c.campaign_status = 'paused' then 'resumed' else 'activated' end);
  return next_status;
end;
$$;

create or replace function public.business_pause_campaign(p_campaign uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  select * into r from private.campaign_for_business(p_campaign, array['owner', 'manager']);
  if (r.campaign).campaign_status not in ('active', 'scheduled') then
    perform private.fail('invalid_state', (r.campaign).campaign_status);
  end if;
  perform private.set_campaign_status(p_campaign, 'paused', auth.uid(), r.actor, 'paused_by_business');
  return 'paused';
end;
$$;

-- Cancelling stops new participation and releases open reservations.
-- Accepted completions stay committed; unused reward budget is refundable
-- (finance processes refunds through the payment provider).
create or replace function public.business_cancel_campaign(p_campaign uuid, p_reason text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  select * into r from private.campaign_for_business(p_campaign, array['owner', 'manager']);
  perform private.set_campaign_status(p_campaign, 'cancelled', auth.uid(), r.actor,
    coalesce(private.clean_text(p_reason, 'reason', 0, 300), 'cancelled_by_business'));
  perform private.release_campaign_reservations(p_campaign, 'campaign_cancelled');
  return 'cancelled';
end;
$$;

create or replace function public.business_archive_campaign(p_campaign uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  r record;
begin
  select * into r from private.campaign_for_business(p_campaign, array['owner', 'manager']);
  perform private.set_campaign_status(p_campaign, 'archived', auth.uid(), r.actor, 'archived');
  return 'archived';
end;
$$;

-- -------------------------------------------------------- staff review

create or replace function public.admin_list_campaigns(p_status text default null)
returns table (
  campaign_id uuid,
  organization_id uuid,
  organization_name text,
  organization_status text,
  campaign_type text,
  campaign_name text,
  campaign_status text,
  is_sandbox boolean,
  reward_per_completion_minor bigint,
  maximum_participants integer,
  total_price_minor bigint,
  currency text,
  starts_at timestamptz,
  ends_at timestamptz,
  submitted_at timestamptz,
  created_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'campaign_reviewer', 'finance_admin']);
  return query
    select c.campaign_id, c.organization_id, o.organization_name, o.verification_status, c.campaign_type,
           c.campaign_name, c.campaign_status, c.is_sandbox, c.reward_per_completion_minor,
           c.maximum_participants, c.total_price_minor, c.currency, c.starts_at, c.ends_at,
           c.submitted_at, c.created_at
    from public.commercial_campaigns c
    join public.organizations o using (organization_id)
    where p_status is null or c.campaign_status = p_status
    order by (c.campaign_status = 'submitted_for_review') desc, c.updated_at desc
    limit 500;
end;
$$;

-- Approve, ask for changes (back to draft) or reject (cancelled). Approval
-- records the exact terms reviewed, so later policy changes can't alter
-- what the business agreed to.
create or replace function public.admin_review_campaign(p_campaign uuid, p_decision text, p_note text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin', 'campaign_reviewer']);
  c public.commercial_campaigns;
  v_note text := private.clean_paragraphs(p_note, 'note', 0, 1000);
begin
  select * into c from public.commercial_campaigns where campaign_id = p_campaign for update;
  if not found then
    perform private.fail('not_found', 'campaign');
  end if;
  if private.org_role(c.organization_id, auth.uid()) is not null then
    perform private.fail('conflict_of_interest');
  end if;
  if c.campaign_status <> 'submitted_for_review' then
    perform private.fail('invalid_state', c.campaign_status);
  end if;

  if p_decision = 'approve' then
    update public.commercial_campaigns set
      approved_at = now(),
      approved_by = auth.uid(),
      review_note = v_note,
      approved_terms = jsonb_build_object(
        'pricing_policy_version', c.pricing_policy_version,
        'campaign_policy_version', c.campaign_policy_version,
        'reward_per_completion_minor', c.reward_per_completion_minor,
        'maximum_participants', c.maximum_participants,
        'currency', c.currency,
        'listener_budget_minor', c.listener_budget_minor,
        'service_fee_minor', c.service_fee_minor,
        'processing_fee_minor', c.processing_fee_minor,
        'total_price_minor', c.total_price_minor,
        'consent_hash', c.consent_hash,
        'terms_version', (private.current_terms()).terms_version
      )
    where campaign_id = p_campaign;
    perform private.set_campaign_status(p_campaign, 'approved', auth.uid(), actor_role, coalesce(v_note, 'approved'));
    return 'approved';
  elsif p_decision = 'request_changes' then
    update public.commercial_campaigns set review_note = v_note where campaign_id = p_campaign;
    perform private.set_campaign_status(p_campaign, 'draft', auth.uid(), actor_role, coalesce(v_note, 'changes_requested'));
    return 'draft';
  elsif p_decision = 'reject' then
    update public.commercial_campaigns set review_note = v_note where campaign_id = p_campaign;
    perform private.set_campaign_status(p_campaign, 'cancelled', auth.uid(), actor_role, coalesce(v_note, 'rejected_in_review'));
    return 'cancelled';
  end if;
  perform private.fail('invalid_field', 'decision');
  return null;
end;
$$;

-- Administrators can pause, resume or cancel any campaign.
create or replace function public.admin_set_campaign_status(p_campaign uuid, p_action text, p_note text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin']);
  c public.commercial_campaigns;
  v_note text := private.clean_paragraphs(p_note, 'note', 3, 500);
  blocker text;
  next_status text;
begin
  select * into c from public.commercial_campaigns where campaign_id = p_campaign for update;
  if not found then
    perform private.fail('not_found', 'campaign');
  end if;
  if p_action = 'pause' then
    next_status := 'paused';
  elsif p_action = 'cancel' then
    next_status := 'cancelled';
  elsif p_action = 'resume' then
    blocker := private.activation_blocker(c);
    if blocker is not null then
      perform private.fail('activation_blocked', blocker);
    end if;
    next_status := case when c.starts_at > now() then 'scheduled' else 'active' end;
  else
    perform private.fail('invalid_field', 'action');
  end if;
  perform private.set_campaign_status(p_campaign, next_status, auth.uid(), actor_role, v_note);
  if next_status = 'cancelled' then
    perform private.release_campaign_reservations(p_campaign, 'campaign_cancelled');
  end if;
  return next_status;
end;
$$;

-- ------------------------------------------------------ campaign audio

-- Artist discovery audio: a private bucket, one MP3 per campaign at
-- <organization>/<campaign>/track.mp3. Owners and managers upload while the
-- campaign is a draft; listeners never read the bucket directly (they get
-- a short-lived link from the campaign-asset Edge Function after joining).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('campaign-audio', 'campaign-audio', false, 31457280, array['audio/mpeg'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

create or replace function private.campaign_asset_access(p_name text, p_write boolean)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  parts text[] := regexp_match(coalesce(p_name, ''), '^([0-9a-f-]{36})/([0-9a-f-]{36})/track\.mp3$');
  c public.commercial_campaigns;
  v_role text;
begin
  if parts is null then
    return false;
  end if;
  begin
    select * into c from public.commercial_campaigns where campaign_id = parts[2]::uuid;
  exception when invalid_text_representation then
    return false;
  end;
  if c.campaign_id is null or c.organization_id::text <> parts[1] then
    return false;
  end if;
  v_role := private.org_role(c.organization_id, auth.uid());
  if v_role is null then
    return false;
  end if;
  if p_write then
    return v_role in ('owner', 'manager') and c.campaign_status = 'draft';
  end if;
  return true;
end;
$$;

grant execute on function private.campaign_asset_access(text, boolean) to authenticated;

create policy "Campaign audio: members read"
  on storage.objects for select to authenticated
  using (bucket_id = 'campaign-audio' and private.campaign_asset_access(name, false));

create policy "Campaign audio: managers upload drafts"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'campaign-audio' and private.campaign_asset_access(name, true));

create policy "Campaign audio: managers replace drafts"
  on storage.objects for update to authenticated
  using (bucket_id = 'campaign-audio' and private.campaign_asset_access(name, true))
  with check (bucket_id = 'campaign-audio' and private.campaign_asset_access(name, true));

create policy "Campaign audio: managers remove drafts"
  on storage.objects for delete to authenticated
  using (bucket_id = 'campaign-audio' and private.campaign_asset_access(name, true));

-- Called by the campaign-asset Edge Function after it has hashed the
-- uploaded file itself (the fingerprint is never taken from the client).
create or replace function public.finalize_campaign_asset(
  p_user uuid,
  p_campaign uuid,
  p_path text,
  p_sha256 text,
  p_bytes bigint
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.commercial_campaigns;
  v_role text;
begin
  select * into c from public.commercial_campaigns where campaign_id = p_campaign for update;
  if not found then
    perform private.fail('not_found', 'campaign');
  end if;
  v_role := private.org_role(c.organization_id, p_user);
  if v_role is null or v_role not in ('owner', 'manager') then
    perform private.fail('forbidden', 'organization_role_required');
  end if;
  if c.campaign_status <> 'draft' or c.campaign_type <> 'artist_discovery' then
    perform private.fail('invalid_state', c.campaign_status);
  end if;
  if p_path <> c.organization_id::text || '/' || c.campaign_id::text || '/track.mp3' then
    perform private.fail('invalid_field', 'path');
  end if;
  update public.commercial_campaigns set
    audio_asset_path = p_path,
    audio_asset_sha256 = p_sha256,
    audio_asset_bytes = p_bytes,
    audio_asset_finalized_at = now()
  where campaign_id = p_campaign;
  perform private.audit(p_user, 'business_' || v_role, c.organization_id, 'campaign_audio_finalized', 'campaign',
    p_campaign::text, jsonb_build_object('bytes', p_bytes));
end;
$$;

-- ------------------------------------------------------------- policies

alter table public.commercial_campaigns enable row level security;
alter table public.campaign_state_history enable row level security;

create policy "Campaigns: organization members and staff read"
  on public.commercial_campaigns for select to authenticated
  using (private.is_org_member(organization_id) or private.is_staff((select auth.uid())));

create or replace function private.campaign_org(p_campaign uuid)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select organization_id from public.commercial_campaigns where campaign_id = p_campaign;
$$;
grant execute on function private.campaign_org(uuid) to authenticated;

create policy "Campaign history: organization members and staff read"
  on public.campaign_state_history for select to authenticated
  using (private.is_org_member(private.campaign_org(campaign_id)) or private.is_staff((select auth.uid())));

revoke all on table public.commercial_campaigns, public.campaign_state_history from anon, authenticated;
grant select on table public.commercial_campaigns, public.campaign_state_history to authenticated;

-- ---------------------------------------------------------------- grants

revoke all on function public.quote_campaign_price(bigint, integer, text) from public, anon;
revoke all on function public.current_pricing_policy() from public, anon;
revoke all on function public.admin_create_pricing_policy(jsonb) from public, anon;
revoke all on function public.admin_list_pricing_policies() from public, anon;
revoke all on function public.business_save_campaign(uuid, uuid, jsonb) from public, anon;
revoke all on function public.business_submit_campaign(uuid) from public, anon;
revoke all on function public.business_withdraw_campaign(uuid) from public, anon;
revoke all on function public.business_activate_campaign(uuid) from public, anon;
revoke all on function public.business_pause_campaign(uuid) from public, anon;
revoke all on function public.business_cancel_campaign(uuid, text) from public, anon;
revoke all on function public.business_archive_campaign(uuid) from public, anon;
revoke all on function public.admin_list_campaigns(text) from public, anon;
revoke all on function public.admin_review_campaign(uuid, text, text) from public, anon;
revoke all on function public.admin_set_campaign_status(uuid, text, text) from public, anon;
revoke all on function public.finalize_campaign_asset(uuid, uuid, text, text, bigint) from public, anon, authenticated;

grant execute on function public.quote_campaign_price(bigint, integer, text) to authenticated;
grant execute on function public.current_pricing_policy() to authenticated;
grant execute on function public.admin_create_pricing_policy(jsonb) to authenticated;
grant execute on function public.admin_list_pricing_policies() to authenticated;
grant execute on function public.business_save_campaign(uuid, uuid, jsonb) to authenticated;
grant execute on function public.business_submit_campaign(uuid) to authenticated;
grant execute on function public.business_withdraw_campaign(uuid) to authenticated;
grant execute on function public.business_activate_campaign(uuid) to authenticated;
grant execute on function public.business_pause_campaign(uuid) to authenticated;
grant execute on function public.business_cancel_campaign(uuid, text) to authenticated;
grant execute on function public.business_archive_campaign(uuid) to authenticated;
grant execute on function public.admin_list_campaigns(text) to authenticated;
grant execute on function public.admin_review_campaign(uuid, text, text) to authenticated;
grant execute on function public.admin_set_campaign_status(uuid, text, text) to authenticated;
grant execute on function public.finalize_campaign_asset(uuid, uuid, text, text, bigint) to service_role;
