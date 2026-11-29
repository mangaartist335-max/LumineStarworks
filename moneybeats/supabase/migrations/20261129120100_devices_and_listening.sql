-- MoneyBeats Phase 4, part 2: devices, listening records and their
-- server-side assessment.
--
-- Listening records come from the user's device, so they're treated as
-- untrusted claims: they're stored exactly as submitted, and the server's own
-- assessment is stored separately. Nothing here creates money. The
-- assessment table can't even hold a "financially eligible" record during
-- Phase 4 (see the check constraint).

-- ---------------------------------------------------------------- devices

-- A device is an app install that signed in. Its id is a random UUID the app
-- generates once (no hardware fingerprinting).
create table public.registered_devices (
  device_id uuid not null,
  user_id uuid not null references auth.users (id) on delete cascade,
  device_name text not null,
  platform text not null,
  -- The Auth session the device last used, so revoking the device can end
  -- that session on the server. Not readable through the Data API.
  auth_session_id uuid,
  first_seen_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  revoked_at timestamptz,
  primary key (user_id, device_id),
  constraint devices_name check (
    char_length(btrim(device_name)) between 1 and 60 and device_name !~ '[[:cntrl:]]'
  ),
  constraint devices_platform check (
    platform in ('android', 'ios', 'windows', 'linux', 'macos', 'web')
  ),
  constraint devices_seen_order check (last_seen_at >= first_seen_at)
);

create index registered_devices_recent on public.registered_devices (user_id, last_seen_at desc);

alter table public.registered_devices enable row level security;

create policy "Devices: read your own"
  on public.registered_devices for select
  to authenticated
  using ((select auth.uid()) = user_id);

-- Registering and revoking go through Edge Functions (server-side checks,
-- rate limits), so clients can only read.
revoke all on table public.registered_devices from anon, authenticated;
grant select (device_id, user_id, device_name, platform, first_seen_at, last_seen_at, revoked_at)
  on table public.registered_devices to authenticated;

-- ------------------------------------------------------ listening records

create table public.listening_session_submissions (
  submission_id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  device_id uuid not null,
  local_session_id text not null,
  -- SHA-256 of the song file, never a file name or path.
  track_fingerprint text,
  started_at timestamptz not null,
  ended_at timestamptz not null,
  elapsed_playback_ms bigint not null,
  media_duration_ms bigint not null,
  unique_content_played_ms bigint not null,
  completion_percentage numeric(5, 2) not null,
  session_status text not null,
  reached_end boolean not null default false,
  speed_min numeric(4, 2),
  speed_max numeric(4, 2),
  client_flags text[] not null default '{}',
  -- 'signed_in': recorded while signed in to this account.
  -- 'guest_linked': recorded as a guest, later linked by the user.
  origin text not null,
  policy_version integer not null,
  submitted_at timestamptz not null default now(),
  foreign key (user_id, device_id)
    references public.registered_devices (user_id, device_id) on delete cascade,
  constraint submissions_one_per_local_session unique (user_id, device_id, local_session_id),
  constraint submissions_local_id check (local_session_id ~ '^[A-Za-z0-9_.:-]{1,80}$'),
  constraint submissions_fingerprint check (
    track_fingerprint is null or track_fingerprint ~ '^[a-f0-9]{64}$'
  ),
  constraint submissions_ms_ranges check (
    elapsed_playback_ms between 0 and 86400000
    and media_duration_ms between 0 and 86400000
    and unique_content_played_ms between 0 and 86400000
  ),
  constraint submissions_completion_range check (completion_percentage between 0 and 100),
  constraint submissions_status check (session_status in ('completed', 'skipped', 'finalized')),
  constraint submissions_speed_range check (
    (speed_min is null or speed_min between 0.1 and 10)
    and (speed_max is null or speed_max between 0.1 and 10)
  ),
  constraint submissions_flags check (cardinality(client_flags) <= 20),
  constraint submissions_origin check (origin in ('signed_in', 'guest_linked')),
  constraint submissions_policy_version check (policy_version between 0 and 1000)
);

