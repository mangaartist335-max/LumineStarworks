// The local side of accounts and sync: who owns which records, what still
// needs to reach the cloud, and applying what came back from it.

import 'dart:convert';

import 'package:moneybeats/models/audio_effects.dart';
import 'package:moneybeats/repositories/app_database.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/sync/sync_journal.dart';
import 'package:sqflite/sqflite.dart';

/// Records made on this device as a guest (not linked to any account).
class GuestRecordCounts {
  const GuestRecordCounts({
    this.sessions = 0,
    this.presets = 0,
    this.playlists = 0,
  });

  final int sessions;
  final int presets;
  final int playlists;

  bool get isEmpty => sessions == 0 && presets == 0 && playlists == 0;
}

/// A local preset or playlist that changed since it last reached the cloud.
class PendingRecord {
  const PendingRecord({
    required this.type,
    required this.id,
    required this.name,
    required this.data,
    required this.localUpdatedAt,
    required this.baseVersion,
  });

  final SyncRecordType type;
  final String id;
  final String name;
  final Map<String, dynamic> data;
  final int localUpdatedAt;

  /// The cloud version this device last saw (0: never synced).
  final int baseVersion;
}

/// A queued operation (deletions).
class QueuedOperation {
  const QueuedOperation({
    required this.opId,
    required this.type,
    required this.recordId,
    required this.operation,
    required this.payload,
    required this.attempts,
  });

  final String opId;
  final SyncRecordType type;
  final String recordId;
  final String operation;
  final Map<String, dynamic> payload;
  final int attempts;
}

/// A song in a synced playlist that isn't in this device's library.
class UnavailablePlaylistTrack {
  const UnavailablePlaylistTrack({
    required this.title,
    this.artist,
    this.durationMs,
  });

  final String title;
  final String? artist;
  final int? durationMs;
}

class AccountDataRepository {
  AccountDataRepository(this._database);

  final AppDatabase _database;
  Database get _db => _database.db;

  static const _finalStatuses = "('completed','skipped','finalized')";

  /// Most sessions sent in one upload.
  static const maxBatch = 50;

  // ------------------------------------------------------- ownership

  Future<GuestRecordCounts> guestRecordCounts() async {
    Future<int> count(String sql) async =>
        Sqflite.firstIntValue(await _db.rawQuery(sql)) ?? 0;
    return GuestRecordCounts(
      sessions: await count(
        'SELECT COUNT(*) FROM listening_sessions '
        'WHERE owner_user_id IS NULL AND cloud_status IS NULL '
        'AND session_status IN $_finalStatuses',
      ),
      presets: await count(
        'SELECT COUNT(*) FROM audio_presets WHERE owner_user_id IS NULL',
      ),
      playlists: await count(
        'SELECT COUNT(*) FROM playlists WHERE owner_user_id IS NULL',
      ),
    );
  }

  /// Links this device's guest records to [userId], because the person
  /// chose to. Linked listening history is marked as such, so it's never
  /// treated as having been recorded while signed in.
  Future<void> linkGuestRecords(String userId) async {
    await _db.transaction((txn) async {
      await txn.rawUpdate(
        "UPDATE listening_sessions SET owner_user_id = ?, origin = 'guest_linked' "
        'WHERE owner_user_id IS NULL AND cloud_status IS NULL',
        [userId],
      );
      await txn.rawUpdate(
        'UPDATE audio_presets SET owner_user_id = ? WHERE owner_user_id IS NULL',
        [userId],
      );
      await txn.rawUpdate(
        'UPDATE playlists SET owner_user_id = ? WHERE owner_user_id IS NULL',
        [userId],
      );
    });
    _database
      ..notify(DataChange.listening)
      ..notify(DataChange.presets)
      ..notify(DataChange.playlists);
  }

  /// After an account is deleted but the person keeps their music here: the
  /// records become guest records again, and its listening history is
  /// marked so it can never be uploaded to another account.
  Future<void> releaseAccount(String userId) async {
    await _db.transaction((txn) async {
      await txn.rawUpdate(
        "UPDATE listening_sessions SET owner_user_id = NULL, origin = 'guest', "
        "cloud_status = COALESCE(cloud_status, 'account_deleted') "
        'WHERE owner_user_id = ?',
        [userId],
      );
      for (final table in ['audio_presets', 'playlists']) {
        await txn.rawUpdate(
          'UPDATE $table SET owner_user_id = NULL WHERE owner_user_id = ?',
          [userId],
        );
      }
      await txn.delete(
        'sync_state',
        where: 'owner_user_id = ?',
        whereArgs: [userId],
      );
      await txn.delete(
        'sync_queue',
        where: 'owner_user_id = ?',
        whereArgs: [userId],
      );
    });
  }

