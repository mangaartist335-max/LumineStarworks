-- MoneyBeats Phase 5, part 4: listener participation.
--
-- A listener joins a funded campaign (reserving one funded slot), does the
-- activity in the app, and submits it. The server checks the listening
-- record with the Phase 3/4 assessment plus the campaign's own rules and
-- records a completion decision. Accepted completions become reward
-- commitments: records of what a funded campaign owes. They are NOT wallet
-- balances and can't be withdrawn in Phase 5 (see the check constraint).
--
-- Playback records come from the listener's device, so they're untrusted.
-- Passing these checks shows the activity was consistent with the
-- campaign's requirements; it can't prove a person was paying attention.

-- --------------------------------------------------------------- tables

create table public.campaign_participations (
  participation_id uuid primary key default gen_random_uuid(),
  campaign_id uuid not null references public.commercial_campaigns (campaign_id) on delete restrict,
  user_id uuid not null references auth.users (id) on delete cascade,
  participation_status text not null default 'reserved',
  reserved_reward_minor bigint not null,
  currency text not null,
  reservation_expires_at timestamptz,
  consent_hash text not null,
  consent_accepted_at timestamptz not null default now(),
  eligibility jsonb not null,
  attempts integer not null default 0,
  decision_reason_codes text[] not null default '{}',
  is_sandbox boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  decided_at timestamptz,
  constraint participations_status check (participation_status in (
    'reserved', 'in_progress', 'submitted', 'approved', 'rejected', 'expired', 'withdrawn', 'cancelled'
  )),
  constraint participations_reward check (reserved_reward_minor > 0),
  constraint participations_currency check (currency ~ '^[A-Z]{3}$'),
  constraint participations_consent check (consent_hash ~ '^[a-f0-9]{64}$'),
  constraint participations_eligibility check (jsonb_typeof(eligibility) = 'object' and pg_column_size(eligibility) <= 512),
  constraint participations_attempts check (attempts between 0 and 10)
);

-- One live participation per person per campaign.
create unique index campaign_participations_one_live on public.campaign_participations (campaign_id, user_id)
  where participation_status in ('reserved', 'in_progress', 'submitted', 'approved', 'rejected');
create index campaign_participations_user on public.campaign_participations (user_id, created_at desc);
create index campaign_participations_campaign on public.campaign_participations (campaign_id, participation_status);
create index campaign_participations_expiry on public.campaign_participations (reservation_expires_at)
  where participation_status in ('reserved', 'in_progress');

create trigger campaign_participations_touch
  before update on public.campaign_participations
  for each row execute function private.touch_updated_at();

create table public.campaign_submissions (
  submission_id uuid primary key default gen_random_uuid(),
  participation_id uuid not null references public.campaign_participations (participation_id) on delete cascade,
  campaign_id uuid not null references public.commercial_campaigns (campaign_id) on delete restrict,
  user_id uuid not null references auth.users (id) on delete cascade,
  attempt integer not null,
  listening_submission_id uuid references public.listening_session_submissions (submission_id) on delete set null,
  listening_assessment_status text,
  feedback jsonb not null default '{}'::jsonb,
  assessment_status text not null,
  reason_codes text[] not null default '{}',
  submitted_at timestamptz not null default now(),
  assessed_at timestamptz,
  assessed_by uuid references auth.users (id) on delete set null,
  review_note text,
  is_sandbox boolean not null default false,
  constraint submissions_attempt unique (participation_id, attempt),
  constraint campaign_submissions_status check (assessment_status in ('accepted', 'rejected', 'needs_review')),
  constraint campaign_submissions_feedback check (jsonb_typeof(feedback) = 'object' and pg_column_size(feedback) <= 16384)
);

-- A listening record can count towards one campaign completion only.
create unique index campaign_submissions_listen_once on public.campaign_submissions (listening_submission_id)
  where listening_submission_id is not null and assessment_status in ('accepted', 'needs_review');
create index campaign_submissions_campaign on public.campaign_submissions (campaign_id, submitted_at);

create table public.campaign_reward_commitments (
  commitment_id uuid primary key default gen_random_uuid(),
  participation_id uuid not null unique references public.campaign_participations (participation_id) on delete cascade,
  campaign_id uuid not null references public.commercial_campaigns (campaign_id) on delete restrict,
  organization_id uuid not null references public.organizations (organization_id) on delete restrict,
  user_id uuid not null references auth.users (id) on delete cascade,
  amount_minor bigint not null,
  currency text not null,
  commitment_status text not null default 'committed',
  is_sandbox boolean not null default false,
  -- Phase 5: commitments are records for Phase 6 to settle. Nothing can be
  -- withdrawn, and no wallet balance exists.
  withdrawable boolean not null default false,
  created_at timestamptz not null default now(),
  reversed_at timestamptz,
  reversal_reason text,
  constraint commitments_amount check (amount_minor > 0),
  constraint commitments_currency check (currency ~ '^[A-Z]{3}$'),
  constraint commitments_status check (commitment_status in ('committed', 'reversed')),
  constraint commitments_not_withdrawable_in_phase5 check (withdrawable = false)
);

create index campaign_reward_commitments_user on public.campaign_reward_commitments (user_id, created_at desc);
create index campaign_reward_commitments_campaign on public.campaign_reward_commitments (campaign_id);

-- ---------------------------------------------------- listening storage

