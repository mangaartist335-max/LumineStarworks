-- MoneyBeats Phase 4, part 3: synced Studio presets and playlists,
-- deletion markers (tombstones), clearing history, and profile pictures.
--
-- Every synced record carries a version. A device saves with the version it
-- last saw; if the server has moved on, the save is refused as a conflict
-- and the device decides what to keep. Deleting leaves a tombstone, so a
-- device that was offline can't bring the record back.

-- ------------------------------------------------------------- tombstones

create table public.sync_tombstones (
  user_id uuid not null references auth.users (id) on delete cascade,
  record_type text not null,
  record_id text not null,
  deleted_at timestamptz not null default now(),
  version integer not null default 1,
  primary key (user_id, record_type, record_id),
  constraint tombstones_type check (record_type in ('audio_preset', 'playlist', 'listening_history')),
  constraint tombstones_id check (record_id ~ '^[A-Za-z0-9_-]{1,64}$')
);

create index sync_tombstones_changes on public.sync_tombstones (user_id, deleted_at);

alter table public.sync_tombstones enable row level security;

create policy "Tombstones: read your own"
  on public.sync_tombstones for select
  to authenticated
  using ((select auth.uid()) = user_id);

-- Written only by triggers and server functions.
revoke all on table public.sync_tombstones from anon, authenticated;
grant select on table public.sync_tombstones to authenticated;

-- ------------------------------------------------------ synced records

