// POST /functions/v1/campaign-asset
//
// { action: 'finalize', campaign_id }
//   A business owner or manager has uploaded an artist discovery track to
//   campaign-audio/<organization>/<campaign>/track.mp3. The server reads the
//   file itself, checks it's an MP3, and records its SHA-256 fingerprint
//   (listens are later matched against it). Client-supplied fingerprints
//   are never used.
//
// { action: 'download_url', participation_id }
//   A listener with a live participation gets a 10-minute download link to
//   the campaign track. Nobody else can read the bucket.

import { requireUser } from '../_shared/auth.ts';
import {
  CAMPAIGN_AUDIO_BUCKET,
  databaseFailure,
  downloadObject,
  looksLikeMp3,
  MAX_CAMPAIGN_AUDIO_BYTES,
  sha256Hex,
  signedUrl,
  validateAssetRequest,
} from '../_shared/commerce.ts';
import { HttpError, json, readJson, serve } from '../_shared/http.ts';
import { enforceRateLimit, LIMITS } from '../_shared/limits.ts';
import { readEnv, serviceRpc, userSelect } from '../_shared/supabase.ts';

serve('campaign-asset', async (req) => {
  const env = readEnv();
  const user = await requireUser(req, env);
  await enforceRateLimit(env, user.id, LIMITS.campaignAsset);
  const request = validateAssetRequest(await readJson(req, 4 * 1024));

  if (request.action === 'finalize') {
    // Row Level Security decides whether this user can see the campaign.
    const rows = await userSelect<{ organization_id: string }>(
      env, user.token, 'commercial_campaigns',
      `select=organization_id&campaign_id=eq.${request.campaignId}`,
    );
    if (rows.length !== 1) throw new HttpError(404, 'not_found', 'That campaign wasn\'t found.');
    const path = `${rows[0].organization_id}/${request.campaignId}/track.mp3`;
    const bytes = await downloadObject(env, CAMPAIGN_AUDIO_BUCKET, path, MAX_CAMPAIGN_AUDIO_BYTES);
    if (!looksLikeMp3(bytes)) {
      throw new HttpError(400, 'not_mp3', 'That file doesn\'t look like an MP3.');
    }
    const sha256 = await sha256Hex(bytes);
    try {
      await serviceRpc(env, 'finalize_campaign_asset', {
        p_user: user.id,
        p_campaign: request.campaignId,
        p_path: path,
        p_sha256: sha256,
        p_bytes: bytes.byteLength,
      });
    } catch (error) {
      throw databaseFailure(error, 'The track could not be saved.');
    }
    return json({ sha256, bytes: bytes.byteLength });
  }

  let asset: { path: string; sha256: string; bytes: number; title: string | null; artist: string | null };
  try {
    asset = await serviceRpc(env, 'participant_campaign_asset', {
      p_user: user.id,
      p_participation: request.participationId,
    });
  } catch (error) {
    throw databaseFailure(error, 'The track isn\'t available.');
  }
  const url = await signedUrl(env, CAMPAIGN_AUDIO_BUCKET, asset.path, 600);
  return json({ url, sha256: asset.sha256, bytes: asset.bytes, title: asset.title, artist: asset.artist, expires_in: 600 });
});
