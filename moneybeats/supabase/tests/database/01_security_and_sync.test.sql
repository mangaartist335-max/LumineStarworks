-- MoneyBeats Phase 4 database tests (pgTAP). Run with: supabase test db
--
-- Two independent accounts (Ana and Ben) check that each person only ever
-- reaches their own records, that server-only functions stay server-only,
-- and that the sync and assessment rules hold. Everything runs inside one
-- transaction and is rolled back.

begin;
select no_plan();

-- ------------------------------------------------------------- set-up

insert into auth.users (instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, raw_user_meta_data, created_at, updated_at)
values
  ('00000000-0000-0000-0000-000000000000', '11111111-1111-4111-8111-111111111111',
   'authenticated', 'authenticated', 'ana@example.test', '', now(),
   '{"username": "Ana_Beats", "display_name": "Ana"}', now(), now()),
  ('00000000-0000-0000-0000-000000000000', '22222222-2222-4222-8222-222222222222',
   'authenticated', 'authenticated', 'ben@example.test', '', now(),
   '{"username": "admin", "display_name": "Ben"}', now(), now());

-- A server session for Ana, used by the device-revocation test.
insert into auth.sessions (id, user_id, created_at, updated_at)
values ('33333333-3333-4333-8333-333333333333', '11111111-1111-4111-8111-111111111111', now(), now());

create temporary table ids (name text primary key, value uuid);
insert into ids values
  ('ana', '11111111-1111-4111-8111-111111111111'),
  ('ben', '22222222-2222-4222-8222-222222222222'),
  ('ana_phone', 'aaaaaaaa-0000-4000-8000-000000000001'),
  ('ana_laptop', 'aaaaaaaa-0000-4000-8000-000000000002'),
  ('ben_phone', 'bbbbbbbb-0000-4000-8000-000000000001');
grant select on ids to authenticated, service_role;

-- --------------------------------------------- structure and grants

select is_empty(
  $$ select tablename from pg_tables where schemaname = 'public' and not rowsecurity $$,
  'Row Level Security is on for every public table'
);

select is_empty(
  $$ select table_name from information_schema.role_table_grants
     where table_schema = 'public' and grantee = 'anon' $$,
  'signed-out visitors (anon) have no table privileges at all'
);

-- Phase 5 adds campaign reward *commitments* (records of what a funded
-- campaign owes, never withdrawable); wallets, balances, ledgers and
-- payouts still don't exist (Phase 6).
select is_empty(
  $$ select tablename from pg_tables where schemaname = 'public'
     and tablename ~ '(wallet|balance|ledger|payout|withdraw|transfer|deposit)' $$,
  'no wallet, balance, ledger, payout, deposit or transfer tables exist'
);

select ok(
  not has_function_privilege('authenticated', 'public.ingest_listening_batch(uuid, uuid, jsonb)', 'execute')
  and not has_function_privilege('authenticated', 'public.register_device(uuid, uuid, text, text, uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.revoke_device(uuid, uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.consume_rate_limit(uuid, text, integer, integer)', 'execute')
  and not has_function_privilege('authenticated', 'public.reassess_listening_submissions(integer)', 'execute')
  and not has_function_privilege('anon', 'public.sync_save_record(text, text, text, jsonb, integer)', 'execute'),
  'server-only functions can''t be called by signed-in users or visitors'
);

-- ------------------------------------------------------- new accounts

select is(
  (select username from public.profiles where id = (select value from ids where name = 'ana')),
  'ana_beats',
  'sign-up creates a profile with the requested username (lower-cased)'
);
select ok(
  (select username from public.profiles where id = (select value from ids where name = 'ben')) ~ '^listener_',
  'a reserved username request falls back to a generated one'
);
select is(
  (select count(*)::int from public.user_preferences
   where user_id in (select value from ids where name in ('ana', 'ben'))),
  2,
  'sign-up creates preferences for each account'
);

