// POST /functions/v1/export-data
//
// Returns a copy of everything MoneyBeats keeps in the cloud for the
// signed-in user, as JSON. Every read runs as the user, so Row Level
// Security guarantees only their own records are included.

import { requireUser } from '../_shared/auth.ts';
import { json, serve } from '../_shared/http.ts';
import { enforceRateLimit, LIMITS } from '../_shared/limits.ts';
import { readEnv, userSelect } from '../_shared/supabase.ts';

serve('export-data', async (req) => {
  const env = readEnv();
  const user = await requireUser(req, env);
  await enforceRateLimit(env, user.id, LIMITS.exportData);

  const read = <T>(table: string, query: string) => userSelect<T>(env, user.token, table, query);
  const [
    profile, preferences, devices, listening, assessments, presets, playlists, consents, tombstones,
  ] = await Promise.all([
    read('profiles', 'select=*'),
    read('user_preferences', 'select=*'),
    read('registered_devices',
      'select=device_id,device_name,platform,first_seen_at,last_seen_at,revoked_at'),
    read('listening_session_submissions', 'select=*&order=started_at.desc&limit=20000'),
    read('listening_session_assessments', 'select=*&limit=20000'),
    read('synced_audio_presets', 'select=*'),
    read('synced_playlists', 'select=*'),
    read('user_consents', 'select=*'),
    read('sync_tombstones', 'select=*'),
  ]);

  return json({
    format: 'moneybeats-account-export',
    format_version: 1,
    exported_at: new Date().toISOString(),
    account: {
      id: user.account.id,
      email: user.account.email,
      email_confirmed_at: user.account.email_confirmed_at,
      created_at: user.account.created_at,
      last_sign_in_at: user.account.last_sign_in_at,
    },
    profile: profile[0] ?? null,
    preferences: preferences[0] ?? null,
    devices,
    listening_records: listening,
    listening_assessments: assessments,
    audio_presets: presets,
    playlists,
    consents,
    deletion_markers: tombstones,
    notes: [
      'Music files are never uploaded, so none are included.',
      'Wallet: rewards are not active yet. No balances exist.',
    ],
  }, 200, { 'Content-Disposition': 'attachment; filename="moneybeats-export.json"' });
});
