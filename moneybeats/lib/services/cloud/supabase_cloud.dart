// The cloud interfaces implemented with the Supabase Flutter SDK.
//
// Row Level Security on the server decides what each call can reach; the
// app never holds a privileged key. Privileged work (device registration,
// listening uploads, export, account deletion) goes through Edge Functions
// that verify the signed-in user themselves.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show ClientException;
import 'package:moneybeats/core/config/cloud_config.dart';
import 'package:moneybeats/models/commercial.dart';
import 'package:moneybeats/services/cloud/cloud_backend.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/sync/sync_journal.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Turns any SDK error into a [CloudFailure] people can understand.
CloudFailure toCloudFailure(Object error) {
  if (error is CloudFailure) return error;
  if (error is AuthRetryableFetchException ||
      error is ClientException ||
      error is TimeoutException) {
    return const CloudFailure(CloudFailureCode.offline);
  }
  if (error is AuthWeakPasswordException) {
    return const CloudFailure(CloudFailureCode.weakPassword);
  }
  if (error is AuthSessionMissingException) {
    return const CloudFailure(CloudFailureCode.sessionExpired);
  }
  if (error is AuthException) {
    switch (error.code) {
      case 'invalid_credentials':
        return const CloudFailure(CloudFailureCode.invalidCredentials);
      case 'email_not_confirmed':
        return const CloudFailure(CloudFailureCode.emailNotConfirmed);
      case 'user_already_exists':
      case 'email_exists':
        return const CloudFailure(CloudFailureCode.emailTaken);
      case 'weak_password':
        return const CloudFailure(CloudFailureCode.weakPassword);
      case 'over_request_rate_limit':
      case 'over_email_send_rate_limit':
        return const CloudFailure(CloudFailureCode.rateLimited);
      case 'session_not_found':
      case 'refresh_token_not_found':
      case 'refresh_token_already_used':
      case 'bad_jwt':
        return const CloudFailure(CloudFailureCode.sessionExpired);
      case 'reauthentication_needed':
        return const CloudFailure(CloudFailureCode.reauthenticationRequired);
      case 'same_password':
        return const CloudFailure(
          CloudFailureCode.invalidInput,
          'Your new password needs to be different from the current one.',
        );
      case 'validation_failed':
      case 'email_address_invalid':
        return const CloudFailure(
          CloudFailureCode.invalidInput,
          'Please check the email address.',
        );
    }
    final status = int.tryParse(error.statusCode ?? '') ?? 0;
    if (status == 429) return const CloudFailure(CloudFailureCode.rateLimited);
    if (status >= 500) {
      return const CloudFailure(CloudFailureCode.serverUnavailable);
    }
    return const CloudFailure(CloudFailureCode.unknown);
  }
  if (error is PostgrestException) {
    switch (error.code) {
      case '23505':
        return const CloudFailure(CloudFailureCode.usernameTaken);
      case '23514':
        return const CloudFailure(
          CloudFailureCode.invalidInput,
          'Usernames use 3 to 24 lowercase letters, numbers or underscores, '
          'and display names up to 50 characters.',
        );
      case '42501':
      case 'PGRST301':
      case 'PGRST303':
        return const CloudFailure(CloudFailureCode.sessionExpired);
    }
    return const CloudFailure(CloudFailureCode.serverUnavailable);
  }
  if (error is StorageException) {
    final status = int.tryParse(error.statusCode ?? '') ?? 0;
    if (status == 413 || status == 400) {
      return const CloudFailure(
        CloudFailureCode.invalidInput,
        'Please choose a PNG, JPEG or WebP picture under 2 MB.',
      );
    }
    return const CloudFailure(CloudFailureCode.serverUnavailable);
  }
  if (error is FunctionException) {
    final details = error.details;
    final code = details is Map && details['error'] is Map
        ? (details['error'] as Map)['code'] as String?
        : null;
    final message = details is Map && details['error'] is Map
        ? (details['error'] as Map)['message'] as String?
        : null;
    switch (code) {
      case 'not_authenticated':
        return const CloudFailure(CloudFailureCode.sessionExpired);
      case 'reauthentication_required':
        return const CloudFailure(CloudFailureCode.reauthenticationRequired);
      case 'device_revoked':
        return const CloudFailure(CloudFailureCode.deviceRevoked);
      case 'device_limit':
        return const CloudFailure(CloudFailureCode.deviceLimit);
      case 'sync_disabled':
        return const CloudFailure(CloudFailureCode.syncDisabled);
      case 'rate_limited':
        return const CloudFailure(CloudFailureCode.rateLimited);
      case 'device_not_found':
        return const CloudFailure(CloudFailureCode.notFound);
      case 'invalid_request':
      case 'invalid_json':
      case 'payload_too_large':
        return CloudFailure(CloudFailureCode.invalidInput, message);
    }
    if (error.status == 401) {
      return const CloudFailure(CloudFailureCode.sessionExpired);
    }
    if (error.status == 429) {
      return const CloudFailure(CloudFailureCode.rateLimited);
    }
    return const CloudFailure(CloudFailureCode.serverUnavailable);
  }
  return const CloudFailure(CloudFailureCode.unknown);
}

