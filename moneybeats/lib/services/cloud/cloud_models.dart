// Shapes shared by the cloud layer: accounts, profiles, devices, sync
// payloads and the errors people can see.

import 'package:flutter/foundation.dart';

/// Everything that can go wrong talking to the cloud, in words people can
/// act on.
enum CloudFailureCode {
  notConfigured(
    "Accounts aren't set up in this version of MoneyBeats yet. Your music "
    'works as usual.',
  ),
  offline(
    "You're offline. Your music still plays; we'll sync when you're back.",
  ),
  invalidCredentials("That email and password don't match. Please try again."),
  emailNotConfirmed(
    'Please confirm your email first. We sent you a link when you signed up.',
  ),
  emailTaken('An account with that email already exists. Try signing in.'),
  weakPassword(
    'Please choose a stronger password: at least 8 characters with letters '
    'and numbers.',
  ),
  invalidInput('Some details need another look.'),
  usernameTaken('That username is taken. Try another one.'),
  rateLimited("You're doing that a lot. Please wait a little and try again."),
  sessionExpired('Your session has ended. Please sign in again.'),
  reauthenticationRequired('Please confirm your password to continue.'),
  deviceRevoked(
    'This device was removed from your account. Sign in again to reconnect '
    'it.',
  ),
  deviceLimit(
    'You have 20 devices connected. Remove one in Connected devices to add '
    'this one.',
  ),
  syncDisabled('Cloud sync is switched off for this account.'),
  conflict('This was changed on another device. We kept the newest version.'),
  notFound("We couldn't find that."),
  serverUnavailable(
    "MoneyBeats' cloud is unavailable right now. Your music still plays; "
    'please try again soon.',
  ),
  unknown('Something went wrong. Please try again.');

  const CloudFailureCode(this.message);

  /// A friendly default message.
  final String message;

  /// Problems worth retrying automatically.
  bool get isTransient =>
      this == offline || this == serverUnavailable || this == rateLimited;
}

class CloudFailure implements Exception {
  const CloudFailure(this.code, [this.detail]);

  final CloudFailureCode code;

  /// A more specific message (shown instead of the default when present).
  final String? detail;

  String get message => detail ?? code.message;

  @override
  String toString() => 'CloudFailure(${code.name}${detail == null ? '' : ': $detail'})';
}

@immutable
class CloudUser {
  const CloudUser({
    required this.id,
    required this.email,
    this.emailConfirmed = false,
    this.createdAt,
  });

  final String id;
  final String email;
  final bool emailConfirmed;
  final DateTime? createdAt;
}

/// What sign-up returned: either signed in straight away, or waiting for
/// the email link.
enum SignUpOutcome { signedIn, confirmationSent }

@immutable
class CloudProfile {
  const CloudProfile({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarPath,
    this.preferredCurrency = 'USD',
    this.preferredLanguage = 'en',
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String username;
  final String displayName;
  final String? avatarPath;
  final String preferredCurrency;
  final String preferredLanguage;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory CloudProfile.fromJson(Map<String, dynamic> j) => CloudProfile(
    id: j['id'] as String,
    username: j['username'] as String,
    displayName: j['display_name'] as String,
    avatarPath: j['avatar_path'] as String?,
    preferredCurrency: (j['preferred_currency'] as String?) ?? 'USD',
    preferredLanguage: (j['preferred_language'] as String?) ?? 'en',
    createdAt: DateTime.tryParse('${j['created_at']}'),
    updatedAt: DateTime.tryParse('${j['updated_at']}'),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'display_name': displayName,
    'avatar_path': avatarPath,
    'preferred_currency': preferredCurrency,
    'preferred_language': preferredLanguage,
    'created_at': createdAt?.toIso8601String(),
    'updated_at': updatedAt?.toIso8601String(),
  };

  CloudProfile copyWith({
    String? username,
    String? displayName,
    String? avatarPath,
    bool clearAvatar = false,
  }) => CloudProfile(
    id: id,
    username: username ?? this.username,
    displayName: displayName ?? this.displayName,
    avatarPath: clearAvatar ? null : (avatarPath ?? this.avatarPath),
    preferredCurrency: preferredCurrency,
    preferredLanguage: preferredLanguage,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

/// The account's cloud preferences (versioned on the server).
@immutable
class CloudPreferences {
  const CloudPreferences({
    this.cloudSyncEnabled = true,
    this.listeningHistoryEnabled = true,
    this.version = 1,
  });

  final bool cloudSyncEnabled;
  final bool listeningHistoryEnabled;
  final int version;

  factory CloudPreferences.fromJson(Map<String, dynamic> j) => CloudPreferences(
    cloudSyncEnabled: j['cloud_sync_enabled'] as bool? ?? true,
    listeningHistoryEnabled: j['listening_history_enabled'] as bool? ?? true,
    version: (j['version'] as num?)?.toInt() ?? 1,
  );
}

/// An app install connected to the account.
@immutable
class CloudDevice {
  const CloudDevice({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.firstSeenAt,
    required this.lastSeenAt,
    this.revokedAt,
  });

  final String deviceId;
  final String deviceName;
  final String platform;
  final DateTime firstSeenAt;
  final DateTime lastSeenAt;
  final DateTime? revokedAt;

  bool get isRevoked => revokedAt != null;

  factory CloudDevice.fromJson(Map<String, dynamic> j) => CloudDevice(
    deviceId: j['device_id'] as String,
    deviceName: j['device_name'] as String,
    platform: j['platform'] as String,
    firstSeenAt: DateTime.parse(j['first_seen_at'] as String),
    lastSeenAt: DateTime.parse(j['last_seen_at'] as String),
    revokedAt: j['revoked_at'] == null
        ? null
        : DateTime.parse(j['revoked_at'] as String),
  );
}

/// This install, as the cloud sees it. The id is random and made once; it
/// isn't derived from any hardware identifier.
@immutable
class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
  });

  final String deviceId;
  final String deviceName;
  final String platform;
}

/// One finished listening session as uploaded (summaries only, never every
/// position update, never a file name or path).
@immutable
class ListeningUpload {
  const ListeningUpload({
    required this.localSessionId,
    required this.startedAt,
    required this.endedAt,
    required this.elapsedMs,
    required this.mediaDurationMs,
    required this.uniqueContentMs,
    required this.completionPercentage,
    required this.status,
    required this.origin,
    required this.policyVersion,
    this.trackFingerprint,
    this.reachedEnd = false,
    this.speedMin,
    this.speedMax,
    this.clientFlags = const [],
  });

