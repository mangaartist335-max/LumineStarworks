// The offline-first sync engine. SQLite stays the source of truth on the
// device; this service sends what changed to the cloud and brings back what
// changed elsewhere, whenever it can.
//
// One sync, in order:
//   1. make sure this device is registered (once per app run)
//   2. send queued deletions
//   3. send presets and playlists changed since they last synced
//   4. fetch what changed in the cloud and apply it
//   5. upload finished listening sessions in batches (summaries only)
//
// Failures never block music: network problems back off exponentially and
// retry; a removed device stops syncing for good.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:moneybeats/repositories/account_data_repository.dart';
import 'package:moneybeats/repositories/app_database.dart';
import 'package:moneybeats/repositories/settings_repository.dart';
import 'package:moneybeats/services/cloud/cloud_backend.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/cloud/device_identity_store.dart';
import 'package:moneybeats/services/sync/sync_conflict_resolver.dart';
import 'package:moneybeats/services/sync/sync_journal.dart';

enum SyncPhase {
  /// Signed out, or accounts aren't set up.
  off,
  idle,
  syncing,
  offline,

  /// Switched off by the person.
  disabled,
  error,
}

@immutable
class SyncStatus {
  const SyncStatus({
    this.phase = SyncPhase.off,
    this.pending = 0,
    this.lastSyncedAt,
    this.message,
    this.conflictsResolved = 0,
  });

  final SyncPhase phase;

  /// Changes on this device waiting to reach the cloud.
  final int pending;
  final DateTime? lastSyncedAt;
  final String? message;
  final int conflictsResolved;

  /// One line for the profile and settings screens.
  String get summary => switch (phase) {
    SyncPhase.off => 'Not signed in',
    SyncPhase.syncing => 'Syncing...',
    SyncPhase.disabled => 'Cloud sync is off',
    SyncPhase.offline =>
      pending > 0
          ? "Offline · $pending ${pending == 1 ? 'change' : 'changes'} waiting"
          : "Offline · we'll sync when you're back",
    SyncPhase.error => message ?? "Sync didn't finish. We'll try again soon.",
    SyncPhase.idle =>
      pending > 0
          ? '$pending ${pending == 1 ? 'change' : 'changes'} waiting to sync'
          : 'All records synchronized',
  };

  SyncStatus copyWith({
    SyncPhase? phase,
    int? pending,
    DateTime? lastSyncedAt,
    String? message,
    bool clearMessage = false,
    int? conflictsResolved,
  }) => SyncStatus(
    phase: phase ?? this.phase,
    pending: pending ?? this.pending,
    lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    message: clearMessage ? null : (message ?? this.message),
    conflictsResolved: conflictsResolved ?? this.conflictsResolved,
  );
}

/// Local switches (the cloud copy of the same choices is enforced on the
/// server too).
abstract final class CloudSettingsKeys {
  static const syncEnabled = 'cloud.sync_enabled';
  static const listeningSyncEnabled = 'cloud.listening_sync_enabled';
  static String cursor(String userId, SyncRecordType type) =>
      'sync.cursor.$userId.${type.code}';
}

class CloudSyncService {
  CloudSyncService({
    required this._cloud,
    required this._data,
    required this._settings,
    required this._devices,
    this._changes,
    this._resolver = const SyncConflictResolver(),
    DateTime Function()? clock,
    this.debounce = const Duration(seconds: 8),
    this.periodic = const Duration(minutes: 15),
    math.Random? random,
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? math.Random();

  final CloudBackend _cloud;
  final AccountDataRepository _data;
  final SettingsRepository _settings;
  final DeviceIdentityStore _devices;
  final Stream<DataChange>? _changes;
  final SyncConflictResolver _resolver;
  final DateTime Function() _clock;
  final math.Random _random;
  final Duration debounce;
  final Duration periodic;

  /// Called when the server says this device was removed from the account.
  void Function()? onDeviceRevoked;

  /// Called when the session can't be used any more.
  void Function()? onSessionExpired;

  final _statusController = StreamController<SyncStatus>.broadcast();
  SyncStatus _status = const SyncStatus();

  String? _userId;
  String? _registeredFor;
  StreamSubscription<DataChange>? _changesSub;
  Timer? _debounceTimer;
  Timer? _periodicTimer;
  Timer? _retryTimer;
  Future<SyncStatus>? _running;
  bool _again = false;
  bool _mayReconnect = false;
  int _failures = 0;
  bool _disposed = false;

  /// Most listening batches sent in one sync (50 each).
  static const maxListeningBatches = 20;

  SyncStatus get status => _status;
  Stream<SyncStatus> get statusStream => _statusController.stream;
  String? get userId => _userId;

  /// Starts syncing for [userId]: now, after local changes, and every
  /// [periodic] while the app is open.
  ///
  /// [freshSignIn] is true right after the person typed their password (or
  /// opened an email link). Only then may a device that was removed from
  /// the account reconnect, as a new device. A restored session can't.
  Future<void> start(String userId, {bool freshSignIn = false}) async {
    if (_userId == userId && _changesSub != null) return;
    await stop();
    _userId = userId;
    _mayReconnect = freshSignIn;
    _changesSub = _changes?.listen((change) {
      if (change != DataChange.tracks) schedule();
    });
    _periodicTimer = Timer.periodic(periodic, (_) => schedule(immediate: true));
    unawaited(syncNow());
  }

  /// Stops everything (sign-out, account deleted). Queued changes stay on
  /// the device for when this account signs in again.
  Future<void> stop() async {
    _debounceTimer?.cancel();
    _periodicTimer?.cancel();
    _retryTimer?.cancel();
    await _changesSub?.cancel();
    _changesSub = null;
    _userId = null;
    _registeredFor = null;
    _failures = 0;
    _emit(const SyncStatus());
  }

  /// Asks for a sync soon (changes are batched for [debounce]).
  void schedule({bool immediate = false}) {
    if (_userId == null || _disposed) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
      immediate ? Duration.zero : debounce,
      () => unawaited(syncNow()),
    );
  }

  /// Runs one sync now (or joins the one already running).
  Future<SyncStatus> syncNow() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    final future = _sync().whenComplete(() {
      _running = null;
      if (_again && !_disposed) {
        _again = false;
        schedule();
      }
    });
    _running = future;
    return future;
  }