Future<T> _guard<T>(Future<T> Function() body) async {
  try {
    return await body().timeout(const Duration(seconds: 30));
  } catch (e) {
    throw toCloudFailure(e);
  }
}

CloudUser _user(User u) => CloudUser(
  id: u.id,
  email: u.email ?? '',
  emailConfirmed: u.emailConfirmedAt != null,
  createdAt: DateTime.tryParse(u.createdAt),
);

/// Builds the whole backend on one Supabase client.
CloudBackend supabaseCloudBackend(SupabaseClient client, CloudConfig config) {
  return CloudBackend(
    auth: SupabaseAuthRepository(client, config),
    profiles: SupabaseProfileRepository(client),
    devices: SupabaseDeviceRepository(client),
    listening: SupabaseListeningRepository(client),
    presets: SupabaseRecordRepository(client, SyncRecordType.audioPreset),
    playlists: SupabaseRecordRepository(client, SyncRecordType.playlist),
    account: SupabaseAccountRepository(client),
    commercial: SupabaseCommercialRepository(client),
  );
}

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client, this._config);

  final SupabaseClient _client;
  final CloudConfig _config;

  GoTrueClient get _auth => _client.auth;

  /// Where email links bring people back to.
  String get _redirect {
    if (_config.authRedirectUrl.isNotEmpty) return _config.authRedirectUrl;
    if (kIsWeb) {
      final page = Uri.base;
      return page
          .replace(query: '', fragment: '')
          .toString()
          .replaceAll(RegExp(r'[?#]+$'), '');
    }
    return CloudConfig.appCallback;
  }

  @override
  CloudUser? get currentUser {
    final u = _auth.currentUser;
    return u == null ? null : _user(u);
  }

  @override
  Stream<AuthEvent> get events => _auth.onAuthStateChange.map((state) {
    final user = state.session?.user;
    final kind = switch (state.event) {
      AuthChangeEvent.signedIn ||
      AuthChangeEvent.initialSession ||
      AuthChangeEvent.mfaChallengeVerified =>
        user == null ? AuthEventKind.signedOut : AuthEventKind.signedIn,
      AuthChangeEvent.passwordRecovery => AuthEventKind.passwordRecovery,
      AuthChangeEvent.tokenRefreshed => AuthEventKind.tokenRefreshed,
      AuthChangeEvent.userUpdated => AuthEventKind.userUpdated,
      AuthChangeEvent.signedOut ||
      // ignore: deprecated_member_use
      AuthChangeEvent.userDeleted => AuthEventKind.signedOut,
    };
    return AuthEvent(kind, user == null ? null : _user(user));
  });

  @override
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String username,
    required String displayName,
  }) => _guard(() async {
    final res = await _auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: _redirect,
      // Only suggestions for the new profile; the server validates them.
      data: {'username': username, 'display_name': displayName},
    );
    // With email confirmation on, an existing address returns a user with
    // no identities rather than an error (so addresses can't be probed).
    return res.session != null
        ? SignUpOutcome.signedIn
        : SignUpOutcome.confirmationSent;
  });

  @override
  Future<CloudUser> signIn({required String email, required String password}) =>
      _guard(() async {
        final res = await _auth.signInWithPassword(
          email: email.trim(),
          password: password,
        );
        final user = res.user;
        if (user == null) throw const CloudFailure(CloudFailureCode.unknown);
        return _user(user);
      });

  @override
  Future<void> resendConfirmation(String email) => _guard(
    () => _auth.resend(
      type: OtpType.signup,
      email: email.trim(),
      emailRedirectTo: _redirect,
    ),
  );

  @override
  Future<void> sendPasswordReset(String email) => _guard(
    () => _auth.resetPasswordForEmail(email.trim(), redirectTo: _redirect),
  );

  @override
  Future<void> updatePassword(String newPassword) =>
      _guard(() => _auth.updateUser(UserAttributes(password: newPassword)));

  @override
  Future<void> updateEmail(String newEmail) => _guard(
    () => _auth.updateUser(
      UserAttributes(email: newEmail.trim()),
      emailRedirectTo: _redirect,
    ),
  );

  @override
  Future<void> reauthenticate(String password) => _guard(() async {
    final email = _auth.currentUser?.email;
    if (email == null) {
      throw const CloudFailure(CloudFailureCode.sessionExpired);
    }
    await _auth.signInWithPassword(email: email, password: password);
  });

  @override
  Future<void> refreshSession() => _guard(() => _auth.refreshSession());

  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (_) {
      // Offline: the local session is cleared anyway; the server one expires.
    }
  }
}

