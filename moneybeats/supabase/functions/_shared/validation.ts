// Request validation for the Edge Functions. Each validator rebuilds a clean
// object from the fields it knows, so nothing unexpected reaches the
// database. Ranges match the database's own check constraints.

import { HttpError } from './http.ts';

export interface Issue {
  path: string;
  message: string;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const LOCAL_ID = /^[A-Za-z0-9_.:-]{1,80}$/;
const FINGERPRINT = /^[a-f0-9]{64}$/;
const FLAG = /^[a-z_]{1,40}$/;
// Control characters are refused in names on purpose.
// deno-lint-ignore no-control-regex
const CONTROL = /[\u0000-\u001f\u007f]/;
const MAX_MS = 86_400_000;

export const PLATFORMS = ['android', 'ios', 'windows', 'linux', 'macos', 'web'] as const;
export const SESSION_STATUSES = ['completed', 'skipped', 'finalized'] as const;
export const ORIGINS = ['signed_in', 'guest_linked'] as const;
export const MAX_BATCH = 50;

export class Checker {
  readonly issues: Issue[] = [];

  fail(path: string, message: string): undefined {
    this.issues.push({ path, message });
    return undefined;
  }

  object(value: unknown, path: string): Record<string, unknown> | undefined {
    if (typeof value !== 'object' || value === null || Array.isArray(value)) {
      return this.fail(path, 'must be an object');
    }
    return value as Record<string, unknown>;
  }

  uuid(value: unknown, path: string): string | undefined {
    return typeof value === 'string' && UUID.test(value)
      ? value.toLowerCase()
      : this.fail(path, 'must be a UUID');
  }

  pattern(value: unknown, path: string, re: RegExp, message: string): string | undefined {
    return typeof value === 'string' && re.test(value) ? value : this.fail(path, message);
  }

  text(value: unknown, path: string, max: number): string | undefined {
    if (typeof value !== 'string') return this.fail(path, 'must be text');
    const trimmed = value.trim();
    if (trimmed.length < 1 || trimmed.length > max) {
      return this.fail(path, `must be 1 to ${max} characters`);
    }
    if (CONTROL.test(trimmed)) return this.fail(path, 'contains invalid characters');
    return trimmed;
  }

  oneOf<T extends string>(value: unknown, path: string, allowed: readonly T[]): T | undefined {
    return typeof value === 'string' && (allowed as readonly string[]).includes(value)
      ? value as T
      : this.fail(path, `must be one of: ${allowed.join(', ')}`);
  }

  integer(value: unknown, path: string, min: number, max: number): number | undefined {
    return typeof value === 'number' && Number.isInteger(value) && value >= min && value <= max
      ? value
      : this.fail(path, `must be a whole number from ${min} to ${max}`);
  }

  number(value: unknown, path: string, min: number, max: number): number | undefined {
    return typeof value === 'number' && Number.isFinite(value) && value >= min && value <= max
      ? value
      : this.fail(path, `must be a number from ${min} to ${max}`);
  }

  timestamp(value: unknown, path: string): string | undefined {
    if (typeof value !== 'string' || value.length > 40) return this.fail(path, 'must be a timestamp');
    const time = Date.parse(value);
    if (Number.isNaN(time)) return this.fail(path, 'must be a timestamp');
    return new Date(time).toISOString();
  }

