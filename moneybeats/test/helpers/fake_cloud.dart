// An in-memory cloud that follows the real server's rules (versions,
// tombstones, idempotent uploads, revoked devices), for fast tests of the
// sync engine and account flows. The real server is tested separately
// (supabase/tests and test/cloud/supabase_backend_test.dart).

import 'dart:async';
import 'dart:typed_data';

import 'package:moneybeats/models/commercial.dart';
import 'package:moneybeats/services/cloud/cloud_backend.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/sync/sync_journal.dart';

class FakeCloudState {
  /// When true every call fails as if there were no network.
  bool offline = false;
  int calls = 0;
  DateTime now = DateTime.utc(2026, 11, 29, 12);

  /// While set, calls wait for it (like a slow network).
  Completer<void>? hold;

  void tick([Duration by = const Duration(seconds: 1)]) => now = now.add(by);

  Future<void> gate() async {
    calls++;
    final wait = hold;
    if (wait != null) await wait.future;
    if (offline) throw const CloudFailure(CloudFailureCode.offline);
  }
}

class _Account {
  _Account(this.id, this.email, this.password);
  final String id;
  String email;
  String password;
  bool confirmed = false;
}

class FakeAuth implements AuthRepository {
  FakeAuth(this.state);

  final FakeCloudState state;
  final _accounts = <String, _Account>{};
  final _events = StreamController<AuthEvent>.broadcast();
  CloudUser? _current;
  int _nextId = 1;
  final sentEmails = <String>[];
  DateTime? lastReauthenticatedAt;

  /// Makes a confirmed account directly (test set-up).
  String addAccount(String email, String password) {
    final id = 'user-${_nextId++}';
    _accounts[email] = _Account(id, email, password)..confirmed = true;
    return id;
  }

  /// Simulates opening the confirmation link.
  void confirm(String email) => _accounts[email]!.confirmed = true;

  /// Simulates opening a password-reset link.
  void openRecoveryLink(String email) {
    final a = _accounts[email]!;
    _current = CloudUser(id: a.id, email: a.email, emailConfirmed: true);
    _events.add(AuthEvent(AuthEventKind.passwordRecovery, _current));
  }

  /// Simulates the server ending the session.
  void expireSession() {
    _current = null;
    _events.add(const AuthEvent(AuthEventKind.signedOut, null));
  }

  String passwordOf(String email) => _accounts[email]!.password;

  @override
  CloudUser? get currentUser => _current;

  @override
  Stream<AuthEvent> get events => _events.stream;

  @override
  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String username,
    required String displayName,
  }) async {
    await state.gate();
    if (password.length < 8) {
      throw const CloudFailure(CloudFailureCode.weakPassword);
    }
    // Like the real server: an existing address looks the same as a new one.
    _accounts.putIfAbsent(
      email,
      () => _Account('user-${_nextId++}', email, password),
    );
    sentEmails.add('confirm:$email');
    return SignUpOutcome.confirmationSent;
  }

  @override
  Future<CloudUser> signIn({
    required String email,
    required String password,
  }) async {
    await state.gate();
    final a = _accounts[email];
    if (a == null || a.password != password) {
      throw const CloudFailure(CloudFailureCode.invalidCredentials);
    }
    if (!a.confirmed) {
      throw const CloudFailure(CloudFailureCode.emailNotConfirmed);
    }
    _current = CloudUser(id: a.id, email: a.email, emailConfirmed: true);
    _events.add(AuthEvent(AuthEventKind.signedIn, _current));
    return _current!;
  }

  @override
  Future<void> resendConfirmation(String email) async {
    await state.gate();
    sentEmails.add('confirm:$email');
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    await state.gate();
    if (_accounts.containsKey(email)) sentEmails.add('reset:$email');
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    await state.gate();
    final user = _current;
    if (user == null) throw const CloudFailure(CloudFailureCode.sessionExpired);
    if (newPassword.length < 8) {
      throw const CloudFailure(CloudFailureCode.weakPassword);
    }
    _accounts[user.email]!.password = newPassword;
  }

  @override
  Future<void> updateEmail(String newEmail) async {
    await state.gate();
    sentEmails.add('change:$newEmail');
  }

  @override
  Future<void> reauthenticate(String password) async {
    await state.gate();
    final user = _current;
    if (user == null) throw const CloudFailure(CloudFailureCode.sessionExpired);
    if (_accounts[user.email]!.password != password) {
      throw const CloudFailure(CloudFailureCode.invalidCredentials);
    }
    lastReauthenticatedAt = state.now;
  }

  @override
  Future<void> refreshSession() => state.gate();

  @override
  Future<void> signOut() async {
    _current = null;
    _events.add(const AuthEvent(AuthEventKind.signedOut, null));
  }

  void deleteCurrent() {
    final user = _current;
    if (user != null) _accounts.remove(user.email);
  }
}