class SupabaseProfileRepository implements RemoteProfileRepository {
  SupabaseProfileRepository(this._client);

  final SupabaseClient _client;

  String get _uid {
    final id = _client.auth.currentUser?.id;
    if (id == null) throw const CloudFailure(CloudFailureCode.sessionExpired);
    return id;
  }

  @override
  Future<CloudProfile> fetchProfile() => _guard(() async {
    final row = await _client.from('profiles').select().eq('id', _uid).single();
    return CloudProfile.fromJson(row);
  });

  @override
  Future<CloudProfile> updateProfile({String? displayName, String? username}) =>
      _guard(() async {
        final changes = <String, dynamic>{
          if (displayName != null) 'display_name': displayName.trim(),
          if (username != null) 'username': username.trim().toLowerCase(),
        };
        if (changes.isEmpty) return fetchProfile();
        final row = await _client
            .from('profiles')
            .update(changes)
            .eq('id', _uid)
            .select()
            .single();
        return CloudProfile.fromJson(row);
      });

  @override
  Future<CloudProfile> uploadAvatar(Uint8List bytes, String extension) =>
      _guard(() async {
        final ext = extension.toLowerCase().replaceAll('.', '');
        final type = switch (ext) {
          'png' => 'image/png',
          'jpg' || 'jpeg' => 'image/jpeg',
          'webp' => 'image/webp',
          _ => throw const CloudFailure(
            CloudFailureCode.invalidInput,
            'Please choose a PNG, JPEG or WebP picture.',
          ),
        };
        if (bytes.lengthInBytes > 2 * 1024 * 1024) {
          throw const CloudFailure(
            CloudFailureCode.invalidInput,
            'Please choose a picture under 2 MB.',
          );
        }
        final uid = _uid;
        final previous = (await fetchProfile()).avatarPath;
        final path =
            '$uid/avatar-${DateTime.now().millisecondsSinceEpoch}.$ext';
        await _client.storage
            .from('avatars')
            .uploadBinary(
              path,
              bytes,
              fileOptions: FileOptions(contentType: type, upsert: false),
            );
        final row = await _client
            .from('profiles')
            .update({'avatar_path': path})
            .eq('id', uid)
            .select()
            .single();
        if (previous != null) {
          try {
            await _client.storage.from('avatars').remove([previous]);
          } catch (_) {
            // An old picture left behind is removed with the account.
          }
        }
        return CloudProfile.fromJson(row);
      });