-- Stores one listening summary for a verified user and device (or finds
-- the copy already received) and assesses new ones. Shared by Phase 4 sync
-- and campaign submissions.
create or replace function private.store_listening_item(p_user uuid, p_device uuid, p_item jsonb)
returns table (submission public.listening_session_submissions, listening_status text, is_new boolean)
language plpgsql
security definer
set search_path = ''
as $$
declare
  pol private.assessment_policies := private.active_assessment_policy();
  rec public.listening_session_submissions;
  verdict record;
  existing_status text;
begin
  insert into public.listening_session_submissions (
    user_id, device_id, local_session_id, track_fingerprint,
    started_at, ended_at, elapsed_playback_ms, media_duration_ms,
    unique_content_played_ms, completion_percentage, session_status,
    reached_end, speed_min, speed_max, client_flags, origin, policy_version
  ) values (
    p_user, p_device,
    p_item ->> 'local_session_id',
    nullif(p_item ->> 'track_fingerprint', ''),
    (p_item ->> 'started_at')::timestamptz,
    (p_item ->> 'ended_at')::timestamptz,
    (p_item ->> 'elapsed_playback_ms')::bigint,
    (p_item ->> 'media_duration_ms')::bigint,
    (p_item ->> 'unique_content_played_ms')::bigint,
    (p_item ->> 'completion_percentage')::numeric,
    p_item ->> 'session_status',
    coalesce((p_item ->> 'reached_end')::boolean, false),
    (p_item ->> 'speed_min')::numeric,
    (p_item ->> 'speed_max')::numeric,
    coalesce(
      array(select jsonb_array_elements_text(coalesce(p_item -> 'client_flags', '[]'::jsonb))),
      '{}'
    ),
    p_item ->> 'origin',
    (p_item ->> 'policy_version')::integer
  )
  on conflict on constraint submissions_one_per_local_session do nothing
  returning * into rec;

  if rec.submission_id is null then
    select s.* into rec from public.listening_session_submissions s
    where s.user_id = p_user and s.device_id = p_device and s.local_session_id = p_item ->> 'local_session_id';
    select a.assessment_status into existing_status
    from public.listening_session_assessments a where a.submission_id = rec.submission_id;
    return query select rec, existing_status, false;
    return;
  end if;

  select * into verdict from private.assess_submission(rec, pol);
  insert into public.listening_session_assessments (
    submission_id, user_id, assessment_status, assessment_reason, reason_codes, validation_version
  ) values (rec.submission_id, p_user, verdict.status, verdict.reason, verdict.codes, pol.version);
  return query select rec, verdict.status, true;
end;
$$;