class FakeProfiles implements RemoteProfileRepository {
  FakeProfiles(this.state, this.auth);

  final FakeCloudState state;
  final FakeAuth auth;
  final profiles = <String, CloudProfile>{};
  final prefs = <String, CloudPreferences>{};
  final takenUsernames = <String>{'taken_name'};

  String get _uid {
    final u = auth.currentUser;
    if (u == null) throw const CloudFailure(CloudFailureCode.sessionExpired);
    return u.id;
  }

  @override
  Future<CloudProfile> fetchProfile() async {
    await state.gate();
    final uid = _uid;
    return profiles.putIfAbsent(
      uid,
      () => CloudProfile(
        id: uid,
        username: 'listener_$uid',
        displayName: 'MoneyBeats Listener',
      ),
    );
  }

  @override
  Future<CloudProfile> updateProfile({
    String? displayName,
    String? username,
  }) async {
    final current = await fetchProfile();
    if (username != null) {
      if (!RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(username)) {
        throw const CloudFailure(CloudFailureCode.invalidInput);
      }
      if (takenUsernames.contains(username)) {
        throw const CloudFailure(CloudFailureCode.usernameTaken);
      }
    }
    return profiles[current.id] = current.copyWith(
      username: username,
      displayName: displayName,
    );
  }

  @override
  Future<CloudProfile> uploadAvatar(Uint8List bytes, String extension) async {
    final current = await fetchProfile();
    return profiles[current.id] = current.copyWith(
      avatarPath: '${current.id}/avatar.$extension',
    );
  }

  @override
  Future<CloudProfile> removeAvatar() async {
    final current = await fetchProfile();
    return profiles[current.id] = current.copyWith(clearAvatar: true);
  }

  @override
  Future<String?> avatarUrl(String path) async => 'https://example.test/$path';

  @override
  Future<CloudPreferences> fetchPreferences() async {
    await state.gate();
    return prefs.putIfAbsent(_uid, () => const CloudPreferences());
  }

  @override
  Future<CloudPreferences> updatePreferences(
    CloudPreferences basedOn, {
    bool? cloudSyncEnabled,
    bool? listeningHistoryEnabled,
  }) async {
    final current = await fetchPreferences();
    if (current.version != basedOn.version) {
      throw const CloudFailure(CloudFailureCode.conflict);
    }
    return prefs[_uid] = CloudPreferences(
      cloudSyncEnabled: cloudSyncEnabled ?? current.cloudSyncEnabled,
      listeningHistoryEnabled:
          listeningHistoryEnabled ?? current.listeningHistoryEnabled,
      version: current.version + 1,
    );
  }
}

class FakeDevices implements RemoteDeviceRepository {
  FakeDevices(this.state, this.auth);

  final FakeCloudState state;
  final FakeAuth auth;
  final registered = <String, CloudDevice>{};
  final revoked = <String>{};
  int registrations = 0;

  @override
  Future<void> register(DeviceIdentity device) async {
    await state.gate();
    if (revoked.contains(device.deviceId)) {
      throw const CloudFailure(CloudFailureCode.deviceRevoked);
    }
    registrations++;
    registered[device.deviceId] = CloudDevice(
      deviceId: device.deviceId,
      deviceName: device.deviceName,
      platform: device.platform,
      firstSeenAt: registered[device.deviceId]?.firstSeenAt ?? state.now,
      lastSeenAt: state.now,
    );
  }

  @override
  Future<void> revoke(String deviceId) async {
    await state.gate();
    final device = registered[deviceId];
    if (device == null) throw const CloudFailure(CloudFailureCode.notFound);
    revoked.add(deviceId);
    registered[deviceId] = CloudDevice(
      deviceId: device.deviceId,
      deviceName: device.deviceName,
      platform: device.platform,
      firstSeenAt: device.firstSeenAt,
      lastSeenAt: device.lastSeenAt,
      revokedAt: state.now,
    );
  }