-- Devices (as the server would, through the Edge Function).
select is(
  public.register_device((select value from ids where name = 'ana'),
    (select value from ids where name = 'ana_phone'), 'Ana''s phone', 'android',
    '33333333-3333-4333-8333-333333333333') ->> 'status',
  'active', 'a device registers');
select is(
  public.register_device((select value from ids where name = 'ana'),
    (select value from ids where name = 'ana_laptop'), 'Ana''s laptop', 'linux', null) ->> 'status',
  'active', 'a second device registers');
select is(
  public.register_device((select value from ids where name = 'ben'),
    (select value from ids where name = 'ben_phone'), 'Ben''s phone', 'ios', null) ->> 'status',
  'active', 'another person''s device registers');

-- The devices have been signed in for a while.
update public.registered_devices set first_seen_at = now() - interval '30 days';

-- ------------------------------------------------- acting as Ana

set local role authenticated;
set local request.jwt.claims = '{"sub": "11111111-1111-4111-8111-111111111111", "role": "authenticated"}';

select is((select count(*)::int from public.profiles), 1, 'Ana sees exactly one profile');
select is((select id from public.profiles), (select value from ids where name = 'ana'), '... and it is her own');
select is((select count(*)::int from public.user_preferences), 1, 'Ana sees only her own preferences');
select is((select count(*)::int from public.registered_devices), 2, 'Ana sees only her own two devices');

select throws_ok(
  $$ select auth_session_id from public.registered_devices $$,
  '42501', null, 'the Auth session id of a device isn''t readable'
);

-- Updating someone else's profile silently matches nothing.
update public.profiles set display_name = 'Hacked'
where id = (select value from ids where name = 'ben');
reset role;
select is(
  (select display_name from public.profiles where id = (select value from ids where name = 'ben')),
  'Ben', 'Ana can''t change Ben''s profile');
set local role authenticated;
set local request.jwt.claims = '{"sub": "11111111-1111-4111-8111-111111111111", "role": "authenticated"}';

select throws_ok(
  $$ update public.profiles set id = '22222222-2222-4222-8222-222222222222' $$,
  '42501', null, 'a profile can''t be moved to another account');
select throws_ok(
  $$ update public.profiles set username = 'No Spaces!' $$,
  '23514', null, 'usernames are validated on the server');
select throws_ok(
  $$ update public.profiles set username = 'support' $$,
  '23514', null, 'reserved usernames are refused');
select lives_ok(
  $$ update public.profiles set display_name = 'Ana B.', username = 'ana_listens' $$,
  'Ana can change her own display name and username');
select throws_ok(
  $$ update public.profiles set avatar_path = '22222222-2222-4222-8222-222222222222/avatar.png' $$,
  '23514', null, 'a profile can''t point at a picture in someone else''s folder');

-- Preferences: every change bumps the version.
update public.user_preferences set cloud_sync_enabled = true where version = 1;
select is((select version from public.user_preferences), 2, 'preference changes bump the version');
update public.user_preferences set listening_history_enabled = false where version = 1;
select is((select listening_history_enabled from public.user_preferences), true,
  'a change based on an old version doesn''t apply (conflict detected)');

-- Nothing that belongs to the server can be written by a user.
select throws_ok(
  $$ insert into public.registered_devices (device_id, user_id, device_name, platform)
     values (gen_random_uuid(), auth.uid(), 'Sneaky', 'web') $$,
  '42501', null, 'devices can''t be registered directly');
select throws_ok(
  $$ insert into public.listening_session_submissions (user_id, device_id, local_session_id,
       started_at, ended_at, elapsed_playback_ms, media_duration_ms, unique_content_played_ms,
       completion_percentage, session_status, origin, policy_version)
     values (auth.uid(), 'aaaaaaaa-0000-4000-8000-000000000001', 'x', now(), now(), 0, 1, 0, 0,
       'completed', 'signed_in', 1) $$,
  '42501', null, 'listening records can''t be inserted directly');