create index submissions_device_time
  on public.listening_session_submissions (user_id, device_id, started_at);
create index submissions_local_id
  on public.listening_session_submissions (user_id, local_session_id);
create index submissions_user_time
  on public.listening_session_submissions (user_id, started_at desc);

alter table public.listening_session_submissions enable row level security;

create policy "Listening records: read your own"
  on public.listening_session_submissions for select
  to authenticated
  using ((select auth.uid()) = user_id);

-- People can delete their own history (the clear-history function also
-- leaves a marker so old devices can't upload it again).
create policy "Listening records: delete your own"
  on public.listening_session_submissions for delete
  to authenticated
  using ((select auth.uid()) = user_id);

revoke all on table public.listening_session_submissions from anon, authenticated;
grant select, delete on table public.listening_session_submissions to authenticated;

-- The server's view of each record. Written only by server-side code.
create table public.listening_session_assessments (
  assessment_id uuid primary key default gen_random_uuid(),
  submission_id uuid not null unique
    references public.listening_session_submissions (submission_id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  assessment_status text not null,
  assessment_reason text not null,
  reason_codes text[] not null default '{}',
  financially_eligible boolean not null default false,
  assessed_at timestamptz not null default now(),
  validation_version integer not null,
  constraint assessments_status check (assessment_status in ('accepted', 'flagged', 'rejected')),
  -- Phase 4: no listening record can be eligible for money. Lifting this
  -- needs a new migration together with funded campaigns, a ledger and
  -- payout infrastructure.
  constraint assessments_never_eligible_in_phase4 check (financially_eligible = false)
);

create index assessments_user on public.listening_session_assessments (user_id, assessed_at desc);

alter table public.listening_session_assessments enable row level security;

create policy "Assessments: read your own"
  on public.listening_session_assessments for select
  to authenticated
  using ((select auth.uid()) = user_id);

revoke all on table public.listening_session_assessments from anon, authenticated;
grant select on table public.listening_session_assessments to authenticated;

-- ------------------------------------------------------ assessment policy

-- Versioned, configurable rules. The newest active row is used.
create table private.assessment_policies (
  version integer primary key,
  active boolean not null default true,
  min_speed numeric(4, 2) not null,
  max_speed numeric(4, 2) not null,
  clock_skew_seconds integer not null,
  max_session_hours integer not null,
  timing_tolerance_ms integer not null,
  content_tolerance_factor numeric(4, 2) not null,
  completion_threshold numeric(5, 2) not null,
  overlap_tolerance_ms integer not null,
  created_at timestamptz not null default now()
);

insert into private.assessment_policies (
  version, min_speed, max_speed, clock_skew_seconds, max_session_hours,
  timing_tolerance_ms, content_tolerance_factor, completion_threshold,
  overlap_tolerance_ms
) values (1, 0.5, 2.0, 300, 12, 2000, 1.15, 90, 2000);

create or replace function private.active_assessment_policy()
returns private.assessment_policies
language sql
stable
set search_path = ''
as $$
  select * from private.assessment_policies
  where active
  order by version desc
  limit 1;
$$;

-- Looks at one stored record and returns (status, reason, codes).
create or replace function private.assess_submission(
  s public.listening_session_submissions,
  p private.assessment_policies
)
returns table (status text, reason text, codes text[])
language plpgsql
stable
set search_path = ''
as $$
declare
  hard text[] := '{}'::text[];
  soft text[] := '{}'::text[];
  span_ms bigint := (extract(epoch from (s.ended_at - s.started_at)) * 1000)::bigint;
  first_seen timestamptz;
begin
  -- Hard problems: the record can't be right as submitted.
  if s.media_duration_ms <= 0
    or s.media_duration_ms > p.max_session_hours::bigint * 3600000
    or span_ms > p.max_session_hours::bigint * 3600000 then
    hard := array_append(hard, 'invalid_duration');
  end if;

  if s.ended_at < s.started_at
    or s.started_at > s.submitted_at + make_interval(secs => p.clock_skew_seconds::double precision)
    or s.ended_at > s.submitted_at + make_interval(secs => p.clock_skew_seconds::double precision)
    or s.elapsed_playback_ms > span_ms + p.timing_tolerance_ms then
    hard := array_append(hard, 'inconsistent_timestamps');
  end if;

  if s.unique_content_played_ms > s.media_duration_ms + p.timing_tolerance_ms
    or s.unique_content_played_ms >
       s.elapsed_playback_ms * p.max_speed * p.content_tolerance_factor + p.timing_tolerance_ms
    or (s.media_duration_ms > 0 and abs(
         s.completion_percentage
         - least(100.0, 100.0 * s.unique_content_played_ms / s.media_duration_ms)
       ) > 1.5)
    or (s.session_status = 'completed'
        and s.completion_percentage < p.completion_threshold - 0.5) then
    hard := array_append(hard, 'impossible_progression');
  end if;

  if (s.speed_max is not null and s.speed_max > p.max_speed)
    or (s.speed_min is not null and s.speed_min < p.min_speed) then
    hard := array_append(hard, 'unexpected_speed');
  end if;

  -- Soft notes: worth recording, not proof of anything.
  if exists (
    select 1 from public.listening_session_submissions o
    where o.user_id = s.user_id
      and o.local_session_id = s.local_session_id
      and o.device_id <> s.device_id
  ) then
    soft := array_append(soft, 'repeated_session_id');
  end if;

  -- One device plays one song at a time.
  if exists (
    select 1 from public.listening_session_submissions o
    where o.user_id = s.user_id
      and o.device_id = s.device_id
      and o.submission_id <> s.submission_id
      and o.started_at < s.ended_at - make_interval(secs => (p.overlap_tolerance_ms / 1000.0)::double precision)
      and o.ended_at > s.started_at + make_interval(secs => (p.overlap_tolerance_ms / 1000.0)::double precision)
  ) then
    soft := array_append(soft, 'conflicting_session');
  end if;

  if s.origin = 'guest_linked' then
    soft := array_append(soft, 'guest_history');
  end if;

  select d.first_seen_at into first_seen
  from public.registered_devices d
  where d.user_id = s.user_id and d.device_id = s.device_id;
  if first_seen is not null
    and s.started_at < first_seen - make_interval(secs => p.clock_skew_seconds::double precision) then
    soft := array_append(soft, 'recorded_before_registration');
  end if;

  if cardinality(s.client_flags) > 0 then
    soft := array_append(soft, 'client_integrity_flags');
  end if;

  if s.policy_version = 0 then
    soft := array_append(soft, 'legacy_record');
  end if;

  if cardinality(hard) > 0 then
    return query select 'rejected'::text, hard[1], hard || soft;
  elsif cardinality(soft) > 0 then
    return query select 'flagged'::text, soft[1], soft;
  else
    return query select 'accepted'::text, 'consistent'::text, '{}'::text[];
  end if;
end;
$$;

-- ------------------------------------------------------------ rate limits

create table private.rate_limits (
  user_id uuid not null,
  bucket text not null,
  window_start timestamptz not null,
  hits integer not null default 0,
  primary key (user_id, bucket, window_start)
);

-- Fixed-window limiter for Edge Functions. Returns true when the call is
-- allowed. Only the server (service role) can call it.
create or replace function public.consume_rate_limit(
  p_user_id uuid,
  p_bucket text,
  p_max integer,
  p_window_seconds integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  win timestamptz := to_timestamp(
    floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds
  );
  used integer;
begin
  insert into private.rate_limits as r (user_id, bucket, window_start, hits)
  values (p_user_id, p_bucket, win, 1)
  on conflict (user_id, bucket, window_start)
  do update set hits = r.hits + 1
  returning hits into used;

  -- Old windows are cleared now and then.
  if random() < 0.02 then
    delete from private.rate_limits where window_start < now() - interval '2 days';
  end if;
  return used <= p_max;
end;
$$;

-- ------------------------------------------------- device server functions

-- Registers (or refreshes) a device for a user. A device the user revoked
-- can't come back under the same id.
create or replace function public.register_device(
  p_user_id uuid,
  p_device_id uuid,
  p_device_name text,
  p_platform text,
  p_auth_session_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  existing public.registered_devices;
  active_count integer;
begin
  select * into existing from public.registered_devices
  where user_id = p_user_id and device_id = p_device_id
  for update;

  if found then
    if existing.revoked_at is not null then
      return jsonb_build_object('status', 'revoked');
    end if;
    update public.registered_devices
    set device_name = p_device_name,
        platform = p_platform,
        auth_session_id = coalesce(p_auth_session_id, auth_session_id),
        last_seen_at = greatest(now(), first_seen_at)
    where user_id = p_user_id and device_id = p_device_id;
    return jsonb_build_object('status', 'active', 'new', false);
  end if;

  select count(*) into active_count from public.registered_devices
  where user_id = p_user_id and revoked_at is null;
  if active_count >= 20 then
    return jsonb_build_object('status', 'limit_reached');
  end if;

  insert into public.registered_devices (
    device_id, user_id, device_name, platform, auth_session_id
  ) values (p_device_id, p_user_id, p_device_name, p_platform, p_auth_session_id);
  return jsonb_build_object('status', 'active', 'new', true);
end;
$$;

-- Revokes a device and ends its Auth session on the server, so its refresh
-- token stops working. (An access token it already holds stays valid for
-- reading the user's own data until it expires; syncing is refused at once.)
create or replace function public.revoke_device(p_user_id uuid, p_device_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  device public.registered_devices;
  ended integer := 0;
begin
  select * into device from public.registered_devices
  where user_id = p_user_id and device_id = p_device_id
  for update;
  if not found then
    return jsonb_build_object('status', 'not_found');
  end if;

  update public.registered_devices
  set revoked_at = coalesce(revoked_at, now())
  where user_id = p_user_id and device_id = p_device_id;

  if device.auth_session_id is not null then
    delete from auth.sessions
    where id = device.auth_session_id and user_id = p_user_id;
    get diagnostics ended = row_count;
  end if;
  return jsonb_build_object('status', 'revoked', 'session_ended', ended > 0);
end;
$$;

-- ---------------------------------------------- listening ingestion (server)

-- Stores a batch of listening summaries for one verified user and device,
-- assesses each new one, and returns an acknowledgement per item. Runs in a
-- single transaction. Called only by the sync-listening Edge Function, which
-- has already verified the user and validated the request shape.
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
  pol private.assessment_policies := private.active_assessment_policy();
  cleared_before timestamptz;
  item jsonb;
  rec public.listening_session_submissions;
  verdict record;
  existing_status text;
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
    -- History the user cleared stays cleared, even if an old device still
    -- has it.
    if cleared_before is not null
      and (item ->> 'started_at')::timestamptz <= cleared_before then
      results := results || jsonb_build_object(
        'local_session_id', item ->> 'local_session_id',
        'result', 'cleared'
      );
      continue;
    end if;

    insert into public.listening_session_submissions (
      user_id, device_id, local_session_id, track_fingerprint,
      started_at, ended_at, elapsed_playback_ms, media_duration_ms,
      unique_content_played_ms, completion_percentage, session_status,
      reached_end, speed_min, speed_max, client_flags, origin, policy_version
    ) values (
      p_user_id, p_device_id,
      item ->> 'local_session_id',
      nullif(item ->> 'track_fingerprint', ''),
      (item ->> 'started_at')::timestamptz,
      (item ->> 'ended_at')::timestamptz,
      (item ->> 'elapsed_playback_ms')::bigint,
      (item ->> 'media_duration_ms')::bigint,
      (item ->> 'unique_content_played_ms')::bigint,
      (item ->> 'completion_percentage')::numeric,
      item ->> 'session_status',
      coalesce((item ->> 'reached_end')::boolean, false),
      (item ->> 'speed_min')::numeric,
      (item ->> 'speed_max')::numeric,
      coalesce(
        array(select jsonb_array_elements_text(coalesce(item -> 'client_flags', '[]'::jsonb))),
        '{}'
      ),
      item ->> 'origin',
      (item ->> 'policy_version')::integer
    )
    on conflict on constraint submissions_one_per_local_session do nothing
    returning * into rec;

    if rec.submission_id is null then
      -- Already received: acknowledge again with the original result.
      select s.submission_id, a.assessment_status
      into rec.submission_id, existing_status
      from public.listening_session_submissions s
      left join public.listening_session_assessments a using (submission_id)
      where s.user_id = p_user_id
        and s.device_id = p_device_id
        and s.local_session_id = item ->> 'local_session_id';
      results := results || jsonb_build_object(
        'local_session_id', item ->> 'local_session_id',
        'result', 'duplicate',
        'submission_id', rec.submission_id,
        'assessment_status', existing_status
      );
    else
      select * into verdict from private.assess_submission(rec, pol);
      insert into public.listening_session_assessments (
        submission_id, user_id, assessment_status, assessment_reason,
        reason_codes, validation_version
      ) values (
        rec.submission_id, p_user_id, verdict.status, verdict.reason,
        verdict.codes, pol.version
      );
      results := results || jsonb_build_object(
        'local_session_id', item ->> 'local_session_id',
        'result', 'stored',
        'submission_id', rec.submission_id,
        'assessment_status', verdict.status,
        'assessment_reason', verdict.reason
      );
    end if;
    rec := null;
  end loop;

  update public.registered_devices
  set last_seen_at = greatest(now(), first_seen_at)
  where user_id = p_user_id and device_id = p_device_id;

  return results;
end;
$$;

-- Re-runs the assessment for stored records under the active policy (for
-- the admin-only assess-listening function). Returns how many changed.
create or replace function public.reassess_listening_submissions(p_limit integer default 500)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  pol private.assessment_policies := private.active_assessment_policy();
  s public.listening_session_submissions;
  verdict record;
  changed integer := 0;
begin
  for s in
    select sub.* from public.listening_session_submissions sub
    join public.listening_session_assessments a using (submission_id)
    where a.validation_version < pol.version
    order by sub.submitted_at
    limit least(greatest(p_limit, 1), 5000)
  loop
    select * into verdict from private.assess_submission(s, pol);
    update public.listening_session_assessments
    set assessment_status = verdict.status,
        assessment_reason = verdict.reason,
        reason_codes = verdict.codes,
        validation_version = pol.version,
        assessed_at = now()
    where submission_id = s.submission_id;
    changed := changed + 1;
  end loop;
  return changed;
end;
$$;

-- Server-only functions: nobody but the service role may run them.
revoke all on function public.consume_rate_limit(uuid, text, integer, integer) from public, anon, authenticated;
revoke all on function public.register_device(uuid, uuid, text, text, uuid) from public, anon, authenticated;
revoke all on function public.revoke_device(uuid, uuid) from public, anon, authenticated;
revoke all on function public.ingest_listening_batch(uuid, uuid, jsonb) from public, anon, authenticated;
revoke all on function public.reassess_listening_submissions(integer) from public, anon, authenticated;
grant execute on function public.consume_rate_limit(uuid, text, integer, integer) to service_role;
grant execute on function public.register_device(uuid, uuid, text, text, uuid) to service_role;
grant execute on function public.revoke_device(uuid, uuid) to service_role;
grant execute on function public.ingest_listening_batch(uuid, uuid, jsonb) to service_role;
grant execute on function public.reassess_listening_submissions(integer) to service_role;
revoke all on function private.assess_submission(public.listening_session_submissions, private.assessment_policies) from public;
revoke all on function private.active_assessment_policy() from public;