  @override
  Future<CloudProfile> removeAvatar() => _guard(() async {
    final uid = _uid;
    final previous = (await fetchProfile()).avatarPath;
    final row = await _client
        .from('profiles')
        .update({'avatar_path': null})
        .eq('id', uid)
        .select()
        .single();
    if (previous != null) {
      await _client.storage.from('avatars').remove([previous]);
    }
    return CloudProfile.fromJson(row);
  });

  @override
  Future<String?> avatarUrl(String path) =>
      _guard(() => _client.storage.from('avatars').createSignedUrl(path, 3600));

  @override
  Future<CloudPreferences> fetchPreferences() => _guard(() async {
    final row = await _client
        .from('user_preferences')
        .select()
        .eq('user_id', _uid)
        .single();
    return CloudPreferences.fromJson(row);
  });

  @override
  Future<CloudPreferences> updatePreferences(
    CloudPreferences basedOn, {
    bool? cloudSyncEnabled,
    bool? listeningHistoryEnabled,
  }) => _guard(() async {
    final rows = await _client
        .from('user_preferences')
        .update({
          'cloud_sync_enabled': ?cloudSyncEnabled,
          'listening_history_enabled': ?listeningHistoryEnabled,
        })
        .eq('user_id', _uid)
        .eq('version', basedOn.version)
        .select();
    if (rows.isEmpty) throw const CloudFailure(CloudFailureCode.conflict);
    return CloudPreferences.fromJson(rows.first);
  });
}

class SupabaseDeviceRepository implements RemoteDeviceRepository {
  SupabaseDeviceRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<void> register(DeviceIdentity device) => _guard(
    () => _client.functions.invoke(
      'register-device',
      body: {
        'device_id': device.deviceId,
        'device_name': device.deviceName,
        'platform': device.platform,
      },
    ),
  );

  @override
  Future<void> revoke(String deviceId) => _guard(
    () => _client.functions.invoke(
      'revoke-device',
      body: {'device_id': deviceId},
    ),
  );

  @override
  Future<List<CloudDevice>> list() => _guard(() async {
    final rows = await _client
        .from('registered_devices')
        .select(
          'device_id,device_name,platform,first_seen_at,last_seen_at,revoked_at',
        )
        .order('last_seen_at', ascending: false);
    return rows.map(CloudDevice.fromJson).toList();
  });
}

class SupabaseListeningRepository implements RemoteListeningRepository {
  SupabaseListeningRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<ListeningAck>> submit(
    String deviceId,
    List<ListeningUpload> sessions,
  ) => _guard(() async {
    final res = await _client.functions.invoke(
      'sync-listening',
      body: {
        'device_id': deviceId,
        'sessions': [for (final s in sessions) s.toJson()],
      },
    );
    final data = res.data;
    final results = data is Map ? data['results'] : null;
    if (results is! List) {
      throw const CloudFailure(CloudFailureCode.serverUnavailable);
    }
    return results
        .whereType<Map>()
        .map((m) => ListeningAck.fromJson(m.cast<String, dynamic>()))
        .toList();
  });

  @override
  Future<int> clearHistory() => _guard(() async {
    final res = await _client.rpc('delete_cloud_listening_history');
    return res is Map ? (res['removed'] as num?)?.toInt() ?? 0 : 0;
  });
}

class SupabaseRecordRepository implements RemoteRecordRepository {
  SupabaseRecordRepository(this._client, this.type);

  final SupabaseClient _client;

  @override
  final SyncRecordType type;

  String get _table => type == SyncRecordType.audioPreset
      ? 'synced_audio_presets'
      : 'synced_playlists';
  String get _idColumn =>
      type == SyncRecordType.audioPreset ? 'preset_id' : 'playlist_id';
  String get _nameColumn =>
      type == SyncRecordType.audioPreset ? 'preset_name' : 'playlist_name';
  String get _dataColumn => type == SyncRecordType.audioPreset
      ? 'preset_parameters'
      : 'playlist_metadata';