  @override
  Future<List<CloudDevice>> list() async {
    await state.gate();
    return registered.values.toList();
  }
}

class FakeListening implements RemoteListeningRepository {
  FakeListening(this.state, this.devices);

  final FakeCloudState state;
  final FakeDevices devices;

  /// deviceId:localId -> ack
  final stored = <String, ListeningAck>{};
  final batches = <int>[];
  DateTime? clearedBefore;
  bool syncDisabled = false;

  @override
  Future<List<ListeningAck>> submit(
    String deviceId,
    List<ListeningUpload> sessions,
  ) async {
    await state.gate();
    if (devices.revoked.contains(deviceId)) {
      throw const CloudFailure(CloudFailureCode.deviceRevoked);
    }
    if (syncDisabled) throw const CloudFailure(CloudFailureCode.syncDisabled);
    if (sessions.length > 50) {
      throw const CloudFailure(CloudFailureCode.invalidInput);
    }
    batches.add(sessions.length);
    return [
      for (final s in sessions)
        if (clearedBefore != null && !s.startedAt.isAfter(clearedBefore!))
          ListeningAck(localSessionId: s.localSessionId, result: 'cleared')
        else if (stored.containsKey('$deviceId:${s.localSessionId}'))
          ListeningAck(
            localSessionId: s.localSessionId,
            result: 'duplicate',
            submissionId: stored['$deviceId:${s.localSessionId}']!.submissionId,
            assessmentStatus:
                stored['$deviceId:${s.localSessionId}']!.assessmentStatus,
          )
        else
          stored['$deviceId:${s.localSessionId}'] = ListeningAck(
            localSessionId: s.localSessionId,
            result: 'stored',
            submissionId: 'sub-${stored.length + 1}',
            assessmentStatus: s.origin == 'guest_linked'
                ? 'flagged'
                : 'accepted',
          ),
    ];
  }

  @override
  Future<int> clearHistory() async {
    await state.gate();
    final n = stored.length;
    stored.clear();
    clearedBefore = state.now;
    return n;
  }
}

class FakeRecords implements RemoteRecordRepository {
  FakeRecords(this.state, this.type);

  final FakeCloudState state;

  @override
  final SyncRecordType type;

  final records = <String, RemoteRecord>{};
  final tombstones = <String, RemoteDeletion>{};

  /// Simulates another device saving a record.
  void putFromElsewhere(String id, String name, Map<String, dynamic> data) {
    state.tick();
    final version = (records[id]?.version ?? 0) + 1;
    records[id] = RemoteRecord(
      id: id,
      name: name,
      data: data,
      version: version,
      updatedAt: state.now,
    );
  }

  /// Simulates another device deleting a record.
  void deleteFromElsewhere(String id) {
    state.tick();
    final old = records.remove(id);
    tombstones[id] = RemoteDeletion(
      id: id,
      deletedAt: state.now,
      version: (old?.version ?? 0) + 1,
    );
  }

  @override
  Future<SaveResult> save(
    String id,
    String name,
    Map<String, dynamic> data,
    int baseVersion,
  ) async {
    await state.gate();
    if (tombstones.containsKey(id)) return const SaveResult(SaveStatus.deleted);
    final current = records[id];
    if ((current?.version ?? 0) != baseVersion) {
      return SaveResult(SaveStatus.conflict, current?.version);
    }
    state.tick();
    final version = baseVersion + 1;
    records[id] = RemoteRecord(
      id: id,
      name: name,
      data: data,
      version: version,
      updatedAt: state.now,
    );
    return SaveResult(SaveStatus.saved, version);
  }

  @override
  Future<String> delete(String id, {int? baseVersion}) async {
    await state.gate();
    final current = records[id];
    if (current == null) {
      return tombstones.containsKey(id) ? 'deleted' : 'missing';
    }
    if (baseVersion != null && current.version != baseVersion) {
      return 'conflict';
    }
    records.remove(id);
    state.tick();
    tombstones[id] = RemoteDeletion(
      id: id,
      deletedAt: state.now,
      version: current.version + 1,
    );
    return 'deleted';
  }

  @override
  Future<RemoteRecord?> fetch(String id) async {
    await state.gate();
    return records[id];
  }

  @override
  Future<RemoteChanges> changesSince(DateTime? since) async {
    await state.gate();
    bool after(DateTime t) => since == null || t.isAfter(since);
    return RemoteChanges(
      records: records.values.where((r) => after(r.updatedAt)).toList(),
      deletions: tombstones.values.where((d) => after(d.deletedAt)).toList(),
    );
  }
}