select throws_ok(
  $$ insert into public.listening_session_assessments (submission_id, user_id,
       assessment_status, assessment_reason, validation_version)
     values (gen_random_uuid(), auth.uid(), 'accepted', 'x', 1) $$,
  '42501', null, 'assessments can''t be created by users');
select throws_ok(
  $$ select public.ingest_listening_batch(auth.uid(), 'aaaaaaaa-0000-4000-8000-000000000001', '[]') $$,
  '42501', null, 'users can''t call the ingestion function');
select throws_ok(
  $$ select public.revoke_device('22222222-2222-4222-8222-222222222222', 'bbbbbbbb-0000-4000-8000-000000000001') $$,
  '42501', null, 'users can''t revoke devices through the server function');
select throws_ok(
  $$ select public.consume_rate_limit(auth.uid(), 'x', 1000000, 60) $$,
  '42501', null, 'users can''t touch rate limits');

reset role;

-- ------------------------------------------- listening ingestion (server)

set local role service_role;

create temporary table acks as
select public.ingest_listening_batch(
  (select value from ids where name = 'ana'),
  (select value from ids where name = 'ana_phone'),
  jsonb_build_array(
    -- A normal, complete listen.
    jsonb_build_object('local_session_id', 'session-good',
      'track_fingerprint', repeat('a', 64),
      'started_at', now() - interval '10 minutes', 'ended_at', now() - interval '7 minutes',
      'elapsed_playback_ms', 180000, 'media_duration_ms', 180000,
      'unique_content_played_ms', 180000, 'completion_percentage', 100,
      'session_status', 'completed', 'reached_end', true,
      'speed_min', 1, 'speed_max', 1, 'client_flags', '[]'::jsonb,
      'origin', 'signed_in', 'policy_version', 1),
    -- More content than real time could play: impossible.
    jsonb_build_object('local_session_id', 'session-impossible',
      'started_at', now() - interval '30 minutes', 'ended_at', now() - interval '29 minutes',
      'elapsed_playback_ms', 10000, 'media_duration_ms', 240000,
      'unique_content_played_ms', 240000, 'completion_percentage', 100,
      'session_status', 'completed', 'origin', 'signed_in', 'policy_version', 1),
    -- Overlaps the good one on the same device.
    jsonb_build_object('local_session_id', 'session-overlap',
      'started_at', now() - interval '9 minutes', 'ended_at', now() - interval '8 minutes',
      'elapsed_playback_ms', 60000, 'media_duration_ms', 200000,
      'unique_content_played_ms', 60000, 'completion_percentage', 30,
      'session_status', 'skipped', 'origin', 'signed_in', 'policy_version', 1),
    -- Faster than the app allows.
    jsonb_build_object('local_session_id', 'session-speed',
      'started_at', now() - interval '60 minutes', 'ended_at', now() - interval '58 minutes',
      'elapsed_playback_ms', 100000, 'media_duration_ms', 300000,
      'unique_content_played_ms', 300000, 'completion_percentage', 100,
      'session_status', 'completed', 'speed_min', 3, 'speed_max', 3,
      'origin', 'signed_in', 'policy_version', 1),
    -- Recorded as a guest and linked later.
    jsonb_build_object('local_session_id', 'session-guest',
      'started_at', now() - interval '3 days', 'ended_at', now() - interval '3 days' + interval '3 minutes',
      'elapsed_playback_ms', 180000, 'media_duration_ms', 180000,
      'unique_content_played_ms', 180000, 'completion_percentage', 100,
      'session_status', 'completed', 'origin', 'guest_linked', 'policy_version', 1),
    -- Ends before it starts.
    jsonb_build_object('local_session_id', 'session-backwards',
      'started_at', now() - interval '20 minutes', 'ended_at', now() - interval '25 minutes',
      'elapsed_playback_ms', 1000, 'media_duration_ms', 180000,
      'unique_content_played_ms', 1000, 'completion_percentage', 0.56,
      'session_status', 'skipped', 'origin', 'signed_in', 'policy_version', 1)
  )) as result;