  @override
  Future<SaveResult> save(
    String id,
    String name,
    Map<String, dynamic> data,
    int baseVersion,
  ) => _guard(() async {
    final res = await _client.rpc(
      'sync_save_record',
      params: {
        'p_record_type': type.code,
        'p_record_id': id,
        'p_name': name,
        'p_data': data,
        'p_base_version': baseVersion,
      },
    );
    final map = (res as Map).cast<String, dynamic>();
    final status = switch (map['status']) {
      'saved' => SaveStatus.saved,
      'deleted' => SaveStatus.deleted,
      _ => SaveStatus.conflict,
    };
    return SaveResult(status, (map['version'] as num?)?.toInt());
  });

  @override
  Future<String> delete(String id, {int? baseVersion}) => _guard(() async {
    final res = await _client.rpc(
      'sync_delete_record',
      params: {
        'p_record_type': type.code,
        'p_record_id': id,
        'p_base_version': baseVersion,
      },
    );
    return ((res as Map)['status'] as String?) ?? 'missing';
  });

  @override
  Future<RemoteRecord?> fetch(String id) => _guard(() async {
    final row = await _client
        .from(_table)
        .select()
        .eq(_idColumn, id)
        .maybeSingle();
    return row == null ? null : _record(row);
  });

  RemoteRecord _record(Map<String, dynamic> r) => RemoteRecord(
    id: r[_idColumn] as String,
    name: r[_nameColumn] as String,
    data: (r[_dataColumn] as Map).cast<String, dynamic>(),
    version: (r['version'] as num).toInt(),
    updatedAt: DateTime.parse(r['updated_at'] as String),
  );

  @override
  Future<RemoteChanges> changesSince(DateTime? since) => _guard(() async {
    var query = _client.from(_table).select();
    var tombstones = _client
        .from('sync_tombstones')
        .select()
        .eq('record_type', type.code);
    if (since != null) {
      final iso = since.toUtc().toIso8601String();
      query = query.gt('updated_at', iso);
      tombstones = tombstones.gt('deleted_at', iso);
    }
    final rows = await query.order('updated_at').limit(1000);
    final dead = await tombstones.order('deleted_at').limit(1000);
    return RemoteChanges(
      records: [for (final r in rows) _record(r)],
      deletions: [
        for (final d in dead)
          RemoteDeletion(
            id: d['record_id'] as String,
            deletedAt: DateTime.parse(d['deleted_at'] as String),
            version: (d['version'] as num).toInt(),
          ),
      ],
    );
  });
}

class SupabaseAccountRepository implements RemoteAccountRepository {
  SupabaseAccountRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<Map<String, dynamic>> exportData() => _guard(() async {
    final res = await _client.functions.invoke('export-data', body: const {});
    final data = res.data;
    if (data is! Map) {
      throw const CloudFailure(CloudFailureCode.serverUnavailable);
    }
    return data.cast<String, dynamic>();
  });

  @override
  Future<void> deleteAccount() => _guard(
    () => _client.functions.invoke(
      'delete-account',
      body: const {'confirm': 'delete my account'},
    ),
  );

  @override
  Future<Set<String>> activeConsents() => _guard(() async {
    final rows = await _client
        .from('user_consents')
        .select('consent_type')
        .isFilter('revoked_at', null);
    return {for (final r in rows) r['consent_type'] as String};
  });

  @override
  Future<void> grantConsent(String type, String policyVersion) => _guard(
    () => _client.from('user_consents').insert({
      'consent_type': type,
      'policy_version': policyVersion,
    }),
  );

  @override
  Future<void> revokeConsent(String type) => _guard(
    () => _client
        .from('user_consents')
        .update({'revoked_at': DateTime.now().toUtc().toIso8601String()})
        .eq('consent_type', type)
        .isFilter('revoked_at', null),
  );
}

/// Phase 5 campaigns: database functions for reading and joining (the
/// database checks eligibility and reserves funded places atomically), Edge
/// Functions for submissions and campaign audio.
class SupabaseCommercialRepository implements RemoteCommercialRepository {
  SupabaseCommercialRepository(this._client);