class FakeAccount implements RemoteAccountRepository {
  FakeAccount(this.state, this.auth);

  final FakeCloudState state;
  final FakeAuth auth;
  final consents = <String>{};
  bool deleted = false;

  @override
  Future<Map<String, dynamic>> exportData() async {
    await state.gate();
    return {
      'format': 'moneybeats-account-export',
      'account': {'id': auth.currentUser?.id},
    };
  }

  @override
  Future<void> deleteAccount() async {
    await state.gate();
    final at = auth.lastReauthenticatedAt;
    if (at == null || state.now.difference(at) > const Duration(minutes: 10)) {
      throw const CloudFailure(CloudFailureCode.reauthenticationRequired);
    }
    auth.deleteCurrent();
    deleted = true;
  }

  @override
  Future<Set<String>> activeConsents() async {
    await state.gate();
    return {...consents};
  }

  @override
  Future<void> grantConsent(String type, String policyVersion) async {
    await state.gate();
    consents.add(type);
  }

  @override
  Future<void> revokeConsent(String type) async {
    await state.gate();
    consents.remove(type);
  }
}

/// Funded campaigns, in memory. Mirrors the server's rules closely enough
/// for the app's flows: consent must match, places are limited, and the
/// decision comes from the configured requirements.
class FakeCommercial implements RemoteCommercialRepository {
  FakeCommercial(this.state, this.auth);

  final FakeCloudState state;
  final FakeAuth auth;
  final offers = <Map<String, dynamic>>[];
  final _mine = <String, Map<String, dynamic>>{};
  final submissions = <Map<String, Object?>>[];
  int _next = 1;

  /// Adds an open campaign (server-shaped JSON).
  void addOffer({
    required String id,
    String name = 'Morning listening study',
    String type = 'sponsored_listening',
    int rewardMinor = 500,
    int slots = 3,
    bool sandbox = false,
    List<Map<String, dynamic>> questions = const [],
    List<String> categories = const ['personal_music', 'sponsored_sessions'],
    int minListenSeconds = 60,
  }) => offers.add({
    'campaign_id': id,
    'campaign_type': type,
    'categories': categories,
    'campaign_name': name,
    'campaign_description':
        'Listen to one of your own songs and share how it felt.',
    'sponsor_name': 'Olive Records',
    'reward_per_completion_minor': rewardMinor,
    'currency': 'USD',
    'requires_listening': true,
    'required_completion_pct': 90,
    'min_listen_seconds': minListenSeconds,
    'speed_min': 0.75,
    'speed_max': 1.25,
    'replay_policy': 'retry_until_expiry',
    'estimated_minutes': 5,
    'slots_remaining': slots,
    'maximum_participants': slots,
    'minimum_age': 18,
    'available_countries': ['*'],
    'ends_at': '2026-12-31T00:00:00Z',
    'feedback_questions': questions,
    'consent': {
      'data_collected': [
        'eligibility_confirmation',
        'listening_summary',
        if (questions.isNotEmpty) 'feedback_answers',
      ],
      'purpose': 'Understanding how people enjoy their own music.',
      'recipients': 'Combined, anonymous results go to the sponsor.',
      'retention_days': 365,
    },
    'consent_hash': 'hash-$id',
    'is_sandbox': sandbox,
    'my_participation': null,
  });

  Map<String, dynamic> _offer(String id) =>
      offers.firstWhere((o) => o['campaign_id'] == id);

  @override
  Future<List<CampaignOffer>> availableCampaigns() async {
    await state.gate();
    return [for (final o in offers) CampaignOffer.fromJson(o)];
  }