  final String localSessionId;
  final String? trackFingerprint;
  final DateTime startedAt;
  final DateTime endedAt;
  final int elapsedMs;
  final int mediaDurationMs;
  final int uniqueContentMs;
  final double completionPercentage;
  final String status;
  final bool reachedEnd;
  final double? speedMin;
  final double? speedMax;
  final List<String> clientFlags;

  /// 'signed_in' or 'guest_linked'.
  final String origin;
  final int policyVersion;

  Map<String, dynamic> toJson() => {
    'local_session_id': localSessionId,
    if (trackFingerprint != null) 'track_fingerprint': trackFingerprint,
    'started_at': startedAt.toUtc().toIso8601String(),
    'ended_at': endedAt.toUtc().toIso8601String(),
    'elapsed_playback_ms': elapsedMs,
    'media_duration_ms': mediaDurationMs,
    'unique_content_played_ms': uniqueContentMs,
    'completion_percentage': (completionPercentage * 100).round() / 100,
    'session_status': status,
    'reached_end': reachedEnd,
    'speed_min': speedMin,
    'speed_max': speedMax,
    'client_flags': clientFlags,
    'origin': origin,
    'policy_version': policyVersion,
  };
}

/// The server's answer for one uploaded session.
@immutable
class ListeningAck {
  const ListeningAck({
    required this.localSessionId,
    required this.result,
    this.submissionId,
    this.assessmentStatus,
  });

  final String localSessionId;

  /// 'stored', 'duplicate' or 'cleared'.
  final String result;
  final String? submissionId;

  /// 'accepted', 'flagged' or 'rejected' (the server's view, not a reward).
  final String? assessmentStatus;

  factory ListeningAck.fromJson(Map<String, dynamic> j) => ListeningAck(
    localSessionId: j['local_session_id'] as String,
    result: j['result'] as String,
    submissionId: j['submission_id'] as String?,
    assessmentStatus: j['assessment_status'] as String?,
  );
}

/// A synced preset or playlist as the cloud holds it.
@immutable
class RemoteRecord {
  const RemoteRecord({
    required this.id,
    required this.name,
    required this.data,
    required this.version,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final Map<String, dynamic> data;
  final int version;
  final DateTime updatedAt;
}

/// A record deleted in the cloud.
@immutable
class RemoteDeletion {
  const RemoteDeletion({
    required this.id,
    required this.deletedAt,
    required this.version,
  });

  final String id;
  final DateTime deletedAt;
  final int version;
}

/// Everything that changed in the cloud for one record type.
@immutable
class RemoteChanges {
  const RemoteChanges({
    this.records = const [],
    this.deletions = const [],
  });

  final List<RemoteRecord> records;
  final List<RemoteDeletion> deletions;

  /// The newest server time seen (the next "since").
  DateTime? get cursor {
    DateTime? latest;
    for (final t in [
      ...records.map((r) => r.updatedAt),
      ...deletions.map((d) => d.deletedAt),
    ]) {
      if (latest == null || t.isAfter(latest)) latest = t;
    }
    return latest;
  }
}

enum SaveStatus { saved, conflict, deleted }

@immutable
class SaveResult {
  const SaveResult(this.status, [this.version]);

  final SaveStatus status;
  final int? version;
}

/// Optional consents (the research one is the only optional one today).
abstract final class ConsentType {
  static const research = 'research_participation';
}