create temporary table ack_items as
select value ->> 'local_session_id' as id, value ->> 'result' as result,
       value ->> 'assessment_status' as status, value ->> 'assessment_reason' as reason
from acks, jsonb_array_elements(acks.result);

select is((select status from ack_items where id = 'session-good'), 'accepted',
  'a consistent listen is accepted');
select is((select reason from ack_items where id = 'session-impossible'), 'impossible_progression',
  'content beyond what real time allows is rejected');
select is((select status from ack_items where id = 'session-overlap'), 'flagged',
  'overlapping sessions on one device are flagged');
select is((select reason from ack_items where id = 'session-overlap'), 'conflicting_session',
  '... as a conflicting session');
select is((select status from ack_items where id = 'session-speed'), 'rejected',
  'a playback speed outside the app''s range is rejected');
select ok(
  (select 'unexpected_speed' = any (a.reason_codes)
   from public.listening_session_assessments a
   join public.listening_session_submissions s using (submission_id)
   where s.local_session_id = 'session-speed'),
  '... with the unexpected speed noted');
select is((select reason from ack_items where id = 'session-guest'), 'guest_history',
  'guest history linked later is flagged as such');
select is((select reason from ack_items where id = 'session-backwards'), 'inconsistent_timestamps',
  'a session that ends before it starts is rejected');

select is(
  (select public.ingest_listening_batch(
    (select value from ids where name = 'ana'), (select value from ids where name = 'ana_phone'),
    jsonb_build_array(jsonb_build_object('local_session_id', 'session-good',
      'started_at', now() - interval '10 minutes', 'ended_at', now() - interval '7 minutes',
      'elapsed_playback_ms', 180000, 'media_duration_ms', 180000,
      'unique_content_played_ms', 180000, 'completion_percentage', 100,
      'session_status', 'completed', 'origin', 'signed_in', 'policy_version', 1))
  ) -> 0 ->> 'result'),
  'duplicate', 'sending the same session again is acknowledged as a duplicate');
select is(
  (select count(*)::int from public.listening_session_submissions where local_session_id = 'session-good'),
  1, '... and stored only once');

-- The same local id from another device is noted.
select is(
  (select public.ingest_listening_batch(
    (select value from ids where name = 'ana'), (select value from ids where name = 'ana_laptop'),
    jsonb_build_array(jsonb_build_object('local_session_id', 'session-good',
      'started_at', now() - interval '2 hours', 'ended_at', now() - interval '2 hours' + interval '3 minutes',
      'elapsed_playback_ms', 180000, 'media_duration_ms', 180000,
      'unique_content_played_ms', 180000, 'completion_percentage', 100,
      'session_status', 'completed', 'origin', 'signed_in', 'policy_version', 1))
  ) -> 0 ->> 'assessment_reason'),
  'repeated_session_id', 'a session id reused on another device is flagged');

select is(
  (select count(*)::int from public.listening_session_assessments where financially_eligible),
  0, 'no listening record is financially eligible');

select throws_ok(
  $$ update public.listening_session_assessments set financially_eligible = true $$,
  '23514', null, 'even the server can''t mark a listening record as eligible for money in Phase 4');

reset role;

-- Turning sync off on the server stops uploads.
update public.user_preferences set cloud_sync_enabled = false
where user_id = (select value from ids where name = 'ben');
set local role service_role;
select throws_ok(
  $$ select public.ingest_listening_batch('22222222-2222-4222-8222-222222222222',
       'bbbbbbbb-0000-4000-8000-000000000001', '[]') $$,
  'P0001', 'sync_disabled', 'uploads are refused while sync is switched off');
select throws_ok(
  $$ select public.ingest_listening_batch('11111111-1111-4111-8111-111111111111',
       'bbbbbbbb-0000-4000-8000-000000000001', '[]') $$,
  'P0001', 'device_not_registered', 'a device that belongs to someone else is refused');