  @override
  Future<CampaignParticipation> join(
    CampaignOffer offer, {
    required String countryCode,
    required bool ageConfirmed,
  }) async {
    await state.gate();
    final o = _offer(offer.id);
    if (offer.consentHash != o['consent_hash']) {
      throw CampaignFailure.fromCode('consent_outdated');
    }
    if (!ageConfirmed) throw CampaignFailure.fromCode('not_eligible', 'age');
    if ((o['slots_remaining'] as int) <= 0) {
      throw CampaignFailure.fromCode('campaign_full');
    }
    o['slots_remaining'] = (o['slots_remaining'] as int) - 1;
    final p = {
      'participation_id': 'part-${_next++}',
      'campaign_id': offer.id,
      'campaign_name': offer.name,
      'sponsor_name': offer.sponsorName,
      'campaign_type': offer.type.code,
      'participation_status': 'reserved',
      'reserved_reward_minor': offer.reward.minorUnits,
      'currency': 'USD',
      'reservation_expires_at': state.now
          .add(const Duration(hours: 2))
          .toIso8601String(),
      'attempts': 0,
      'decision_reason_codes': <String>[],
      'is_sandbox': offer.isSandbox,
      'joined_at': state.now
          .subtract(const Duration(minutes: 30))
          .toIso8601String(),
    };
    _mine[p['participation_id']! as String] = p;
    o['my_participation'] = p;
    return CampaignParticipation.fromJson(p);
  }

  @override
  Future<void> withdraw(String participationId) async {
    await state.gate();
    final p = _mine[participationId]!;
    p['participation_status'] = 'withdrawn';
    final o = _offer(p['campaign_id'] as String);
    o['slots_remaining'] = (o['slots_remaining'] as int) + 1;
  }

  @override
  Future<List<CampaignParticipation>> myParticipations() async {
    await state.gate();
    return [for (final p in _mine.values) CampaignParticipation.fromJson(p)];
  }

  @override
  Future<SubmissionOutcome> submit({
    required String participationId,
    String? deviceId,
    ListeningUpload? session,
    Map<String, Object?> feedback = const {},
  }) async {
    await state.gate();
    submissions.add({
      'participation': participationId,
      'device': deviceId,
      'session': session?.toJson(),
      'feedback': feedback,
    });
    final p = _mine[participationId]!;
    final o = _offer(p['campaign_id'] as String);
    for (final q in (o['feedback_questions'] as List)) {
      if ((q as Map)['required'] != false && !feedback.containsKey(q['id'])) {
        throw CampaignFailure.fromCode('feedback_missing');
      }
    }
    final codes = <String>[
      if (session == null ||
          session.completionPercentage < (o['required_completion_pct'] as int))
        'completion_below_requirement',
      if (session == null ||
          session.uniqueContentMs < (o['min_listen_seconds'] as int) * 1000)
        'listening_too_short',
    ];
    p['attempts'] = (p['attempts'] as int) + 1;
    p['decision_reason_codes'] = codes;
    if (codes.isEmpty) {
      p['participation_status'] = 'approved';
      p['commitment'] = {
        'amount_minor': p['reserved_reward_minor'],
        'currency': 'USD',
        'status': 'committed',
        'withdrawable': false,
        'created_at': state.now.toIso8601String(),
      };
    } else {
      p['participation_status'] = 'in_progress';
    }
    return SubmissionOutcome.fromJson({
      'result': codes.isEmpty ? 'accepted' : 'rejected',
      'participation_status': p['participation_status'],
      'reason_codes': codes,
      'attempts_left': codes.isEmpty ? 0 : 3 - (p['attempts'] as int),
      'reward_minor': codes.isEmpty ? p['reserved_reward_minor'] : 0,
      'currency': 'USD',
      'is_sandbox': p['is_sandbox'],
    });
  }

  @override
  Future<({Uri url, String sha256, String? title, String? artist})>
  campaignTrack(String participationId) async =>
      throw CampaignFailure.fromCode('audio_unavailable');
}

/// A complete fake backend, plus handles to poke at its parts.
class FakeCloud {
  FakeCloud() {
    auth = FakeAuth(state);
    profiles = FakeProfiles(state, auth);
    devices = FakeDevices(state, auth);
    listening = FakeListening(state, devices);
    presets = FakeRecords(state, SyncRecordType.audioPreset);
    playlists = FakeRecords(state, SyncRecordType.playlist);
    account = FakeAccount(state, auth);
    commercial = FakeCommercial(state, auth);
  }

  final state = FakeCloudState();
  late final FakeAuth auth;
  late final FakeProfiles profiles;
  late final FakeDevices devices;
  late final FakeListening listening;
  late final FakeRecords presets;
  late final FakeRecords playlists;
  late final FakeAccount account;
  late final FakeCommercial commercial;

  CloudBackend get backend => CloudBackend(
    auth: auth,
    profiles: profiles,
    devices: devices,
    listening: listening,
    presets: presets,
    playlists: playlists,
    account: account,
    commercial: commercial,
  );
}