  Future<SyncStatus> _sync() async {
    final uid = _userId;
    if (uid == null) return _status;
    if (!await _settings.getBool(
      CloudSettingsKeys.syncEnabled,
      fallback: true,
    )) {
      _emit(_status.copyWith(phase: SyncPhase.disabled, clearMessage: true));
      return _status;
    }
    _emit(_status.copyWith(phase: SyncPhase.syncing, clearMessage: true));
    var conflicts = 0;
    try {
      await _ensureDevice(uid);
      conflicts += await _pushDeletions(uid);
      conflicts += await _pushRecords(uid);
      await _pullRecords(uid);
      await _uploadListening(uid);
      if (_userId != uid) return _status; // Signed out meanwhile.
      _failures = 0;
      _emit(
        SyncStatus(
          phase: SyncPhase.idle,
          pending: await pendingCount(uid),
          lastSyncedAt: _clock(),
          conflictsResolved: _status.conflictsResolved + conflicts,
        ),
      );
    } on CloudFailure catch (failure) {
      await _handleFailure(uid, failure);
    } catch (e) {
      debugPrint('Sync stopped unexpectedly: ${e.runtimeType}');
      await _handleFailure(uid, const CloudFailure(CloudFailureCode.unknown));
    }
    return _status;
  }

  Future<void> _handleFailure(String uid, CloudFailure failure) async {
    if (_userId != uid) return;
    final pending = await pendingCount(uid);
    switch (failure.code) {
      case CloudFailureCode.deviceRevoked:
        await _devices.reset();
        _emit(
          _status.copyWith(
            phase: SyncPhase.error,
            message: failure.message,
            pending: pending,
          ),
        );
        onDeviceRevoked?.call();
      case CloudFailureCode.sessionExpired:
        _emit(
          _status.copyWith(
            phase: SyncPhase.error,
            message: failure.message,
            pending: pending,
          ),
        );
        onSessionExpired?.call();
      case CloudFailureCode.syncDisabled:
        _emit(
          _status.copyWith(
            phase: SyncPhase.disabled,
            message: failure.message,
            pending: pending,
          ),
        );
      default:
        _failures++;
        final wait = backoff(_failures);
        _retryTimer?.cancel();
        _retryTimer = Timer(wait, () => unawaited(syncNow()));
        _emit(
          _status.copyWith(
            phase: failure.code == CloudFailureCode.offline
                ? SyncPhase.offline
                : SyncPhase.error,
            message: failure.message,
            pending: pending,
          ),
        );
    }
  }

  /// 5 s, 10 s, 20 s... up to 30 minutes, with a little jitter so many
  /// devices don't retry in step.
  Duration backoff(int failures) {
    final seconds = math.min(1800, 5 * math.pow(2, math.max(0, failures - 1)));
    final jitter = 1 + _random.nextDouble() * 0.2;
    return Duration(milliseconds: (seconds * 1000 * jitter).round());
  }

  Future<int> pendingCount(String uid) async =>
      await _data.queuedCount(uid) +
      (await _data.pendingRecords(uid)).length +
      (await _listeningEnabled() ? await _data.pendingListeningCount(uid) : 0);

  Future<bool> _listeningEnabled() =>
      _settings.getBool(CloudSettingsKeys.listeningSyncEnabled, fallback: true);

  Future<void> _ensureDevice(String uid) async {
    if (_registeredFor == uid) return;
    try {
      await _cloud.devices.register(await _devices.current());
    } on CloudFailure catch (f) {
      if (f.code != CloudFailureCode.deviceRevoked || !_mayReconnect) rethrow;
      // Removed earlier, and the person just signed in again here: connect
      // this install as a new device.
      await _devices.reset();
      await _cloud.devices.register(await _devices.current());
    }
    _mayReconnect = false;
    _registeredFor = uid;
  }