create table public.synced_audio_presets (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  preset_id text not null,
  preset_name text not null,
  preset_parameters jsonb not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version integer not null default 1,
  primary key (user_id, preset_id),
  constraint presets_id check (preset_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  constraint presets_name check (
    char_length(btrim(preset_name)) between 1 and 40 and preset_name !~ '[[:cntrl:]]'
  ),
  constraint presets_parameters check (
    jsonb_typeof(preset_parameters) = 'object' and pg_column_size(preset_parameters) <= 8192
  ),
  constraint presets_version check (version >= 1)
);

create table public.synced_playlists (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  playlist_id text not null,
  playlist_name text not null,
  -- {"tracks": [{"fingerprint", "title", "artist", "duration_ms"}]}: song
  -- references only. The music itself stays on each device.
  playlist_metadata jsonb not null default '{"tracks": []}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  version integer not null default 1,
  primary key (user_id, playlist_id),
  constraint playlists_id check (playlist_id ~ '^[A-Za-z0-9_-]{1,64}$'),
  constraint playlists_name check (
    char_length(btrim(playlist_name)) between 1 and 80 and playlist_name !~ '[[:cntrl:]]'
  ),
  constraint playlists_metadata check (
    jsonb_typeof(playlist_metadata) = 'object'
    and jsonb_typeof(coalesce(playlist_metadata -> 'tracks', '[]'::jsonb)) = 'array'
    and jsonb_array_length(coalesce(playlist_metadata -> 'tracks', '[]'::jsonb)) <= 2000
    and pg_column_size(playlist_metadata) <= 262144
  ),
  constraint playlists_version check (version >= 1)
);

create index synced_presets_changes on public.synced_audio_presets (user_id, updated_at);
create index synced_playlists_changes on public.synced_playlists (user_id, updated_at);

-- The server owns versions and timestamps, refuses to bring back deleted
-- records, and never lets a record change owner or id.
create or replace function private.synced_record_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  kind text := tg_argv[0];
  id_column text := case tg_argv[0] when 'audio_preset' then 'preset_id' else 'playlist_id' end;
  rec_id text;
begin
  if tg_op = 'INSERT' then
    rec_id := to_jsonb(new) ->> id_column;
    if exists (
      select 1 from public.sync_tombstones t
      where t.user_id = new.user_id and t.record_type = kind and t.record_id = rec_id
    ) then
      raise exception 'record_deleted' using errcode = 'P0001',
        detail = 'This record was deleted on another device.';
    end if;
    new.version := 1;
    new.created_at := now();
    new.updated_at := now();
    return new;
  end if;

  -- UPDATE
  if new.user_id is distinct from old.user_id
    or (to_jsonb(new) ->> id_column) is distinct from (to_jsonb(old) ->> id_column) then
    raise exception 'A synced record can''t change owner or id' using errcode = '42501';
  end if;
  new.version := old.version + 1;
  new.created_at := old.created_at;
  new.updated_at := now();
  return new;
end;
$$;

-- Deleting leaves a tombstone with the next version number.
create or replace function private.synced_record_tombstone()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  kind text := tg_argv[0];
  rec_id text := to_jsonb(old) ->> (case kind when 'audio_preset' then 'preset_id' else 'playlist_id' end);
begin
  -- When the whole account is being deleted there's nothing to protect.
  if not exists (select 1 from auth.users where id = old.user_id) then
    return old;
  end if;
  insert into public.sync_tombstones (user_id, record_type, record_id, deleted_at, version)
  values (old.user_id, kind, rec_id, now(), old.version + 1)
  on conflict (user_id, record_type, record_id)
  do update set deleted_at = excluded.deleted_at, version = excluded.version;
  return old;
end;
$$;

create trigger synced_presets_guard
  before insert or update on public.synced_audio_presets
  for each row execute function private.synced_record_guard('audio_preset');
create trigger synced_presets_tombstone
  after delete on public.synced_audio_presets
  for each row execute function private.synced_record_tombstone('audio_preset');
create trigger synced_playlists_guard
  before insert or update on public.synced_playlists
  for each row execute function private.synced_record_guard('playlist');
create trigger synced_playlists_tombstone
  after delete on public.synced_playlists
  for each row execute function private.synced_record_tombstone('playlist');

revoke all on function private.synced_record_guard() from public, anon, authenticated;
revoke all on function private.synced_record_tombstone() from public, anon, authenticated;

alter table public.synced_audio_presets enable row level security;
alter table public.synced_playlists enable row level security;

create policy "Presets: read your own" on public.synced_audio_presets
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Presets: add your own" on public.synced_audio_presets
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Presets: change your own" on public.synced_audio_presets
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy "Presets: delete your own" on public.synced_audio_presets
  for delete to authenticated using ((select auth.uid()) = user_id);

create policy "Playlists: read your own" on public.synced_playlists
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Playlists: add your own" on public.synced_playlists
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Playlists: change your own" on public.synced_playlists
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
create policy "Playlists: delete your own" on public.synced_playlists
  for delete to authenticated using ((select auth.uid()) = user_id);

revoke all on table public.synced_audio_presets from anon, authenticated;
revoke all on table public.synced_playlists from anon, authenticated;
grant select, delete on table public.synced_audio_presets to authenticated;
grant insert (preset_id, preset_name, preset_parameters) on table public.synced_audio_presets to authenticated;
grant update (preset_name, preset_parameters) on table public.synced_audio_presets to authenticated;
grant select, delete on table public.synced_playlists to authenticated;
grant insert (playlist_id, playlist_name, playlist_metadata) on table public.synced_playlists to authenticated;
grant update (playlist_name, playlist_metadata) on table public.synced_playlists to authenticated;

-- ------------------------------------------- save / delete with versions

-- Saves a preset or playlist only if the server still has the version the
-- device last saw (p_base_version; 0 for a new record). Runs as the caller,
-- so Row Level Security applies. Returns one of:
--   {"status": "saved", "version": n}
--   {"status": "conflict", "version": n}   (someone else saved first)
--   {"status": "deleted"}                  (deleted on another device)
create or replace function public.sync_save_record(
  p_record_type text,
  p_record_id text,
  p_name text,
  p_data jsonb,
  p_base_version integer
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  current_version integer;
  saved_version integer;
begin
  if uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if p_record_type not in ('audio_preset', 'playlist') then
    raise exception 'unknown_record_type' using errcode = '22023';
  end if;

  if exists (
    select 1 from public.sync_tombstones
    where user_id = uid and record_type = p_record_type and record_id = p_record_id
  ) then
    return jsonb_build_object('status', 'deleted');
  end if;

  if p_record_type = 'audio_preset' then
    select version into current_version from public.synced_audio_presets
    where user_id = uid and preset_id = p_record_id;
  else
    select version into current_version from public.synced_playlists
    where user_id = uid and playlist_id = p_record_id;
  end if;

  if current_version is null then
    if coalesce(p_base_version, 0) <> 0 then
      -- The device thinks it exists, but the server has neither the record
      -- nor a tombstone: treat it as new.
      null;
    end if;
    begin
      if p_record_type = 'audio_preset' then
        insert into public.synced_audio_presets (preset_id, preset_name, preset_parameters)
        values (p_record_id, p_name, p_data)
        returning version into saved_version;
      else
        insert into public.synced_playlists (playlist_id, playlist_name, playlist_metadata)
        values (p_record_id, p_name, p_data)
        returning version into saved_version;
      end if;
    exception when unique_violation then
      -- Another save won the race.
      return jsonb_build_object('status', 'conflict');
    end;
    return jsonb_build_object('status', 'saved', 'version', saved_version);
  end if;

  if current_version <> coalesce(p_base_version, 0) then
    return jsonb_build_object('status', 'conflict', 'version', current_version);
  end if;

  if p_record_type = 'audio_preset' then
    update public.synced_audio_presets
    set preset_name = p_name, preset_parameters = p_data
    where user_id = uid and preset_id = p_record_id and version = p_base_version
    returning version into saved_version;
  else
    update public.synced_playlists
    set playlist_name = p_name, playlist_metadata = p_data
    where user_id = uid and playlist_id = p_record_id and version = p_base_version
    returning version into saved_version;
  end if;

  if saved_version is null then
    return jsonb_build_object('status', 'conflict');
  end if;
  return jsonb_build_object('status', 'saved', 'version', saved_version);
end;
$$;

-- Deletes a preset or playlist (leaving a tombstone). With a base version,
-- only deletes if nobody changed it since.
create or replace function public.sync_delete_record(
  p_record_type text,
  p_record_id text,
  p_base_version integer default null
)
returns jsonb
language plpgsql
security invoker
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  removed integer;
begin
  if uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if p_record_type = 'audio_preset' then
    delete from public.synced_audio_presets
    where user_id = uid and preset_id = p_record_id
      and (p_base_version is null or version = p_base_version);
  elsif p_record_type = 'playlist' then
    delete from public.synced_playlists
    where user_id = uid and playlist_id = p_record_id
      and (p_base_version is null or version = p_base_version);
  else
    raise exception 'unknown_record_type' using errcode = '22023';
  end if;
  get diagnostics removed = row_count;

  if removed > 0 then
    return jsonb_build_object('status', 'deleted');
  end if;
  if exists (
    select 1 from public.sync_tombstones
    where user_id = uid and record_type = p_record_type and record_id = p_record_id
  ) then
    return jsonb_build_object('status', 'deleted');
  end if;
  if (p_record_type = 'audio_preset' and exists (
        select 1 from public.synced_audio_presets where user_id = uid and preset_id = p_record_id))
    or (p_record_type = 'playlist' and exists (
        select 1 from public.synced_playlists where user_id = uid and playlist_id = p_record_id)) then
    return jsonb_build_object('status', 'conflict');
  end if;
  return jsonb_build_object('status', 'missing');
end;
$$;

-- Clears the user's synced listening history and remembers when, so a
-- device that still has older records can't upload them again.
create or replace function public.delete_cloud_listening_history()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  removed integer;
begin
  if uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  delete from public.listening_session_submissions where user_id = uid;
  get diagnostics removed = row_count;
  insert into public.sync_tombstones (user_id, record_type, record_id, deleted_at)
  values (uid, 'listening_history', 'all', now())
  on conflict (user_id, record_type, record_id)
  do update set deleted_at = excluded.deleted_at,
                version = public.sync_tombstones.version + 1;
  return jsonb_build_object('status', 'cleared', 'removed', removed);
end;
$$;

revoke all on function public.sync_save_record(text, text, text, jsonb, integer) from public, anon;
revoke all on function public.sync_delete_record(text, text, integer) from public, anon;
revoke all on function public.delete_cloud_listening_history() from public, anon;
grant execute on function public.sync_save_record(text, text, text, jsonb, integer) to authenticated;
grant execute on function public.sync_delete_record(text, text, integer) to authenticated;
grant execute on function public.delete_cloud_listening_history() to authenticated;

-- ----------------------------------------------------------- profile pictures

-- A private bucket: each person can only reach the files in their own
-- folder (<user id>/...). Small images only.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 2097152, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create policy "Avatars: read your own"
  on storage.objects for select
  to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "Avatars: upload your own"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "Avatars: replace your own"
  on storage.objects for update
  to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "Avatars: remove your own"
  on storage.objects for delete
  to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