  /// Removes this device's presets, playlists and sync bookkeeping (used
  /// when someone deletes their account and chooses not to keep anything
  /// here). Songs and listening history are removed by their repositories.
  Future<void> wipeCollections() async {
    await _db.transaction((txn) async {
      for (final table in [
        'track_audio_presets',
        'audio_presets',
        'playlist_remote_tracks',
        'playlist_tracks',
        'playlists',
        'sync_state',
        'sync_queue',
      ]) {
        await txn.delete(table);
      }
    });
    _database
      ..notify(DataChange.presets)
      ..notify(DataChange.playlists);
  }

  // ------------------------------------------------------- listening

  /// Finished sessions of [userId] the cloud hasn't acknowledged, oldest
  /// first.
  Future<List<ListeningUpload>> pendingListening(
    String userId, {
    int limit = maxBatch,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT s.*, t.content_hash FROM listening_sessions s '
      'LEFT JOIN tracks t ON t.id = s.track_id '
      'WHERE s.owner_user_id = ? AND s.cloud_status IS NULL '
      'AND s.session_status IN $_finalStatuses AND s.ended_at_utc IS NOT NULL '
      'ORDER BY s.started_at_utc LIMIT ?',
      [userId, limit],
    );
    return rows.map(_toUpload).toList();
  }

  Future<int> pendingListeningCount(String userId) async =>
      Sqflite.firstIntValue(
        await _db.rawQuery(
          'SELECT COUNT(*) FROM listening_sessions WHERE owner_user_id = ? '
          'AND cloud_status IS NULL AND session_status IN $_finalStatuses '
          'AND ended_at_utc IS NOT NULL',
          [userId],
        ),
      ) ??
      0;

  /// Finished listens by [userId] since [since] (newest first, completed
  /// ones first), for choosing which listen to submit to a campaign. With
  /// [fingerprint], only listens of that exact file.
  Future<List<({ListeningUpload upload, String title, String? artist})>>
  campaignListens(
    String userId, {
    required DateTime since,
    String? fingerprint,
    int limit = 20,
  }) async {
    final rows = await _db.rawQuery(
      'SELECT s.*, t.content_hash FROM listening_sessions s '
      'LEFT JOIN tracks t ON t.id = s.track_id '
      'WHERE s.owner_user_id = ? AND s.session_status IN $_finalStatuses '
      'AND s.ended_at_utc IS NOT NULL AND s.started_at_utc >= ? '
      '${fingerprint == null ? '' : 'AND t.content_hash = ? '}'
      "ORDER BY CASE WHEN s.session_status = 'completed' THEN 0 ELSE 1 END, "
      's.started_at_utc DESC LIMIT ?',
      [userId, since.millisecondsSinceEpoch, ?fingerprint, limit],
    );
    return [
      for (final r in rows)
        (
          upload: _toUpload(r),
          title: r['track_title'] as String? ?? 'Unknown song',
          artist: r['track_artist'] as String?,
        ),
    ];
  }