  /// Sends queued deletions. Returns how many conflicts were settled.
  Future<int> _pushDeletions(String uid) async {
    var conflicts = 0;
    for (final op in await _data.dueOperations(uid, _clock())) {
      if (op.operation != SyncOperationKind.delete) {
        await _data.completeOperation(op.opId);
        continue;
      }
      final remote = _cloud.records(op.type);
      final base = (op.payload['base_version'] as num?)?.toInt();
      final result = await remote.delete(op.recordId, baseVersion: base);
      if (result == 'conflict') {
        // Edited on another device after this one last synced.
        conflicts++;
        final copy = await remote.fetch(op.recordId);
        final deletedAt = DateTime.fromMillisecondsSinceEpoch(
          (op.payload['deleted_at'] as num?)?.toInt() ?? 0,
        );
        if (copy == null ||
            _resolver.resolveDeletion(
                  deletedAt: deletedAt,
                  remoteUpdatedAt: copy.updatedAt,
                ) ==
                ConflictChoice.keepLocal) {
          await remote.delete(op.recordId);
        } else {
          // The later edit wins: bring it back to this device.
          await _data.applyRemote(uid, op.type, copy);
        }
      }
      await _data.completeOperation(op.opId);
    }
    return conflicts;
  }

  /// Sends changed presets and playlists. Returns conflicts settled.
  Future<int> _pushRecords(String uid) async {
    var conflicts = 0;
    for (final record in await _data.pendingRecords(uid)) {
      final remote = _cloud.records(record.type);
      final result = await remote.save(
        record.id,
        record.name,
        record.data,
        record.baseVersion,
      );
      switch (result.status) {
        case SaveStatus.saved:
          await _data.markSynced(
            uid,
            record.type,
            record.id,
            result.version!,
            record.localUpdatedAt,
          );
        case SaveStatus.deleted:
          // Deleted on another device; deletions are final.
          await _data.applyRemoteDeletion(uid, record.type, record.id);
        case SaveStatus.conflict:
          conflicts++;
          final copy = await remote.fetch(record.id);
          if (copy == null) break; // Try again next sync.
          final choice = _resolver.resolve(
            localUpdatedAt: DateTime.fromMillisecondsSinceEpoch(
              record.localUpdatedAt,
            ),
            remoteUpdatedAt: copy.updatedAt,
          );
          if (choice == ConflictChoice.keepLocal) {
            final again = await remote.save(
              record.id,
              record.name,
              record.data,
              copy.version,
            );
            if (again.status == SaveStatus.saved) {
              await _data.markSynced(
                uid,
                record.type,
                record.id,
                again.version!,
                record.localUpdatedAt,
              );
            }
          } else {
            await _data.applyRemote(uid, record.type, copy);
          }
      }
    }
    return conflicts;
  }

  /// Applies what changed in the cloud since the last sync.
  Future<void> _pullRecords(String uid) async {
    for (final type in SyncRecordType.values) {
      final key = CloudSettingsKeys.cursor(uid, type);
      final since = DateTime.tryParse(await _settings.getString(key) ?? '');
      final changes = await _cloud.records(type).changesSince(since);

      for (final gone in changes.deletions) {
        await _data.applyRemoteDeletion(uid, type, gone.id);
      }
      for (final record in changes.records) {
        final known = await _data.syncedVersion(uid, type, record.id);
        if (known != null && record.version <= known) continue;
        if (await _data.hasPendingDeletion(uid, type, record.id)) continue;
        if (known != null) {
          // Changed here too since the last sync? Then the next push
          // settles it; don't overwrite unsent work.
          final local = await _data.localUpdatedAt(type, record.id);
          final pending = await _data.pendingRecords(uid);
          if (local != null &&
              pending.any((p) => p.type == type && p.id == record.id)) {
            continue;
          }
        }
        await _data.applyRemote(uid, type, record);
      }

      final cursor = changes.cursor;
      if (cursor != null) {
        await _settings.setString(key, cursor.toUtc().toIso8601String());
      }
    }
  }

  /// Uploads finished sessions, 50 at a time.
  Future<void> _uploadListening(String uid) async {
    if (!await _listeningEnabled()) return;
    final device = await _devices.current();
    for (var round = 0; round < maxListeningBatches; round++) {
      final batch = await _data.pendingListening(uid);
      if (batch.isEmpty) return;
      final acks = await _cloud.listening.submit(device.deviceId, batch);
      await _data.applyListeningAcks(acks);
      // Anything not acknowledged stays queued for the next sync.
      if (acks.length < batch.length) return;
    }
  }

  void _emit(SyncStatus status) {
    _status = status;
    if (!_statusController.isClosed) _statusController.add(status);
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
    await _statusController.close();
  }
}
