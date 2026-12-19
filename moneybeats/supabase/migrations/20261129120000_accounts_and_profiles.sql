-- MoneyBeats Phase 4, part 1: accounts.
--
-- Profiles and preferences for every Supabase Auth user, created by a
-- trigger when the account is created. Personal music files never come here:
-- the cloud only holds account details and the records the user chooses to
-- sync.
--
-- Security model used throughout:
--   * Row Level Security on every table in the exposed `public` schema.
--   * Grants are explicit and minimal: `anon` gets nothing, `authenticated`
--     only the columns it may read or change. Defaults are revoked first.
--   * Ownership always comes from auth.uid() (the verified token), never
--     from user-editable metadata.
--   * Internal helpers live in the `private` schema, which the Data API
--     doesn't expose.

create schema if not exists private;
revoke all on schema private from public;
revoke all on schema private from anon, authenticated;

-- ---------------------------------------------------------------- helpers

-- Usernames people can't take.
create or replace function private.is_reserved_username(name text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select name = any (array[
    'admin', 'administrator', 'moneybeats', 'support', 'root', 'system',
    'staff', 'official', 'help', 'security', 'moderator', 'null', 'undefined'
  ]);
$$;

-- Keeps updated_at honest (the client never sets it).
create or replace function private.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

-- ---------------------------------------------------------------- profiles

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null,
  display_name text not null,
  avatar_path text,
  preferred_currency text not null default 'USD',
  preferred_language text not null default 'en',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_username_format
    check (username ~ '^[a-z0-9_]{3,24}$'),
  constraint profiles_username_not_reserved
    check (not private.is_reserved_username(username)),
  constraint profiles_display_name_length
    check (char_length(btrim(display_name)) between 1 and 50),
  constraint profiles_display_name_clean
    check (display_name !~ '[[:cntrl:]]'),
  -- Avatars live in the user's own folder of the avatars bucket.
  constraint profiles_avatar_in_own_folder
    check (
      avatar_path is null
      or avatar_path ~ ('^' || id::text || '/[A-Za-z0-9_-]{1,64}\.(png|jpg|jpeg|webp)$')
    ),
  constraint profiles_currency_code
    check (preferred_currency ~ '^[A-Z]{3}$'),
  constraint profiles_language_tag
    check (preferred_language ~ '^[a-z]{2,3}(-[A-Z]{2})?$')
);

create unique index profiles_username_key on public.profiles (username);

comment on table public.profiles is
  'One profile per account. The email address stays in Supabase Auth.';

create trigger profiles_touch_updated_at
  before update on public.profiles
  for each row execute function private.touch_updated_at();

-- The id and creation date never change.
create or replace function private.protect_profile_identity()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.id is distinct from old.id then
    raise exception 'A profile can''t change owner' using errcode = '42501';
  end if;
  new.created_at := old.created_at;
  return new;
end;
$$;

create trigger profiles_protect_identity
  before update on public.profiles
  for each row execute function private.protect_profile_identity();

alter table public.profiles enable row level security;

create policy "Profiles: read your own"
  on public.profiles for select
  to authenticated
  using ((select auth.uid()) = id);

create policy "Profiles: update your own"
  on public.profiles for update
  to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- Profiles are created by the sign-up trigger and removed with the account,
-- so there are no insert or delete policies.
revoke all on table public.profiles from anon, authenticated;
grant select on table public.profiles to authenticated;
grant update (username, display_name, avatar_path, preferred_currency, preferred_language)
  on table public.profiles to authenticated;

-- ------------------------------------------------------------- preferences

create table public.user_preferences (
  user_id uuid primary key references auth.users (id) on delete cascade,
  theme_preference text not null default 'dark',
  cloud_sync_enabled boolean not null default true,
  listening_history_enabled boolean not null default true,
  notification_preferences jsonb not null default '{}'::jsonb,
  audio_preferences jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  version integer not null default 1,
  constraint preferences_theme check (theme_preference in ('dark', 'system')),
  constraint preferences_notifications_object
    check (jsonb_typeof(notification_preferences) = 'object'
      and pg_column_size(notification_preferences) <= 4096),
  constraint preferences_audio_object
    check (jsonb_typeof(audio_preferences) = 'object'
      and pg_column_size(audio_preferences) <= 8192),
  constraint preferences_version_positive check (version >= 1)
);