  final SupabaseClient _client;

  /// Maps the database's short error codes to friendly failures.
  Future<T> _campaign<T>(Future<T> Function() body) async {
    try {
      return await body().timeout(const Duration(seconds: 30));
    } on PostgrestException catch (e) {
      if (e.code == 'P0001') {
        throw CampaignFailure.fromCode(e.message, e.details?.toString());
      }
      throw toCloudFailure(e);
    } on FunctionException catch (e) {
      final details = e.details;
      final code = details is Map && details['error'] is Map
          ? (details['error'] as Map)['code'] as String?
          : null;
      if (code != null &&
          const {
            'feedback_missing',
            'device_not_registered',
            'device_revoked',
            'invalid_state',
            'not_found',
            'reservation_expired',
            'rate_limited',
          }.contains(code)) {
        throw CampaignFailure.fromCode(code);
      }
      // Other request problems come with the server's own friendly message.
      final message = details is Map && details['error'] is Map
          ? (details['error'] as Map)['message'] as String?
          : null;
      if (code != null &&
          message != null &&
          e.status >= 400 &&
          e.status < 500 &&
          e.status != 401 &&
          e.status != 429) {
        throw CampaignFailure(code, message);
      }
      throw toCloudFailure(e);
    } catch (e) {
      if (e is CampaignFailure) rethrow;
      throw toCloudFailure(e);
    }
  }

  @override
  Future<List<CampaignOffer>> availableCampaigns() => _campaign(() async {
    final rows = await _client.rpc('available_campaigns');
    return [
      for (final r in (rows as List? ?? const []))
        if (r is Map) CampaignOffer.fromJson(r.cast<String, dynamic>()),
    ];
  });

  @override
  Future<CampaignParticipation> join(
    CampaignOffer offer, {
    required String countryCode,
    required bool ageConfirmed,
  }) => _campaign(() async {
    final row = await _client.rpc(
      'join_campaign',
      params: {
        'p_campaign': offer.id,
        'p_consent_hash': offer.consentHash,
        'p_age_confirmed': ageConfirmed,
        'p_country': countryCode,
      },
    );
    final map = (row as Map).cast<String, dynamic>();
    return CampaignParticipation.fromJson({
      ...map,
      'campaign_name': offer.name,
      'sponsor_name': offer.sponsorName,
      'campaign_type': offer.type.code,
      'joined_at': map['created_at'],
    });
  });

  @override
  Future<void> withdraw(String participationId) => _campaign(
    () => _client.rpc(
      'withdraw_participation',
      params: {'p_participation': participationId},
    ),
  );

  @override
  Future<List<CampaignParticipation>> myParticipations() => _campaign(() async {
    final rows = await _client.rpc('my_participations');
    return [
      for (final r in (rows as List? ?? const []))
        if (r is Map) CampaignParticipation.fromJson(r.cast<String, dynamic>()),
    ];
  });

  @override
  Future<SubmissionOutcome> submit({
    required String participationId,
    String? deviceId,
    ListeningUpload? session,
    Map<String, Object?> feedback = const {},
  }) => _campaign(() async {
    final res = await _client.functions.invoke(
      'campaign-submit',
      body: {
        'participation_id': participationId,
        'device_id': ?deviceId,
        if (session != null) 'session': session.toJson(),
        'feedback': feedback,
      },
    );
    return SubmissionOutcome.fromJson(
      (res.data as Map).cast<String, dynamic>(),
    );
  });

  @override
  Future<({Uri url, String sha256, String? title, String? artist})>
  campaignTrack(String participationId) => _campaign(() async {
    final res = await _client.functions.invoke(
      'campaign-asset',
      body: {'action': 'download_url', 'participation_id': participationId},
    );
    final data = (res.data as Map).cast<String, dynamic>();
    return (
      url: Uri.parse(data['url'] as String),
      sha256: data['sha256'] as String,
      title: data['title'] as String?,
      artist: data['artist'] as String?,
    );
  });
}