reset role;

-- ------------------------------------------ reading listening records

set local role authenticated;
set local request.jwt.claims = '{"sub": "22222222-2222-4222-8222-222222222222", "role": "authenticated"}';
select is((select count(*)::int from public.listening_session_submissions), 0,
  'Ben can''t see Ana''s listening records');
select is((select count(*)::int from public.listening_session_assessments), 0,
  'Ben can''t see Ana''s assessments');
delete from public.listening_session_submissions;
reset role;
select is((select count(*)::int from public.listening_session_submissions), 7,
  'Ben can''t delete Ana''s listening records');

set local role authenticated;
set local request.jwt.claims = '{"sub": "11111111-1111-4111-8111-111111111111", "role": "authenticated"}';
select is((select count(*)::int from public.listening_session_submissions), 7,
  'Ana sees all of her own listening records');
select throws_ok(
  $$ update public.listening_session_assessments set assessment_status = 'accepted' $$,
  '42501', null, 'Ana can''t change the server''s assessments');

-- --------------------------------------- presets: versions and tombstones

select is(public.sync_save_record('audio_preset', 'preset-1', 'Late Night', '{"speed": 0.9}', 0) ->> 'status',
  'saved', 'a new preset is saved');
select is(public.sync_save_record('audio_preset', 'preset-1', 'Late Night 2', '{"speed": 0.85}', 1) ->> 'version',
  '2', 'saving from the latest version moves it to version 2');
select is(public.sync_save_record('audio_preset', 'preset-1', 'Old edit', '{"speed": 1.2}', 1) ->> 'status',
  'conflict', 'saving from an old version is a conflict');
select is((select preset_name from public.synced_audio_presets where preset_id = 'preset-1'),
  'Late Night 2', '... and doesn''t overwrite the newer save');
select throws_ok(
  $$ update public.synced_audio_presets set user_id = '22222222-2222-4222-8222-222222222222' $$,
  '42501', null, 'a preset can''t be given to another account');
select is(public.sync_delete_record('audio_preset', 'preset-1', 2) ->> 'status',
  'deleted', 'a preset is deleted');
select is((select count(*)::int from public.sync_tombstones where record_id = 'preset-1'), 1,
  '... leaving a tombstone');
select is(public.sync_save_record('audio_preset', 'preset-1', 'Back again', '{}', 2) ->> 'status',
  'deleted', 'an offline device can''t bring a deleted preset back');
select throws_ok(
  $$ insert into public.synced_audio_presets (preset_id, preset_name, preset_parameters)
     values ('preset-1', 'Sneaky', '{}') $$,
  'P0001', 'record_deleted', '... not even with a direct insert');

select is(public.sync_save_record('playlist', 'list-1', 'Road Trip',
  '{"tracks": [{"fingerprint": "abc", "title": "Song"}]}', 0) ->> 'status',
  'saved', 'a playlist is saved');

-- Ana clears her synced history.
select is(public.delete_cloud_listening_history() ->> 'removed', '7',
  'clearing history removes the synced records');

reset role;

-- Ben uses the same ids for his own records: no clash, no access.
set local role authenticated;
set local request.jwt.claims = '{"sub": "22222222-2222-4222-8222-222222222222", "role": "authenticated"}';
select is((select count(*)::int from public.synced_playlists), 0, 'Ben can''t see Ana''s playlists');
select is((select count(*)::int from public.sync_tombstones), 0, 'Ben can''t see Ana''s tombstones');
select is(public.sync_save_record('playlist', 'list-1', 'Ben''s list', '{"tracks": []}', 0) ->> 'status',
  'saved', 'Ben can use the same id for his own playlist');
select is(public.sync_delete_record('audio_preset', 'preset-1') ->> 'status',
  'missing', 'Ben can''t delete Ana''s preset');