  ListeningUpload _toUpload(Map<String, Object?> r) {
    final speed = _decode(r['playback_speed_summary']);
    final flags = _decodeList(r['integrity_flags']);
    final hash = r['content_hash'] as String?;
    final origin = r['origin'] as String?;
    return ListeningUpload(
      localSessionId: r['session_id']! as String,
      trackFingerprint: hash != null && RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)
          ? hash
          : null,
      startedAt: DateTime.fromMillisecondsSinceEpoch(
        r['started_at_utc']! as int,
        isUtc: true,
      ),
      endedAt: DateTime.fromMillisecondsSinceEpoch(
        r['ended_at_utc']! as int,
        isUtc: true,
      ),
      elapsedMs: (r['elapsed_playback_ms'] as num?)?.toInt() ?? 0,
      mediaDurationMs: (r['media_duration_ms'] as num?)?.toInt() ?? 0,
      uniqueContentMs: (r['unique_content_played_ms'] as num?)?.toInt() ?? 0,
      completionPercentage:
          ((r['completion_percentage'] as num?)?.toDouble() ?? 0).clamp(0, 100),
      status: r['session_status']! as String,
      reachedEnd: (r['reached_end'] as num?) == 1,
      speedMin: (speed['min'] as num?)?.toDouble(),
      speedMax: (speed['max'] as num?)?.toDouble(),
      clientFlags: flags
          .whereType<String>()
          .where((f) => RegExp(r'^[a-z_]{1,40}$').hasMatch(f))
          .take(20)
          .toList(),
      origin: origin == 'guest_linked' ? 'guest_linked' : 'signed_in',
      policyVersion: (r['policy_version'] as num?)?.toInt() ?? 0,
    );
  }

  /// Stores the server's answers, so acknowledged sessions aren't sent again.
  Future<void> applyListeningAcks(List<ListeningAck> acks) async {
    if (acks.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = _db.batch();
    for (final ack in acks) {
      batch.update(
        'listening_sessions',
        {
          'cloud_status': ack.result,
          'cloud_submission_id': ack.submissionId,
          'cloud_assessment': ack.assessmentStatus,
          'cloud_synced_at': now,
        },
        where: 'session_id = ?',
        whereArgs: [ack.localSessionId],
      );
    }
    await batch.commit(noResult: true);
  }

  /// How many of [userId]'s sessions the cloud has acknowledged.
  Future<int> syncedListeningCount(String userId) async =>
      Sqflite.firstIntValue(
        await _db.rawQuery(
          'SELECT COUNT(*) FROM listening_sessions WHERE owner_user_id = ? '
          "AND cloud_status IN ('stored', 'duplicate')",
          [userId],
        ),
      ) ??
      0;

  // ------------------------------------------------ presets and playlists

  /// Presets and playlists of [userId] changed since they last synced.
  Future<List<PendingRecord>> pendingRecords(String userId) async {
    final pending = <PendingRecord>[];

    final presets = await _db.rawQuery(
      'SELECT p.*, s.remote_version, s.local_updated_at FROM audio_presets p '
      'LEFT JOIN sync_state s ON s.owner_user_id = p.owner_user_id '
      "AND s.record_type = 'audio_preset' AND s.record_id = p.id "
      'WHERE p.owner_user_id = ? '
      'AND (s.record_id IS NULL OR p.updated_at > s.local_updated_at)',
      [userId],
    );
    for (final p in presets) {
      pending.add(
        PendingRecord(
          type: SyncRecordType.audioPreset,
          id: p['id']! as String,
          name: p['name']! as String,
          data: {'settings': _decode(p['settings'])},
          localUpdatedAt: p['updated_at']! as int,
          baseVersion: (p['remote_version'] as int?) ?? 0,
        ),
      );
    }

    final playlists = await _db.rawQuery(
      'SELECT p.*, s.remote_version FROM playlists p '
      'LEFT JOIN sync_state s ON s.owner_user_id = p.owner_user_id '
      "AND s.record_type = 'playlist' AND s.record_id = p.id "
      'WHERE p.owner_user_id = ? '
      'AND (s.record_id IS NULL OR p.updated_at > s.local_updated_at)',
      [userId],
    );
    for (final p in playlists) {
      final id = p['id']! as String;
      pending.add(
        PendingRecord(
          type: SyncRecordType.playlist,
          id: id,
          name: p['name']! as String,
          data: {'tracks': await _playlistTrackRefs(id)},
          localUpdatedAt: p['updated_at']! as int,
          baseVersion: (p['remote_version'] as int?) ?? 0,
        ),
      );
    }
    return pending;
  }

  /// The playlist's songs as references: the ones in this library, in
  /// order, then any synced songs this device doesn't have (so they aren't
  /// dropped from the cloud copy).
  Future<List<Map<String, dynamic>>> _playlistTrackRefs(String id) async {
    final local = await _db.rawQuery(
      'SELECT t.content_hash, t.title, t.artist, t.duration_ms '
      'FROM playlist_tracks pt JOIN tracks t ON t.id = pt.track_id '
      'WHERE pt.playlist_id = ? ORDER BY pt.position',
      [id],
    );
    final refs = [
      for (final t in local)
        {
          'fingerprint': t['content_hash'],
          'title': t['title'],
          'artist': t['artist'],
          'duration_ms': t['duration_ms'],
        },
    ];
    final present = refs.map((r) => r['fingerprint']).toSet();
    final remote = await _db.query(
      'playlist_remote_tracks',
      where: 'playlist_id = ?',
      whereArgs: [id],
      orderBy: 'position',
    );
    for (final r in remote) {
      if (present.add(r['fingerprint'])) {
        refs.add({
          'fingerprint': r['fingerprint'],
          'title': r['title'],
          'artist': r['artist'],
          'duration_ms': r['duration_ms'],
        });
      }
    }
    return refs;
  }

  /// Remembers that [type]/[id] is now at [version] in the cloud.
  Future<void> markSynced(
    String userId,
    SyncRecordType type,
    String id,
    int version,
    int localUpdatedAt,
  ) => _db.insert('sync_state', {
    'owner_user_id': userId,
    'record_type': type.code,
    'record_id': id,
    'remote_version': version,
    'local_updated_at': localUpdatedAt,
    'synced_at': DateTime.now().millisecondsSinceEpoch,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<int?> syncedVersion(
    String userId,
    SyncRecordType type,
    String id,
  ) async {
    final rows = await _db.query(
      'sync_state',
      columns: ['remote_version'],
      where: 'owner_user_id = ? AND record_type = ? AND record_id = ?',
      whereArgs: [userId, type.code, id],
    );
    return rows.isEmpty ? null : rows.first['remote_version'] as int?;
  }

  /// Applies a record from the cloud to this device (creating it if new).
  Future<void> applyRemote(
    String userId,
    SyncRecordType type,
    RemoteRecord record,
  ) async {
    // Local change tracking uses this device's clock only, so a server
    // clock that runs ahead can't hide the next local edit.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((txn) async {
      final existing = await txn.query(
        type.table,
        columns: ['id', 'owner_user_id'],
        where: 'id = ?',
        whereArgs: [record.id],
      );
      // Never overwrite a record that belongs to someone else on this device.
      if (existing.isNotEmpty && existing.first['owner_user_id'] != userId) {
        return;
      }
      if (type == SyncRecordType.audioPreset) {
        final settings = AudioEffectSettings.fromJson(
          (record.data['settings'] as Map?)?.cast<String, dynamic>() ??
              const {},
        ).validated();
        final row = {
          'name': _clean(record.name, 40, 'My sound'),
          'settings': jsonEncode(settings.toJson()),
          'updated_at': stamp,
          'owner_user_id': userId,
        };
        if (existing.isEmpty) {
          await txn.insert('audio_presets', {
            'id': record.id,
            'created_at': stamp,
            ...row,
          });
        } else {
          await txn.update(
            'audio_presets',
            row,
            where: 'id = ?',
            whereArgs: [record.id],
          );
        }
      } else {
        final row = {
          'name': _clean(record.name, 80, 'My playlist'),
          'updated_at': stamp,
          'owner_user_id': userId,
        };
        if (existing.isEmpty) {
          await txn.insert('playlists', {
            'id': record.id,
            'created_at': stamp,
            ...row,
          });
        } else {
          await txn.update(
            'playlists',
            row,
            where: 'id = ?',
            whereArgs: [record.id],
          );
        }
        await _applyPlaylistTracks(txn, record.id, record.data, stamp);
      }
      await txn.insert('sync_state', {
        'owner_user_id': userId,
        'record_type': type.code,
        'record_id': record.id,
        'remote_version': record.version,
        'local_updated_at': stamp,
        'synced_at': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    _database.notify(
      type == SyncRecordType.audioPreset
          ? DataChange.presets
          : DataChange.playlists,
    );
  }

  Future<void> _applyPlaylistTracks(
    Transaction txn,
    String playlistId,
    Map<String, dynamic> data,
    int stamp,
  ) async {
    final refs = (data['tracks'] as List? ?? const [])
        .whereType<Map>()
        .map((m) => m.cast<String, dynamic>())
        .where((m) => m['fingerprint'] is String)
        .toList();
    await txn.delete(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
    );
    await txn.delete(
      'playlist_remote_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
    );
    var position = 0;
    for (var i = 0; i < refs.length; i++) {
      final ref = refs[i];
      await txn.insert('playlist_remote_tracks', {
        'playlist_id': playlistId,
        'position': i,
        'fingerprint': ref['fingerprint'],
        'title': (ref['title'] as String?) ?? 'Unknown song',
        'artist': ref['artist'] as String?,
        'duration_ms': (ref['duration_ms'] as num?)?.toInt(),
      });
      final match = await txn.query(
        'tracks',
        columns: ['id'],
        where: 'content_hash = ?',
        whereArgs: [ref['fingerprint']],
        limit: 1,
      );
      if (match.isNotEmpty) {
        await txn.insert('playlist_tracks', {
          'playlist_id': playlistId,
          'track_id': match.first['id'],
          'position': position++,
          'added_at': stamp,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    }
  }

  /// Applies a cloud deletion: removes this device's copy (if it belongs to
  /// [userId]) without queueing another deletion.
  Future<void> applyRemoteDeletion(
    String userId,
    SyncRecordType type,
    String id,
  ) async {
    await _db.transaction((txn) async {
      await txn.delete(
        type.table,
        where: 'id = ? AND owner_user_id = ?',
        whereArgs: [id, userId],
      );
      if (type == SyncRecordType.audioPreset) {
        await txn.delete(
          'track_audio_presets',
          where: 'preset_id = ?',
          whereArgs: [id],
        );
      }
      await txn.delete(
        'sync_state',
        where: 'owner_user_id = ? AND record_type = ? AND record_id = ?',
        whereArgs: [userId, type.code, id],
      );
    });
    _database.notify(
      type == SyncRecordType.audioPreset
          ? DataChange.presets
          : DataChange.playlists,
    );
  }

  /// Whether a deletion of [type]/[id] is still waiting to be sent.
  Future<bool> hasPendingDeletion(
    String userId,
    SyncRecordType type,
    String id,
  ) async => (await _db.query(
    'sync_queue',
    where: 'owner_user_id = ? AND record_type = ? AND record_id = ?',
    whereArgs: [userId, type.code, id],
  )).isNotEmpty;

  /// Local change time of a record (null if it isn't on this device).
  Future<int?> localUpdatedAt(SyncRecordType type, String id) async {
    final rows = await _db.query(
      type.table,
      columns: ['updated_at'],
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.first['updated_at'] as int?;
  }

  /// Songs of a synced playlist that aren't in this library.
  Future<List<UnavailablePlaylistTrack>> unavailableTracks(
    String playlistId,
  ) async {
    final rows = await _db.rawQuery(
      'SELECT r.* FROM playlist_remote_tracks r '
      'LEFT JOIN tracks t ON t.content_hash = r.fingerprint '
      'WHERE r.playlist_id = ? AND t.id IS NULL ORDER BY r.position',
      [playlistId],
    );
    return [
      for (final r in rows)
        UnavailablePlaylistTrack(
          title: (r['title'] as String?) ?? 'Unknown song',
          artist: r['artist'] as String?,
          durationMs: r['duration_ms'] as int?,
        ),
    ];
  }

  // ------------------------------------------------------------- queue

  Future<List<QueuedOperation>> dueOperations(
    String userId,
    DateTime now,
  ) async {
    final rows = await _db.query(
      'sync_queue',
      where: 'owner_user_id = ? AND next_attempt_at <= ?',
      whereArgs: [userId, now.millisecondsSinceEpoch],
      orderBy: 'created_at',
      limit: 200,
    );
    return [
      for (final r in rows)
        if (SyncRecordType.fromCode(r['record_type']! as String)
            case final type?)
          QueuedOperation(
            opId: r['op_id']! as String,
            type: type,
            recordId: r['record_id']! as String,
            operation: r['operation']! as String,
            payload: _decode(r['payload']),
            attempts: r['attempts']! as int,
          ),
    ];
  }

  Future<int> queuedCount(String userId) async =>
      Sqflite.firstIntValue(
        await _db.rawQuery(
          'SELECT COUNT(*) FROM sync_queue WHERE owner_user_id = ?',
          [userId],
        ),
      ) ??
      0;

  Future<void> completeOperation(String opId) =>
      _db.delete('sync_queue', where: 'op_id = ?', whereArgs: [opId]);

  Future<void> retryOperationLater(
    String opId,
    String error,
    DateTime nextAttempt,
  ) => _db.rawUpdate(
    'UPDATE sync_queue SET attempts = attempts + 1, last_error = ?, '
    'next_attempt_at = ? WHERE op_id = ?',
    [error, nextAttempt.millisecondsSinceEpoch, opId],
  );

  // ------------------------------------------------------------ helpers

  static Map<String, dynamic> _decode(Object? text) {
    if (text is! String || text.isEmpty) return {};
    try {
      final value = jsonDecode(text);
      return value is Map ? value.cast<String, dynamic>() : {};
    } catch (_) {
      return {};
    }
  }

  static List<dynamic> _decodeList(Object? text) {
    if (text is! String || text.isEmpty) return const [];
    try {
      final value = jsonDecode(text);
      return value is List ? value : const [];
    } catch (_) {
      return const [];
    }
  }

  static String _clean(String name, int max, String fallback) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return fallback;
    return trimmed.length > max ? trimmed.substring(0, max) : trimmed;
  }
}