  finish(): void {
    if (this.issues.length > 0) {
      throw new HttpError(400, 'invalid_request', 'Some fields are invalid.', this.issues.slice(0, 20));
    }
  }
}

export interface ListeningSummary {
  local_session_id: string;
  track_fingerprint: string | null;
  started_at: string;
  ended_at: string;
  elapsed_playback_ms: number;
  media_duration_ms: number;
  unique_content_played_ms: number;
  completion_percentage: number;
  session_status: (typeof SESSION_STATUSES)[number];
  reached_end: boolean;
  speed_min: number | null;
  speed_max: number | null;
  client_flags: string[];
  origin: (typeof ORIGINS)[number];
  policy_version: number;
}

export interface ListeningBatch {
  deviceId: string;
  sessions: ListeningSummary[];
}

/** Reads one listening summary (shared by sync and campaign submissions). */
export function readSummary(c: Checker, raw: unknown, p: string): ListeningSummary | undefined {
  const s = c.object(raw, p);
  if (!s) return undefined;
  const id = c.pattern(s.local_session_id, `${p}.local_session_id`, LOCAL_ID, 'must be a session id');
  const fingerprint = s.track_fingerprint === undefined || s.track_fingerprint === null
    ? null
    : c.pattern(s.track_fingerprint, `${p}.track_fingerprint`, FINGERPRINT, 'must be a SHA-256 hex digest');
  let flags: string[] = [];
  if (s.client_flags !== undefined) {
    if (!Array.isArray(s.client_flags) || s.client_flags.length > 20) {
      c.fail(`${p}.client_flags`, 'must be a list of up to 20 codes');
    } else {
      flags = s.client_flags.filter((f): f is string => typeof f === 'string' && FLAG.test(f));
      if (flags.length !== s.client_flags.length) c.fail(`${p}.client_flags`, 'contains invalid codes');
    }
  }
  const summary = {
    local_session_id: id,
    track_fingerprint: fingerprint,
    started_at: c.timestamp(s.started_at, `${p}.started_at`),
    ended_at: c.timestamp(s.ended_at, `${p}.ended_at`),
    elapsed_playback_ms: c.integer(s.elapsed_playback_ms, `${p}.elapsed_playback_ms`, 0, MAX_MS),
    media_duration_ms: c.integer(s.media_duration_ms, `${p}.media_duration_ms`, 0, MAX_MS),
    unique_content_played_ms: c.integer(s.unique_content_played_ms, `${p}.unique_content_played_ms`, 0, MAX_MS),
    completion_percentage: c.number(s.completion_percentage, `${p}.completion_percentage`, 0, 100),
    session_status: c.oneOf(s.session_status, `${p}.session_status`, SESSION_STATUSES),
    reached_end: s.reached_end === undefined ? false : s.reached_end === true,
    speed_min: s.speed_min === undefined || s.speed_min === null
      ? null
      : c.number(s.speed_min, `${p}.speed_min`, 0.1, 10),
    speed_max: s.speed_max === undefined || s.speed_max === null
      ? null
      : c.number(s.speed_max, `${p}.speed_max`, 0.1, 10),
    client_flags: flags,
    origin: c.oneOf(s.origin, `${p}.origin`, ORIGINS),
    policy_version: c.integer(s.policy_version, `${p}.policy_version`, 0, 1000),
  };
  if (s.reached_end !== undefined && typeof s.reached_end !== 'boolean') {
    c.fail(`${p}.reached_end`, 'must be true or false');
  }
  if (summary.completion_percentage !== undefined) {
    summary.completion_percentage = Math.round(summary.completion_percentage * 100) / 100;
  }
  return summary as ListeningSummary;
}

/**
 * The upload shape. Structural problems are refused here; whether the
 * numbers make sense together is the server-side assessment's job.
 */
export function validateListeningBatch(body: unknown): ListeningBatch {
  const c = new Checker();
  const root = c.object(body, '$');
  if (!root) {
    c.finish();
    throw new Error('unreachable');
  }
  const deviceId = c.uuid(root.device_id, 'device_id');
  const list = root.sessions;
  const sessions: ListeningSummary[] = [];
  if (!Array.isArray(list) || list.length === 0 || list.length > MAX_BATCH) {
    c.fail('sessions', `must be a list of 1 to ${MAX_BATCH} sessions`);
  } else {
    const seen = new Set<string>();
    list.forEach((raw, i) => {
      const summary = readSummary(c, raw, `sessions[${i}]`);
      if (!summary) return;
      if (summary.local_session_id && seen.has(summary.local_session_id)) {
        c.fail(`sessions[${i}].local_session_id`, 'appears twice in this batch');
      }
      if (summary.local_session_id) seen.add(summary.local_session_id);
      sessions.push(summary);
    });
  }
  c.finish();
  return { deviceId: deviceId!, sessions };
}

export interface DeviceRegistration {
  deviceId: string;
  deviceName: string;
  platform: (typeof PLATFORMS)[number];
}

export function validateDeviceRegistration(body: unknown): DeviceRegistration {
  const c = new Checker();
  const root = c.object(body, '$') ?? {};
  const result = {
    deviceId: c.uuid(root.device_id, 'device_id'),
    deviceName: c.text(root.device_name, 'device_name', 60),
    platform: c.oneOf(root.platform, 'platform', PLATFORMS),
  };
  c.finish();
  return result as DeviceRegistration;
}

export function validateDeviceId(body: unknown): string {
  const c = new Checker();
  const root = c.object(body, '$') ?? {};
  const id = c.uuid(root.device_id, 'device_id');
  c.finish();
  return id!;
}

export const DELETE_CONFIRMATION = 'delete my account';

export function validateDeleteRequest(body: unknown): void {
  const c = new Checker();
  const root = c.object(body, '$') ?? {};
  if (root.confirm !== DELETE_CONFIRMATION) {
    c.fail('confirm', `must be "${DELETE_CONFIRMATION}"`);
  }
  c.finish();
}

export function validateReassessRequest(body: unknown): number {
  const c = new Checker();
  const root = c.object(body, '$') ?? {};
  const limit = root.limit === undefined ? 500 : c.integer(root.limit, 'limit', 1, 5000);
  c.finish();
  return limit!;
}
