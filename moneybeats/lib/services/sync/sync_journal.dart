// Notes local changes that the sync engine can't discover by itself (a
// deleted row leaves nothing behind to compare).

import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

/// The kinds of records that sync as whole records with versions.
enum SyncRecordType {
  audioPreset('audio_preset', 'audio_presets'),
  playlist('playlist', 'playlists');

  const SyncRecordType(this.code, this.table);

  /// The name the server uses.
  final String code;

  /// The local table.
  final String table;

  static SyncRecordType? fromCode(String code) {
    for (final t in values) {
      if (t.code == code) return t;
    }
    return null;
  }
}

/// The operations the queue can hold.
abstract final class SyncOperationKind {
  static const delete = 'delete';
}

abstract final class SyncJournal {
  static const _uuid = Uuid();

  /// Call inside the transaction that deletes a preset or playlist. If the
  /// record belongs to an account and has reached the cloud, a deletion is
  /// queued for that account (with the version it was last synced at).
  static Future<void> recordDeletion(
    DatabaseExecutor txn,
    SyncRecordType type,
    String recordId,
  ) async {
    final rows = await txn.query(
      type.table,
      columns: ['owner_user_id'],
      where: 'id = ?',
      whereArgs: [recordId],
    );
    final owner = rows.isEmpty ? null : rows.first['owner_user_id'] as String?;
    if (owner == null) return;

    final state = await txn.query(
      'sync_state',
      columns: ['remote_version'],
      where: 'owner_user_id = ? AND record_type = ? AND record_id = ?',
      whereArgs: [owner, type.code, recordId],
    );
    if (state.isEmpty) return; // Never reached the cloud: nothing to tell.

    final now = DateTime.now().millisecondsSinceEpoch;
    await txn.insert('sync_queue', {
      'op_id': _uuid.v4(),
      'owner_user_id': owner,
      'record_type': type.code,
      'record_id': recordId,
      'operation': SyncOperationKind.delete,
      'payload': jsonEncode({
        'base_version': state.first['remote_version'],
        'deleted_at': now,
      }),
      'attempts': 0,
      'next_attempt_at': now,
      'created_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    await txn.delete(
      'sync_state',
      where: 'owner_user_id = ? AND record_type = ? AND record_id = ?',
      whereArgs: [owner, type.code, recordId],
    );
  }
}