-- Every change bumps the version, so two devices editing at once can see
-- the conflict (clients update with `where version = <the one they saw>`).
create or replace function private.bump_preferences_version()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.user_id is distinct from old.user_id then
    raise exception 'Preferences can''t change owner' using errcode = '42501';
  end if;
  new.version := old.version + 1;
  new.updated_at := now();
  return new;
end;
$$;

create trigger user_preferences_bump_version
  before update on public.user_preferences
  for each row execute function private.bump_preferences_version();

alter table public.user_preferences enable row level security;

create policy "Preferences: read your own"
  on public.user_preferences for select
  to authenticated
  using ((select auth.uid()) = user_id);

create policy "Preferences: update your own"
  on public.user_preferences for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

revoke all on table public.user_preferences from anon, authenticated;
grant select on table public.user_preferences to authenticated;
grant update (
  theme_preference, cloud_sync_enabled, listening_history_enabled,
  notification_preferences, audio_preferences
) on table public.user_preferences to authenticated;

-- ----------------------------------------------------------------- consents

create table public.user_consents (
  consent_id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  consent_type text not null,
  policy_version text not null,
  granted_at timestamptz not null default now(),
  revoked_at timestamptz,
  constraint consents_type check (consent_type in (
    'research_participation', 'cloud_sync', 'terms_of_service', 'privacy_policy'
  )),
  constraint consents_policy_version check (policy_version ~ '^[A-Za-z0-9._-]{1,32}$'),
  constraint consents_revoked_after_granted
    check (revoked_at is null or revoked_at >= granted_at)
);

-- At most one active consent of each type.
create unique index user_consents_one_active
  on public.user_consents (user_id, consent_type)
  where revoked_at is null;

-- Consent can only be revoked, never edited or un-revoked; the server sets
-- the time.
create or replace function private.guard_consent_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.revoked_at is not null then
    raise exception 'This consent was already withdrawn' using errcode = '42501';
  end if;
  if new.user_id is distinct from old.user_id
    or new.consent_type is distinct from old.consent_type
    or new.policy_version is distinct from old.policy_version
    or new.granted_at is distinct from old.granted_at then
    raise exception 'Only withdrawing a consent is allowed' using errcode = '42501';
  end if;
  if new.revoked_at is not null then
    new.revoked_at := now();
  end if;
  return new;
end;
$$;

create trigger user_consents_guard_update
  before update on public.user_consents
  for each row execute function private.guard_consent_update();

alter table public.user_consents enable row level security;

create policy "Consents: read your own"
  on public.user_consents for select
  to authenticated
  using ((select auth.uid()) = user_id);

create policy "Consents: give your own"
  on public.user_consents for insert
  to authenticated
  with check ((select auth.uid()) = user_id and revoked_at is null);

create policy "Consents: withdraw your own"
  on public.user_consents for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

revoke all on table public.user_consents from anon, authenticated;
grant select on table public.user_consents to authenticated;
grant insert (consent_type, policy_version) on table public.user_consents to authenticated;
grant update (revoked_at) on table public.user_consents to authenticated;

-- -------------------------------------------------------- new account setup

-- Runs when Supabase Auth creates a user. The requested username and
-- display name from sign-up are only suggestions for the profile (they're
-- validated here and never used for authorisation).
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  wanted text := lower(btrim(coalesce(new.raw_user_meta_data ->> 'username', '')));
  name text := btrim(coalesce(new.raw_user_meta_data ->> 'display_name', ''));
  fallback text := 'listener_' || substr(replace(new.id::text, '-', ''), 1, 10);
begin
  if wanted !~ '^[a-z0-9_]{3,24}$' or private.is_reserved_username(wanted) then
    wanted := fallback;
  end if;
  if char_length(name) not between 1 and 50 or name ~ '[[:cntrl:]]' then
    name := 'MoneyBeats Listener';
  end if;

  begin
    insert into public.profiles (id, username, display_name)
    values (new.id, wanted, name);
  exception when unique_violation then
    -- Someone already has that username: start with a unique one instead.
    insert into public.profiles (id, username, display_name)
    values (new.id, fallback, name);
  end;

  insert into public.user_preferences (user_id) values (new.id);
  return new;
end;
$$;

revoke all on function private.handle_new_user() from public, anon, authenticated;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();