-- Consents.
insert into public.user_consents (consent_type, policy_version) values ('research_participation', '2026-11');
update public.user_consents set revoked_at = now();
select ok((select revoked_at is not null from public.user_consents), 'consent can be withdrawn');
select throws_ok(
  $$ update public.user_consents set revoked_at = null $$,
  '42501', null, 'a withdrawn consent can''t be quietly restored');

-- Profile pictures: own folder only.
select lives_ok(
  $$ insert into storage.objects (bucket_id, name, owner_id)
     values ('avatars', '22222222-2222-4222-8222-222222222222/avatar-1.png', auth.uid()::text) $$,
  'Ben can upload to his own avatar folder');
select throws_ok(
  $$ insert into storage.objects (bucket_id, name, owner_id)
     values ('avatars', '11111111-1111-4111-8111-111111111111/avatar-1.png', auth.uid()::text) $$,
  '42501', null, 'Ben can''t upload into Ana''s folder');
reset role;

-- After clearing, an old device can't upload that history again.
set local role service_role;
select is(
  (select public.ingest_listening_batch(
    (select value from ids where name = 'ana'), (select value from ids where name = 'ana_phone'),
    jsonb_build_array(jsonb_build_object('local_session_id', 'session-old',
      'started_at', now() - interval '1 day', 'ended_at', now() - interval '1 day' + interval '3 minutes',
      'elapsed_playback_ms', 180000, 'media_duration_ms', 180000,
      'unique_content_played_ms', 180000, 'completion_percentage', 100,
      'session_status', 'completed', 'origin', 'signed_in', 'policy_version', 1))
  ) -> 0 ->> 'result'),
  'cleared', 'history cleared by the user stays cleared');

-- Rate limits.
select ok(public.consume_rate_limit((select value from ids where name = 'ana'), 'test', 2, 60), 'first call allowed');
select ok(public.consume_rate_limit((select value from ids where name = 'ana'), 'test', 2, 60), 'second call allowed');
select ok(not public.consume_rate_limit((select value from ids where name = 'ana'), 'test', 2, 60),
  'third call within the window is refused');

-- Revoking a device ends its server session and blocks its uploads.
select is(public.revoke_device((select value from ids where name = 'ana'),
  (select value from ids where name = 'ana_phone')) ->> 'session_ended', 'true',
  'revoking a device ends its Auth session');
reset role;
select is((select count(*)::int from auth.sessions where id = '33333333-3333-4333-8333-333333333333'), 0,
  '... the session is gone');
set local role service_role;
select throws_ok(
  $$ select public.ingest_listening_batch('11111111-1111-4111-8111-111111111111',
       'aaaaaaaa-0000-4000-8000-000000000001', '[]') $$,
  'P0001', 'device_revoked', 'a revoked device can''t upload');
select is(public.register_device((select value from ids where name = 'ana'),
  (select value from ids where name = 'ana_phone'), 'Ana''s phone', 'android', null) ->> 'status',
  'revoked', 'a revoked device can''t register itself again');
reset role;

-- ------------------------------------------------------ account deletion

delete from auth.users where id = (select value from ids where name = 'ana');
select is(
  (select count(*)::int from public.profiles where id = (select value from ids where name = 'ana'))
  + (select count(*)::int from public.user_preferences where user_id = (select value from ids where name = 'ana'))
  + (select count(*)::int from public.registered_devices where user_id = (select value from ids where name = 'ana'))
  + (select count(*)::int from public.listening_session_submissions where user_id = (select value from ids where name = 'ana'))
  + (select count(*)::int from public.synced_playlists where user_id = (select value from ids where name = 'ana'))
  + (select count(*)::int from public.sync_tombstones where user_id = (select value from ids where name = 'ana')),
  0, 'deleting an account removes all of its cloud records');
select is((select count(*)::int from public.profiles where id = (select value from ids where name = 'ben')),
  1, 'the other account is untouched');

select * from finish();
rollback;