-- Phase 4's batch ingestion, now sharing the storage step above. Same
-- signature, checks and results as before.
create or replace function public.ingest_listening_batch(
  p_user_id uuid,
  p_device_id uuid,
  p_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  device public.registered_devices;
  prefs public.user_preferences;
  cleared_before timestamptz;
  item jsonb;
  stored record;
  results jsonb := '[]'::jsonb;
begin
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 100 then
    raise exception 'invalid_batch' using errcode = '22023';
  end if;

  select * into device from public.registered_devices
  where user_id = p_user_id and device_id = p_device_id;
  if not found then
    raise exception 'device_not_registered' using errcode = 'P0001';
  end if;
  if device.revoked_at is not null then
    raise exception 'device_revoked' using errcode = 'P0001';
  end if;

  select * into prefs from public.user_preferences where user_id = p_user_id;
  if not found or not prefs.cloud_sync_enabled or not prefs.listening_history_enabled then
    raise exception 'sync_disabled' using errcode = 'P0001';
  end if;

  select deleted_at into cleared_before from public.sync_tombstones
  where user_id = p_user_id
    and record_type = 'listening_history'
    and record_id = 'all';

  for item in select * from jsonb_array_elements(p_items) loop
    if cleared_before is not null
      and (item ->> 'started_at')::timestamptz <= cleared_before then
      results := results || jsonb_build_object(
        'local_session_id', item ->> 'local_session_id',
        'result', 'cleared'
      );
      continue;
    end if;

    select * into stored from private.store_listening_item(p_user_id, p_device_id, item);
    if stored.is_new then
      results := results || jsonb_build_object(
        'local_session_id', item ->> 'local_session_id',
        'result', 'stored',
        'submission_id', (stored.submission).submission_id,
        'assessment_status', stored.listening_status,
        'assessment_reason', (
          select a.assessment_reason from public.listening_session_assessments a
          where a.submission_id = (stored.submission).submission_id
        )
      );
    else
      results := results || jsonb_build_object(
        'local_session_id', item ->> 'local_session_id',
        'result', 'duplicate',
        'submission_id', (stored.submission).submission_id,
        'assessment_status', stored.listening_status
      );
    end if;
  end loop;

  update public.registered_devices
  set last_seen_at = greatest(now(), first_seen_at)
  where user_id = p_user_id and device_id = p_device_id;

  return results;
end;
$$;

revoke all on function public.ingest_listening_batch(uuid, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.ingest_listening_batch(uuid, uuid, jsonb) to service_role;

-- ------------------------------------------------- reservations (server)

create or replace function private.release_reservation(p_participation uuid, p_status text, p_reason text)
returns boolean
language plpgsql
set search_path = ''
as $$
declare
  p public.campaign_participations;
  c public.commercial_campaigns;
begin
  select * into p from public.campaign_participations where participation_id = p_participation for update;
  if not found or p.participation_status not in ('reserved', 'in_progress', 'submitted') then
    return false;
  end if;
  perform private.lock_budget(p.campaign_id);
  update public.campaign_budgets set
    reserved_slots = reserved_slots - 1,
    reserved_minor = reserved_minor - p.reserved_reward_minor,
    updated_at = now()
  where campaign_id = p.campaign_id;
  update public.campaign_participations set
    participation_status = p_status,
    reservation_expires_at = null,
    decided_at = coalesce(decided_at, now()),
    decision_reason_codes = case when p_reason is null then decision_reason_codes
                                 else array_append(decision_reason_codes, p_reason) end
  where participation_id = p_participation;
  select * into c from public.commercial_campaigns where campaign_id = p.campaign_id;
  perform private.budget_record(c, 'reservation_released', p.reserved_reward_minor,
    'release:' || p_participation::text || ':' || p.attempts::text || ':' || p_status, null, p_participation, p_reason);
  return true;
end;
$$;

create or replace function private.release_campaign_reservations(p_campaign uuid, p_reason text)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  pid uuid;
  n integer := 0;
begin
  for pid in
    select participation_id from public.campaign_participations
    where campaign_id = p_campaign and participation_status in ('reserved', 'in_progress', 'submitted')
  loop
    if private.release_reservation(pid, 'cancelled', p_reason) then
      n := n + 1;
    end if;
  end loop;
  return n;
end;
$$;

create or replace function private.expire_reservations(p_campaign uuid default null)
returns integer
language plpgsql
set search_path = ''
as $$
declare
  pid uuid;
  n integer := 0;
begin
  for pid in
    select participation_id from public.campaign_participations
    where participation_status in ('reserved', 'in_progress')
      and reservation_expires_at < now()
      and (p_campaign is null or campaign_id = p_campaign)
    order by reservation_expires_at
    limit 5000
  loop
    if private.release_reservation(pid, 'expired', 'reservation_expired') then
      n := n + 1;
    end if;
  end loop;
  return n;
end;
$$;

-- Turns a reservation into a reward commitment (no new money is needed: the
-- slot was already reserved from verified funding).
create or replace function private.commit_reward(p_participation uuid, p_actor uuid, p_actor_role text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  p public.campaign_participations;
  c public.commercial_campaigns;
  b public.campaign_budgets;
begin
  select * into p from public.campaign_participations where participation_id = p_participation for update;
  if p.participation_status not in ('reserved', 'in_progress', 'submitted') then
    perform private.fail('invalid_state', p.participation_status);
  end if;
  perform private.lock_budget(p.campaign_id);
  update public.campaign_budgets set
    reserved_slots = reserved_slots - 1,
    reserved_minor = reserved_minor - p.reserved_reward_minor,
    committed_slots = committed_slots + 1,
    committed_minor = committed_minor + p.reserved_reward_minor,
    updated_at = now()
  where campaign_id = p.campaign_id
  returning * into b;

  select * into c from public.commercial_campaigns where campaign_id = p.campaign_id;
  update public.campaign_participations set
    participation_status = 'approved', reservation_expires_at = null, decided_at = now()
  where participation_id = p_participation;
  insert into public.campaign_reward_commitments (
    participation_id, campaign_id, organization_id, user_id, amount_minor, currency, is_sandbox
  ) values (
    p_participation, p.campaign_id, c.organization_id, p.user_id, p.reserved_reward_minor, p.currency, p.is_sandbox
  );
  perform private.budget_record(c, 'reward_committed', p.reserved_reward_minor,
    'commit:' || p_participation::text, null, p_participation);
  perform private.audit(p_actor, p_actor_role, c.organization_id, 'reward_committed', 'participation',
    p_participation::text, jsonb_build_object('amount_minor', p.reserved_reward_minor, 'sandbox', p.is_sandbox));

  if b.committed_slots >= c.maximum_participants and c.campaign_status in ('active', 'paused') then
    perform private.set_campaign_status(c.campaign_id, 'completed', null, 'system', 'all_slots_completed');
  end if;
end;
$$;

-- When an account is deleted its open reservations go back to the campaign
-- and its commitments are reversed (there's nobody left to owe).
create or replace function private.participation_removed()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  c public.commercial_campaigns;
begin
  select * into c from public.commercial_campaigns where campaign_id = old.campaign_id;
  perform private.lock_budget(old.campaign_id);
  if old.participation_status in ('reserved', 'in_progress', 'submitted') then
    update public.campaign_budgets set
      reserved_slots = reserved_slots - 1,
      reserved_minor = reserved_minor - old.reserved_reward_minor
    where campaign_id = old.campaign_id;
    perform private.budget_record(c, 'reservation_released', old.reserved_reward_minor,
      'release:' || old.participation_id::text || ':account_deleted', null, null, 'account_deleted');
  elsif old.participation_status = 'approved' then
    update public.campaign_budgets set
      committed_slots = committed_slots - 1,
      committed_minor = committed_minor - old.reserved_reward_minor
    where campaign_id = old.campaign_id;
    perform private.budget_record(c, 'commitment_reversed', old.reserved_reward_minor,
      'reverse:' || old.participation_id::text || ':account_deleted', null, null, 'account_deleted');
  end if;
  return old;
end;
$$;

create trigger campaign_participations_removed
  before delete on public.campaign_participations
  for each row execute function private.participation_removed();

-- ------------------------------------------------------ listener side

create or replace function private.campaign_categories(p_type text)
returns text[]
language sql
immutable
set search_path = ''
as $$
  select case p_type
    when 'sponsored_listening' then array['personal_music', 'sponsored_sessions']
    when 'artist_discovery' then array['artist_discovery']
    when 'audio_evaluation' then array['audio_research', 'personal_music']
    when 'commercial_research' then array['audio_research']
    when 'partner_activity' then array['optional_commercial']
    else array[]::text[]
  end;
$$;

-- Can listeners see and join this campaign right now?
create or replace function private.campaign_open(c public.commercial_campaigns)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select c.campaign_status = 'active'
    and c.starts_at <= now() and c.ends_at > now()
    and case when c.is_sandbox then private.sandbox_allowed() else private.flag('production_campaigns') end
    and exists (select 1 from public.organizations o
                where o.organization_id = c.organization_id and o.verification_status = 'approved');
$$;

-- Funded opportunities for listeners (only what's genuinely open, funded and
-- has a slot left), plus the caller's own participation in each.
create or replace function public.available_campaigns()
returns setof jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
begin
  return query
    select jsonb_build_object(
      'campaign_id', c.campaign_id,
      'campaign_type', c.campaign_type,
      'categories', to_jsonb(private.campaign_categories(c.campaign_type)),
      'campaign_name', c.campaign_name,
      'campaign_description', c.campaign_description,
      'sponsor_name', o.organization_name,
      'sponsor_type', o.organization_type,
      'reward_per_completion_minor', c.reward_per_completion_minor,
      'currency', c.currency,
      'requires_listening', c.requires_listening,
      'required_completion_pct', c.required_completion_pct,
      'min_listen_seconds', c.min_listen_seconds,
      'speed_min', c.speed_min,
      'speed_max', c.speed_max,
      'replay_policy', c.replay_policy,
      'estimated_minutes', c.estimated_minutes,
      'slots_remaining', greatest(c.maximum_participants - b.reserved_slots - b.committed_slots, 0),
      'maximum_participants', c.maximum_participants,
      'minimum_age', c.minimum_age,
      'available_countries', to_jsonb(c.available_countries),
      'starts_at', c.starts_at,
      'ends_at', c.ends_at,
      'track', case when c.track is null then null
                    else jsonb_build_object('title', c.track ->> 'title', 'artist', c.track ->> 'artist') end,
      'has_audio', c.audio_asset_finalized_at is not null,
      'evaluation', c.evaluation,
      'feedback_questions', c.feedback_questions,
      'consent', c.consent,
      'consent_hash', c.consent_hash,
      'is_sandbox', c.is_sandbox,
      'my_participation', (
        select jsonb_build_object(
          'participation_id', p.participation_id,
          'participation_status', p.participation_status,
          'reservation_expires_at', p.reservation_expires_at,
          'attempts', p.attempts,
          'decision_reason_codes', to_jsonb(p.decision_reason_codes)
        )
        from public.campaign_participations p
        where p.campaign_id = c.campaign_id and p.user_id = uid
        order by p.created_at desc
        limit 1
      )
    )
    from public.commercial_campaigns c
    join public.organizations o on o.organization_id = c.organization_id
    join public.campaign_budgets b on b.campaign_id = c.campaign_id
    where private.campaign_open(c)
      and (
        (b.reserved_slots + b.committed_slots < c.maximum_participants
         and b.reward_pool_minor - b.held_minor - b.reserved_minor - b.committed_minor >= c.reward_per_completion_minor)
        or exists (select 1 from public.campaign_participations p
                   where p.campaign_id = c.campaign_id and p.user_id = uid
                     and p.participation_status in ('reserved', 'in_progress', 'submitted'))
      )
    order by c.is_sandbox, c.ends_at
    limit 100;
end;
$$;

-- Joins a campaign: checks eligibility, then reserves one funded slot in a
-- single locked transaction, so concurrent joins can never exceed the
-- campaign's participants or its reward budget.
create or replace function public.join_campaign(
  p_campaign uuid,
  p_consent_hash text,
  p_age_confirmed boolean,
  p_country text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
  c public.commercial_campaigns;
  cpol private.campaign_policies;
  b public.campaign_budgets;
  p public.campaign_participations;
  joins integer;
  country text := upper(btrim(coalesce(p_country, '')));
begin
  perform private.rate_limit('join-campaign', 30, 3600);
  if not private.email_confirmed(uid) then
    perform private.fail('email_not_confirmed');
  end if;

  select * into c from public.commercial_campaigns where campaign_id = p_campaign;
  if not found or not private.campaign_open(c) then
    perform private.fail('campaign_unavailable');
  end if;
  if private.org_role(c.organization_id, uid) is not null then
    perform private.fail('own_campaign');
  end if;
  if p_consent_hash is distinct from c.consent_hash then
    perform private.fail('consent_outdated');
  end if;
  if not coalesce(p_age_confirmed, false) then
    perform private.fail('not_eligible', 'age');
  end if;
  if country !~ '^[A-Z]{2}$' or not (c.available_countries = array['*'] or country = any (c.available_countries)) then
    perform private.fail('not_eligible', 'country');
  end if;

  -- Serialize on the campaign's budget row.
  b := private.lock_budget(p_campaign);
  perform private.expire_reservations(p_campaign);

  select * into p from public.campaign_participations
  where campaign_id = p_campaign and user_id = uid
    and participation_status in ('reserved', 'in_progress', 'submitted', 'approved', 'rejected')
  for update;
  if found then
    if p.participation_status in ('reserved', 'in_progress') then
      return to_jsonb(p) || jsonb_build_object('result', 'already_joined');
    end if;
    perform private.fail('already_participated', p.participation_status);
  end if;

  select * into cpol from private.campaign_policies where version = c.campaign_policy_version;
  select count(*) into joins from public.campaign_participations where campaign_id = p_campaign and user_id = uid;
  if joins >= cpol.max_joins_per_campaign then
    perform private.fail('join_limit');
  end if;

  select * into b from public.campaign_budgets where campaign_id = p_campaign for update;
  if b.reserved_slots + b.committed_slots >= c.maximum_participants then
    perform private.fail('campaign_full');
  end if;
  if b.reserved_minor + b.committed_minor + c.reward_per_completion_minor > b.reward_pool_minor - b.held_minor then
    perform private.fail('campaign_full', 'budget');
  end if;

  insert into public.campaign_participations (
    campaign_id, user_id, reserved_reward_minor, currency, reservation_expires_at,
    consent_hash, eligibility, is_sandbox
  ) values (
    p_campaign, uid, c.reward_per_completion_minor, c.currency,
    now() + make_interval(mins => cpol.reservation_minutes),
    c.consent_hash,
    jsonb_build_object('age_confirmed', true, 'country', country),
    c.is_sandbox
  ) returning * into p;

  update public.campaign_budgets set
    reserved_slots = reserved_slots + 1,
    reserved_minor = reserved_minor + c.reward_per_completion_minor,
    updated_at = now()
  where campaign_id = p_campaign;
  perform private.budget_record(c, 'reward_reserved', c.reward_per_completion_minor,
    'reserve:' || p.participation_id::text, null, p.participation_id);
  perform private.audit(uid, 'listener', c.organization_id, 'participation_reserved', 'participation',
    p.participation_id::text, jsonb_build_object('campaign_id', p_campaign, 'sandbox', c.is_sandbox));
  return to_jsonb(p) || jsonb_build_object('result', 'joined');
end;
$$;

create or replace function public.withdraw_participation(p_participation uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
  p public.campaign_participations;
begin
  select * into p from public.campaign_participations
  where participation_id = p_participation and user_id = uid;
  if not found then
    perform private.fail('not_found', 'participation');
  end if;
  perform private.lock_budget(p.campaign_id);
  if not private.release_reservation(p_participation, 'withdrawn', 'withdrawn_by_listener') then
    perform private.fail('invalid_state', p.participation_status);
  end if;
  perform private.audit(uid, 'listener', null, 'participation_withdrawn', 'participation', p_participation::text);
  return 'withdrawn';
end;
$$;

-- The caller's campaign history: what they joined, what was decided, and
-- any reward commitments (which can't be withdrawn in Phase 5).
create or replace function public.my_participations()
returns setof jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  uid uuid := private.caller();
begin
  return query
    select jsonb_build_object(
      'participation_id', p.participation_id,
      'campaign_id', p.campaign_id,
      'campaign_name', c.campaign_name,
      'campaign_type', c.campaign_type,
      'sponsor_name', o.organization_name,
      'participation_status', p.participation_status,
      'reserved_reward_minor', p.reserved_reward_minor,
      'currency', p.currency,
      'reservation_expires_at', p.reservation_expires_at,
      'attempts', p.attempts,
      'decision_reason_codes', to_jsonb(p.decision_reason_codes),
      'is_sandbox', p.is_sandbox,
      'joined_at', p.created_at,
      'decided_at', p.decided_at,
      'commitment', (
        select jsonb_build_object(
          'amount_minor', rc.amount_minor, 'currency', rc.currency,
          'status', rc.commitment_status, 'withdrawable', rc.withdrawable, 'created_at', rc.created_at
        )
        from public.campaign_reward_commitments rc where rc.participation_id = p.participation_id
      ),
      'last_submission', (
        select jsonb_build_object(
          'assessment_status', s.assessment_status, 'reason_codes', to_jsonb(s.reason_codes),
          'submitted_at', s.submitted_at, 'attempt', s.attempt
        )
        from public.campaign_submissions s where s.participation_id = p.participation_id
        order by s.attempt desc limit 1
      )
    )
    from public.campaign_participations p
    join public.commercial_campaigns c on c.campaign_id = p.campaign_id
    join public.organizations o on o.organization_id = c.organization_id
    where p.user_id = uid
    order by p.created_at desc
    limit 200;
end;
$$;

-- -------------------------------------------------------- submissions

create or replace function private.validate_feedback_answers(p_questions jsonb, p_answers jsonb)
returns jsonb
language plpgsql
volatile
set search_path = ''
as $$
declare
  q jsonb;
  answer jsonb;
  cleaned jsonb := '{}'::jsonb;
  qid text;
begin
  if p_answers is null or p_answers = 'null'::jsonb then
    p_answers := '{}'::jsonb;
  end if;
  if jsonb_typeof(p_answers) <> 'object' or pg_column_size(p_answers) > 16384 then
    perform private.fail('invalid_field', 'feedback');
  end if;
  for q in select * from jsonb_array_elements(coalesce(p_questions, '[]'::jsonb)) loop
    qid := q ->> 'id';
    answer := p_answers -> qid;
    if answer is null or answer = 'null'::jsonb or (jsonb_typeof(answer) = 'string' and btrim(answer #>> '{}') = '') then
      if coalesce((q ->> 'required')::boolean, true) then
        perform private.fail('feedback_missing', qid);
      end if;
      continue;
    end if;
    if q ->> 'kind' = 'single_choice' then
      if jsonb_typeof(answer) <> 'string' or not ((q -> 'options') ? (answer #>> '{}')) then
        perform private.fail('invalid_field', 'feedback.' || qid);
      end if;
    elsif q ->> 'kind' = 'scale' then
      if jsonb_typeof(answer) <> 'number' or (answer #>> '{}')::numeric <> trunc((answer #>> '{}')::numeric)
        or (answer #>> '{}')::integer not between 1 and coalesce((q ->> 'scale_max')::integer, 5) then
        perform private.fail('invalid_field', 'feedback.' || qid);
      end if;
    else
      if jsonb_typeof(answer) <> 'string' or char_length(answer #>> '{}') > 1000
        or (answer #>> '{}') ~ '[\x01-\x08\x0b\x0c\x0e-\x1f\x7f]' then
        perform private.fail('invalid_field', 'feedback.' || qid);
      end if;
      answer := to_jsonb(btrim(answer #>> '{}'));
    end if;
    cleaned := cleaned || jsonb_build_object(qid, answer);
  end loop;
  return cleaned;
end;
$$;

-- Records a campaign activity and decides on it. Called by the
-- campaign-submit Edge Function (which verified the user and validated the
-- listening summary's shape). Returns the decision; never raises after a
-- reservation has been changed, so releases are always kept.
create or replace function public.submit_campaign_activity(
  p_user uuid,
  p_participation uuid,
  p_device uuid,
  p_session jsonb,
  p_feedback jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  p public.campaign_participations;
  c public.commercial_campaigns;
  cpol private.campaign_policies;
  device public.registered_devices;
  stored record;
  s public.listening_session_submissions;
  feedback jsonb;
  hard text[] := '{}'::text[];
  soft text[] := '{}'::text[];
  decision text;
  attempt integer;
  sub_id uuid;
  next_status text;
  listen_id uuid;
  listen_status text;
begin
  select * into p from public.campaign_participations
  where participation_id = p_participation and user_id = p_user
  for update;
  if not found then
    perform private.fail('not_found', 'participation');
  end if;
  if p.participation_status not in ('reserved', 'in_progress') then
    perform private.fail('invalid_state', p.participation_status);
  end if;
  if p.reservation_expires_at is not null and p.reservation_expires_at < now() then
    perform private.release_reservation(p_participation, 'expired', 'reservation_expired');
    return jsonb_build_object('result', 'reservation_expired', 'participation_status', 'expired');
  end if;

  select * into c from public.commercial_campaigns where campaign_id = p.campaign_id;
  select * into cpol from private.campaign_policies where version = c.campaign_policy_version;
  feedback := private.validate_feedback_answers(c.feedback_questions, p_feedback);

  if c.requires_listening then
    if p_session is null or jsonb_typeof(p_session) <> 'object' then
      perform private.fail('invalid_field', 'session');
    end if;
    select * into device from public.registered_devices where user_id = p_user and device_id = p_device;
    if not found then
      perform private.fail('device_not_registered');
    end if;
    if device.revoked_at is not null then
      perform private.fail('device_revoked');
    end if;
    if p_session ->> 'origin' is distinct from 'signed_in' then
      perform private.fail('invalid_field', 'session.origin');
    end if;

    select * into stored from private.store_listening_item(p_user, p_device, p_session);
    s := stored.submission;
    listen_id := s.submission_id;
    listen_status := stored.listening_status;

    if s.started_at < p.created_at - interval '2 minutes' then
      hard := array_append(hard, 'session_before_participation');
    end if;
    if exists (
      select 1 from public.campaign_submissions cs
      where cs.listening_submission_id = s.submission_id and cs.assessment_status in ('accepted', 'needs_review')
    ) then
      hard := array_append(hard, 'session_already_used');
    end if;
    if stored.listening_status = 'rejected' then
      hard := array_append(hard, 'listening_record_rejected');
    elsif stored.listening_status = 'flagged' then
      soft := array_append(soft, 'listening_record_flagged');
    end if;
    if s.completion_percentage < c.required_completion_pct then
      hard := array_append(hard, 'completion_below_requirement');
    end if;
    if s.unique_content_played_ms < c.min_listen_seconds::bigint * 1000 then
      hard := array_append(hard, 'listening_too_short');
    end if;
    if coalesce(s.speed_min, 1.0) < c.speed_min or coalesce(s.speed_max, 1.0) > c.speed_max then
      hard := array_append(hard, 'speed_outside_range');
    end if;
    if c.campaign_type = 'artist_discovery' and s.track_fingerprint is distinct from c.audio_asset_sha256 then
      hard := array_append(hard, 'wrong_track');
    end if;
  end if;

  decision := case
    when cardinality(hard) > 0 then 'rejected'
    when cardinality(soft) > 0 then 'needs_review'
    else 'accepted'
  end;
  attempt := p.attempts + 1;

  insert into public.campaign_submissions (
    participation_id, campaign_id, user_id, attempt, listening_submission_id, listening_assessment_status,
    feedback, assessment_status, reason_codes, assessed_at, is_sandbox
  ) values (
    p_participation, p.campaign_id, p_user, attempt,
    listen_id,
    listen_status,
    feedback, decision, hard || soft,
    case when decision = 'needs_review' then null else now() end,
    p.is_sandbox
  ) returning submission_id into sub_id;

  update public.campaign_participations set attempts = attempt, decision_reason_codes = hard || soft
  where participation_id = p_participation;

  if decision = 'accepted' then
    perform private.commit_reward(p_participation, p_user, 'listener');
    next_status := 'approved';
  elsif decision = 'needs_review' then
    update public.campaign_participations set
      participation_status = 'submitted',
      reservation_expires_at = null
    where participation_id = p_participation;
    next_status := 'submitted';
  elsif c.replay_policy = 'retry_until_expiry' and attempt < cpol.max_attempts then
    update public.campaign_participations set participation_status = 'in_progress'
    where participation_id = p_participation;
    next_status := 'in_progress';
  else
    perform private.release_reservation(p_participation, 'rejected', 'requirements_not_met');
    next_status := 'rejected';
  end if;

  perform private.audit(p_user, 'listener', c.organization_id, 'campaign_submission_' || decision, 'submission',
    sub_id::text, jsonb_build_object('codes', to_jsonb(hard || soft), 'attempt', attempt));
  return jsonb_build_object(
    'result', decision,
    'submission_id', sub_id,
    'participation_status', next_status,
    'reason_codes', to_jsonb(hard || soft),
    'attempts_left', case when next_status = 'in_progress' then cpol.max_attempts - attempt else 0 end,
    'reward_minor', case when decision = 'accepted' then p.reserved_reward_minor else 0 end,
    'currency', p.currency,
    'is_sandbox', p.is_sandbox
  );
exception
  when invalid_text_representation or numeric_value_out_of_range or not_null_violation or check_violation
    or datetime_field_overflow then
    perform private.fail('invalid_field', 'session');
    return null;
end;
$$;

-- Where the campaign track lives, for a listener with a live participation
-- (the Edge Function turns this into a short-lived download link).
create or replace function public.participant_campaign_asset(p_user uuid, p_participation uuid)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  p public.campaign_participations;
  c public.commercial_campaigns;
begin
  select * into p from public.campaign_participations where participation_id = p_participation and user_id = p_user;
  if not found or p.participation_status not in ('reserved', 'in_progress') then
    perform private.fail('not_found', 'participation');
  end if;
  select * into c from public.commercial_campaigns where campaign_id = p.campaign_id;
  if c.audio_asset_finalized_at is null then
    perform private.fail('not_found', 'audio');
  end if;
  return jsonb_build_object('path', c.audio_asset_path, 'sha256', c.audio_asset_sha256, 'bytes', c.audio_asset_bytes,
    'title', c.track ->> 'title', 'artist', c.track ->> 'artist');
end;
$$;

-- ------------------------------------------------------ staff review

create or replace function public.admin_list_participations(p_campaign uuid, p_status text default null)
returns table (
  participation_id uuid,
  participant_tag text,
  participation_status text,
  attempts integer,
  reason_codes text[],
  joined_at timestamptz,
  submission_id uuid,
  assessment_status text,
  listening_assessment_status text,
  completion_percentage numeric,
  unique_content_played_ms bigint,
  elapsed_playback_ms bigint,
  speed_min numeric,
  speed_max numeric,
  feedback jsonb,
  submitted_at timestamptz
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
begin
  perform private.require_staff(array['moneybeats_admin', 'campaign_reviewer']);
  return query
    select p.participation_id,
           left(encode(extensions.digest(p.user_id::text || ':' || p.campaign_id::text, 'sha256'), 'hex'), 10),
           p.participation_status, p.attempts, p.decision_reason_codes, p.created_at,
           s.submission_id, s.assessment_status, s.listening_assessment_status,
           l.completion_percentage, l.unique_content_played_ms, l.elapsed_playback_ms, l.speed_min, l.speed_max,
           s.feedback, s.submitted_at
    from public.campaign_participations p
    left join lateral (
      select * from public.campaign_submissions x where x.participation_id = p.participation_id
      order by x.attempt desc limit 1
    ) s on true
    left join public.listening_session_submissions l on l.submission_id = s.listening_submission_id
    where p.campaign_id = p_campaign and (p_status is null or p.participation_status = p_status)
    order by (p.participation_status = 'submitted') desc, p.created_at desc
    limit 1000;
end;
$$;

-- Decides a submission that needed a person's review.
create or replace function public.admin_review_submission(p_submission uuid, p_decision text, p_note text default null)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role text := private.require_staff(array['moneybeats_admin', 'campaign_reviewer']);
  s public.campaign_submissions;
  c public.commercial_campaigns;
  v_note text := private.clean_paragraphs(p_note, 'note', 0, 500);
begin
  select * into s from public.campaign_submissions where submission_id = p_submission for update;
  if not found then
    perform private.fail('not_found', 'submission');
  end if;
  select * into c from public.commercial_campaigns where campaign_id = s.campaign_id;
  if private.org_role(c.organization_id, auth.uid()) is not null then
    perform private.fail('conflict_of_interest');
  end if;
  if s.assessment_status <> 'needs_review' then
    perform private.fail('invalid_state', s.assessment_status);
  end if;
  perform private.lock_budget(s.campaign_id);
  if p_decision = 'accept' then
    update public.campaign_submissions set assessment_status = 'accepted', assessed_at = now(),
      assessed_by = auth.uid(), review_note = v_note
    where submission_id = p_submission;
    perform private.commit_reward(s.participation_id, auth.uid(), actor_role);
    return 'accepted';
  elsif p_decision = 'reject' then
    update public.campaign_submissions set assessment_status = 'rejected', assessed_at = now(),
      assessed_by = auth.uid(), review_note = v_note
    where submission_id = p_submission;
    perform private.release_reservation(s.participation_id, 'rejected', 'rejected_in_review');
    perform private.audit(auth.uid(), actor_role, c.organization_id, 'campaign_submission_rejected', 'submission',
      p_submission::text, jsonb_build_object('note', v_note));
    return 'rejected';
  end if;
  perform private.fail('invalid_field', 'decision');
  return null;
end;
$$;

-- ---------------------------------------------------------- maintenance

-- Time-based housekeeping: expires reservations, starts scheduled
-- campaigns, ends campaigns past their end date and closes stale checkouts.
-- Runs every few minutes (pg_cron, or the commercial-maintenance function).
create or replace function public.run_commercial_maintenance()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  expired_reservations integer := private.expire_reservations(null);
  started integer := 0;
  ended integer := 0;
  closed_orders integer := 0;
  c public.commercial_campaigns;
begin
  for c in
    select * from public.commercial_campaigns
    where campaign_status = 'scheduled' and starts_at <= now() and ends_at > now()
  loop
    if private.activation_blocker(c) is null then
      perform private.set_campaign_status(c.campaign_id, 'active', null, 'system', 'start_time_reached');
      started := started + 1;
    end if;
  end loop;

  for c in
    select * from public.commercial_campaigns
    where campaign_status in ('scheduled', 'active', 'paused') and ends_at <= now()
  loop
    perform private.set_campaign_status(c.campaign_id, 'expired', null, 'system', 'end_time_reached');
    ended := ended + 1;
  end loop;

  update public.campaign_orders set payment_status = 'expired'
  where amount_paid_minor = 0
    and ((payment_status = 'checkout_open' and checkout_expires_at < now() - interval '1 hour')
      or (payment_status = 'created' and created_at < now() - interval '1 day'));
  get diagnostics closed_orders = row_count;

  return jsonb_build_object(
    'expired_reservations', expired_reservations,
    'started_campaigns', started,
    'ended_campaigns', ended,
    'closed_orders', closed_orders
  );
end;
$$;

-- Schedule it with pg_cron where the extension is available (hosted
-- Supabase and the local stack). If it isn't, the commercial-maintenance
-- Edge Function can be called on a schedule instead.
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    begin
      execute 'create extension if not exists pg_cron';
      execute $cron$select cron.schedule('moneybeats-commercial-maintenance', '*/5 * * * *',
        'select public.run_commercial_maintenance()')$cron$;
    exception when others then
      raise notice 'pg_cron scheduling skipped: %', sqlerrm;
    end;
  end if;
end;
$$;

-- ------------------------------------------------------------- policies

alter table public.campaign_participations enable row level security;
alter table public.campaign_submissions enable row level security;
alter table public.campaign_reward_commitments enable row level security;

create policy "Participations: read your own"
  on public.campaign_participations for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "Campaign submissions: read your own"
  on public.campaign_submissions for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "Reward commitments: read your own"
  on public.campaign_reward_commitments for select to authenticated
  using ((select auth.uid()) = user_id);

revoke all on table public.campaign_participations, public.campaign_submissions,
  public.campaign_reward_commitments from anon, authenticated;
grant select on table public.campaign_participations, public.campaign_submissions,
  public.campaign_reward_commitments to authenticated;

-- ---------------------------------------------------------------- grants

revoke all on function public.available_campaigns() from public, anon;
revoke all on function public.join_campaign(uuid, text, boolean, text) from public, anon;
revoke all on function public.withdraw_participation(uuid) from public, anon;
revoke all on function public.my_participations() from public, anon;
revoke all on function public.admin_list_participations(uuid, text) from public, anon;
revoke all on function public.admin_review_submission(uuid, text, text) from public, anon;
grant execute on function public.available_campaigns() to authenticated;
grant execute on function public.join_campaign(uuid, text, boolean, text) to authenticated;
grant execute on function public.withdraw_participation(uuid) to authenticated;
grant execute on function public.my_participations() to authenticated;
grant execute on function public.admin_list_participations(uuid, text) to authenticated;
grant execute on function public.admin_review_submission(uuid, text, text) to authenticated;

revoke all on function public.submit_campaign_activity(uuid, uuid, uuid, jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.participant_campaign_asset(uuid, uuid) from public, anon, authenticated;
revoke all on function public.run_commercial_maintenance() from public, anon, authenticated;
grant execute on function public.submit_campaign_activity(uuid, uuid, uuid, jsonb, jsonb) to service_role;
grant execute on function public.participant_campaign_asset(uuid, uuid) to service_role;
grant execute on function public.run_commercial_maintenance() to service_role;
