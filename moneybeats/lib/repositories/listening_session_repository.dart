// Stores listening sessions, their events and per-day totals, locally.

import 'dart:convert';

import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/repositories/app_database.dart';
import 'package:moneybeats/services/cloud/account_scope.dart';
import 'package:moneybeats/services/listening/coverage_map.dart';
import 'package:sqflite/sqflite.dart';

/// `YYYY-MM-DD` for the listener's local day of [utc].
String localDayOf(DateTime utc) {
  final l = utc.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)}';
}

/// One day's totals.
class DailyListeningStats {
  const DailyListeningStats({
    required this.date,
    this.totalPlayback = Duration.zero,
    this.tracksStarted = 0,
    this.tracksCompleted = 0,
    this.uniqueTracks = 0,
    this.sessionCount = 0,
  });

  final String date;
  final Duration totalPlayback;
  final int tracksStarted;
  final int tracksCompleted;
  final int uniqueTracks;
  final int sessionCount;
}

/// Totals for a range of days.
class PeriodTotals {
  const PeriodTotals({
    this.playback = Duration.zero,
    this.sessions = 0,
    this.completed = 0,
    this.uniqueTracks = 0,
  });

  final Duration playback;
  final int sessions;
  final int completed;
  final int uniqueTracks;
}

/// A most-played song, artist or album.
class TopListeningItem {
  const TopListeningItem({
    required this.title,
    required this.plays,
    required this.playback,
    this.subtitle,
    this.trackId,
  });

  final String title;
  final String? subtitle;
  final String? trackId;
  final int plays;
  final Duration playback;
}

enum HistoryFilter { all, completed, skipped }

enum HistorySort { mostRecent, longestListening }

class ListeningSessionRepository {
  ListeningSessionRepository(this._database, {AccountScope? scope})
    : _scope = scope ?? AccountScope();

  final AppDatabase _database;
  final AccountScope _scope;
  Database get _db => _database.db;

  static const _openStatuses =
      "('created','active','paused','buffering','interrupted')";
  static const _finalStatuses = "('completed','skipped','finalized')";

  Stream<void> get changes =>
      _database.changes.where((c) => c == DataChange.listening);

  void _notify() => _database.notify(DataChange.listening);

  // ------------------------------------------------------------- writing

  /// A new row also records who it belongs to (set once, never changed by
  /// later updates).
  Map<String, Object?> _insertRow(ListeningSession s) => {
    ..._toRow(s),
    'owner_user_id': _scope.userId,
    'origin': _scope.origin,
  };

  Map<String, Object?> _toRow(ListeningSession s) => {
    'session_id': s.id,
    'track_id': s.trackId,
    'track_title': s.trackTitle,
    'track_artist': s.trackArtist,
    'track_album': s.trackAlbum,
    'started_at_utc': s.startedAt.millisecondsSinceEpoch,
    'ended_at_utc': s.endedAt?.millisecondsSinceEpoch,
    'local_day': localDayOf(s.startedAt),
    'local_hour': s.startedAt.toLocal().hour,
    'elapsed_playback_ms': s.elapsed.inMilliseconds,
    'media_duration_ms': s.mediaDuration.inMilliseconds,
    'media_content_played_ms': s.mediaContentPlayed.inMilliseconds,
    'unique_content_played_ms': s.uniqueContentPlayed.inMilliseconds,
    'completion_percentage': s.completionPercentage,
    'session_status': s.status.name,
    'completion_reason': s.completionReason?.code,
    'playback_speed_summary': s.speed.toJsonString(),
    'coverage_intervals': CoverageMap(s.intervals).toJsonString(),
    'integrity_flags': jsonEncode(s.integrityFlags.toList()..sort()),
    'last_position_ms': s.position.inMilliseconds,
    'reached_end': s.reachedEnd ? 1 : 0,
    'created_at': s.createdAt.millisecondsSinceEpoch,
    'updated_at': s.updatedAt.millisecondsSinceEpoch,
    'policy_version': s.policyVersion,
  };

  ListeningSession _fromRow(Map<String, Object?> row) {
    DateTime utc(Object? ms) =>
        DateTime.fromMillisecondsSinceEpoch((ms! as num).toInt(), isUtc: true);
    Duration ms(Object? v) => Duration(milliseconds: (v as num?)?.toInt() ?? 0);
    Set<String> flags() {
      final text = row['integrity_flags'] as String?;
      if (text == null || text.isEmpty) return const {};
      try {
        return {for (final f in jsonDecode(text) as List<dynamic>) '$f'};
      } catch (_) {
        return const {};
      }
    }

    return ListeningSession(
      id: row['session_id']! as String,
      trackId: row['track_id'] as String?,
      trackTitle: row['track_title']! as String,
      trackArtist: row['track_artist'] as String?,
      trackAlbum: row['track_album'] as String?,
      startedAt: utc(row['started_at_utc']),
      endedAt: row['ended_at_utc'] == null ? null : utc(row['ended_at_utc']),
      elapsed: ms(row['elapsed_playback_ms']),
      mediaDuration: ms(row['media_duration_ms']),
      mediaContentPlayed: ms(row['media_content_played_ms']),
      uniqueContentPlayed: ms(row['unique_content_played_ms']),
      status: ListeningSessionStatus.fromName(row['session_status'] as String?),
      completionReason: CompletionReason.fromCode(
        row['completion_reason'] as String?,
      ),
      speed: SpeedSummary.fromJsonString(
        row['playback_speed_summary'] as String?,
      ),
      intervals: CoverageMap.fromJsonString(
        row['coverage_intervals'] as String?,
      ).intervals,
      integrityFlags: flags(),
      position: ms(row['last_position_ms']),
      reachedEnd: (row['reached_end'] as num?) == 1,
      createdAt: utc(row['created_at']),
      updatedAt: utc(row['updated_at']),
      policyVersion: (row['policy_version'] as num?)?.toInt() ?? 0,
    );
  }

  /// Saves an open session's progress. Never touches a finalized session.
  Future<void> saveCheckpoint(ListeningSession session) async {
    await _db.transaction((txn) async {
      final existing = await _statusOf(txn, session.id);
      if (existing == null) {
        await txn.insert('listening_sessions', _insertRow(session));
      } else if (existing.isOpen) {
        await txn.update(
          'listening_sessions',
          _toRow(session),
          where: 'session_id = ?',
          whereArgs: [session.id],
        );
      }
    });
  }

  /// Stores a session's final state and updates that day's totals. Returns
  /// false (and changes nothing) if it was already finalized.
  Future<bool> finalize(ListeningSession session) async {
    final done = await _db.transaction((txn) async {
      final existing = await _statusOf(txn, session.id);
      if (existing != null && existing.isFinal) return false;
      if (existing == null) {
        await txn.insert('listening_sessions', _insertRow(session));
      } else {
        await txn.update(
          'listening_sessions',
          _toRow(session),
          where: 'session_id = ?',
          whereArgs: [session.id],
        );
      }
      await _rebuildDay(txn, localDayOf(session.startedAt));
      return true;
    });
    if (done) _notify();
    return done;
  }

  Future<ListeningSessionStatus?> _statusOf(
    DatabaseExecutor txn,
    String id,
  ) async {
    final rows = await txn.query(
      'listening_sessions',
      columns: ['session_status'],
      where: 'session_id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return ListeningSessionStatus.fromName(
      rows.first['session_status'] as String?,
    );
  }

  /// Recomputes one day's totals from its finalized sessions.
  Future<void> _rebuildDay(DatabaseExecutor txn, String day) async {
    final rows = await txn.rawQuery(
      '''
      SELECT COALESCE(SUM(elapsed_playback_ms), 0) AS total,
        COUNT(*) AS sessions,
        SUM(CASE WHEN elapsed_playback_ms > 0 THEN 1 ELSE 0 END) AS started,
        SUM(CASE WHEN session_status = 'completed' THEN 1 ELSE 0 END) AS completed,
        COUNT(DISTINCT COALESCE(track_id, track_title)) AS unique_tracks
      FROM listening_sessions
      WHERE local_day = ? AND session_status IN $_finalStatuses
    ''',
      [day],
    );
    final r = rows.first;
    final sessions = (r['sessions'] as num?)?.toInt() ?? 0;
    await txn.delete(
      'listening_daily_stats',
      where: 'date = ?',
      whereArgs: [day],
    );
    if (sessions == 0) return;
    await txn.insert('listening_daily_stats', {
      'date': day,
      'total_playback_ms': (r['total'] as num?)?.toInt() ?? 0,
      'tracks_started': (r['started'] as num?)?.toInt() ?? 0,
      'tracks_completed': (r['completed'] as num?)?.toInt() ?? 0,
      'unique_tracks_played': (r['unique_tracks'] as num?)?.toInt() ?? 0,
      'session_count': sessions,
    });
  }

  /// Stores events; an event already stored (same id) is ignored.
  Future<void> addEvents(List<ListeningEvent> events) async {
    if (events.isEmpty) return;
    final batch = _db.batch();
    for (final e in events) {
      batch.insert('listening_events', {
        'event_id': e.id,
        'session_id': e.sessionId,
        'event_type': e.type.code,
        'timestamp_utc': e.at.millisecondsSinceEpoch,
        'elapsed_session_ms': e.elapsedInSession.inMilliseconds,
        'media_position_ms': e.mediaPosition.inMilliseconds,
        'playback_speed': e.speed,
        'processing_state': e.processingState,
        'optional_metadata': e.metadata == null ? null : jsonEncode(e.metadata),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  Future<List<ListeningEvent>> eventsFor(String sessionId) async {
    final rows = await _db.query(
      'listening_events',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'elapsed_session_ms, timestamp_utc',
    );
    return [
      for (final r in rows)
        ListeningEvent(
          id: r['event_id']! as String,
          sessionId: sessionId,
          type:
              ListeningEventType.fromCode(r['event_type'] as String?) ??
              ListeningEventType.positionCheckpoint,
          at: DateTime.fromMillisecondsSinceEpoch(
            (r['timestamp_utc']! as num).toInt(),
            isUtc: true,
          ),
          elapsedInSession: Duration(
            milliseconds: (r['elapsed_session_ms']! as num).toInt(),
          ),
          mediaPosition: Duration(
            milliseconds: (r['media_position_ms']! as num).toInt(),
          ),
          speed: (r['playback_speed'] as num?)?.toDouble() ?? 1,
          processingState: r['processing_state'] as String?,
          metadata: r['optional_metadata'] == null
              ? null
              : (jsonDecode(r['optional_metadata']! as String)
                    as Map<String, dynamic>),
        ),
    ];
  }

  /// Sessions left open by the last run (the app was closed or stopped).
  Future<List<ListeningSession>> openSessions() async {
    final rows = await _db.query(
      'listening_sessions',
      where: 'session_status IN $_openStatuses',
    );
    return rows.map(_fromRow).toList();
  }

  /// Keeps the events table small: drops old events and caps the total.
  Future<void> pruneEvents({
    required DateTime now,
    required Duration keep,
    required int maxEvents,
  }) async {
    final cutoff = now.subtract(keep).millisecondsSinceEpoch;
    await _db.delete(
      'listening_events',
      where: 'timestamp_utc < ?',
      whereArgs: [cutoff],
    );
    await _db.rawDelete(
      '''
      DELETE FROM listening_events WHERE event_id IN (
        SELECT event_id FROM listening_events
        ORDER BY timestamp_utc DESC LIMIT -1 OFFSET ?
      )
    ''',
      [maxEvents],
    );
  }

  // ------------------------------------------------------------- history

  Future<ListeningSession?> session(String id) async {
    final rows = await _db.query(
      'listening_sessions',
      where: 'session_id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : _fromRow(rows.first);
  }

  /// Finished sessions, newest first unless sorted otherwise.
  Future<List<ListeningSession>> history({
    String query = '',
    String? fromDay,
    String? toDay,
    HistoryFilter filter = HistoryFilter.all,
    HistorySort sort = HistorySort.mostRecent,
    int limit = 100,
    int offset = 0,
  }) async {
    final where = <String>['session_status IN $_finalStatuses'];
    final args = <Object?>[];
    final q = query.trim().toLowerCase();
    if (q.isNotEmpty) {
      where.add(
        "(LOWER(track_title) LIKE ? OR LOWER(COALESCE(track_artist, '')) LIKE ? "
        "OR LOWER(COALESCE(track_album, '')) LIKE ?)",
      );
      args.addAll(['%$q%', '%$q%', '%$q%']);
    }
    if (fromDay != null) {
      where.add('local_day >= ?');
      args.add(fromDay);
    }
    if (toDay != null) {
      where.add('local_day <= ?');
      args.add(toDay);
    }
    switch (filter) {
      case HistoryFilter.completed:
        where.add("session_status = 'completed'");
      case HistoryFilter.skipped:
        where.add("session_status = 'skipped'");
      case HistoryFilter.all:
        break;
    }
    final rows = await _db.query(
      'listening_sessions',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: sort == HistorySort.mostRecent
          ? 'started_at_utc DESC'
          : 'elapsed_playback_ms DESC, started_at_utc DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map(_fromRow).toList();
  }

  /// Deletes one history entry and keeps that day's totals consistent.
  Future<void> deleteSession(String id) async {
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'listening_sessions',
        columns: ['local_day'],
        where: 'session_id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) return;
      await txn.delete(
        'listening_sessions',
        where: 'session_id = ?',
        whereArgs: [id],
      );
      await _rebuildDay(txn, rows.first['local_day']! as String);
    });
    _notify();
  }

  /// Removes all listening history, events and statistics.
  Future<void> clearAll() async {
    await _db.transaction((txn) async {
      await txn.delete('listening_events');
      await txn.delete('listening_sessions');
      await txn.delete('listening_daily_stats');
    });
    _notify();
  }

  // ---------------------------------------------------------- statistics

  Future<List<DailyListeningStats>> dailyStats(
    String fromDay,
    String toDay,
  ) async {
    final rows = await _db.query(
      'listening_daily_stats',
      where: 'date >= ? AND date <= ?',
      whereArgs: [fromDay, toDay],
      orderBy: 'date',
    );
    return [
      for (final r in rows)
        DailyListeningStats(
          date: r['date']! as String,
          totalPlayback: Duration(
            milliseconds: (r['total_playback_ms']! as num).toInt(),
          ),
          tracksStarted: (r['tracks_started']! as num).toInt(),
          tracksCompleted: (r['tracks_completed']! as num).toInt(),
          uniqueTracks: (r['unique_tracks_played']! as num).toInt(),
          sessionCount: (r['session_count']! as num).toInt(),
        ),
    ];
  }

  /// Days whose total listening reached [minimum], oldest first.
  Future<List<String>> listeningDays(Duration minimum) async {
    final rows = await _db.query(
      'listening_daily_stats',
      columns: ['date'],
      where: 'total_playback_ms >= ?',
      whereArgs: [minimum.inMilliseconds],
      orderBy: 'date',
    );
    return [for (final r in rows) r['date']! as String];
  }

  String _range(String? fromDay, String? toDay, List<Object?> args) {
    final parts = ['session_status IN $_finalStatuses'];
    if (fromDay != null) {
      parts.add('local_day >= ?');
      args.add(fromDay);
    }
    if (toDay != null) {
      parts.add('local_day <= ?');
      args.add(toDay);
    }
    return parts.join(' AND ');
  }

  Future<PeriodTotals> totals({String? fromDay, String? toDay}) async {
    final args = <Object?>[];
    final where = _range(fromDay, toDay, args);
    final rows = await _db.rawQuery('''
      SELECT COALESCE(SUM(elapsed_playback_ms), 0) AS total,
        COUNT(*) AS sessions,
        SUM(CASE WHEN session_status = 'completed' THEN 1 ELSE 0 END) AS completed,
        COUNT(DISTINCT COALESCE(track_id, track_title)) AS unique_tracks
      FROM listening_sessions WHERE $where
    ''', args);
    final r = rows.first;
    return PeriodTotals(
      playback: Duration(milliseconds: (r['total'] as num?)?.toInt() ?? 0),
      sessions: (r['sessions'] as num?)?.toInt() ?? 0,
      completed: (r['completed'] as num?)?.toInt() ?? 0,
      uniqueTracks: (r['unique_tracks'] as num?)?.toInt() ?? 0,
    );
  }

  Future<List<TopListeningItem>> topTracks({
    String? fromDay,
    String? toDay,
    int limit = 5,
  }) async {
    final args = <Object?>[];
    final where = _range(fromDay, toDay, args);
    final rows = await _db.rawQuery(
      '''
      SELECT MAX(track_id) AS track_id, track_title, track_artist,
        COUNT(*) AS plays, SUM(elapsed_playback_ms) AS total
      FROM listening_sessions WHERE $where
      GROUP BY COALESCE(track_id, track_title || '|' || COALESCE(track_artist, ''))
      ORDER BY plays DESC, total DESC LIMIT ?
    ''',
      [...args, limit],
    );
    return [
      for (final r in rows)
        TopListeningItem(
          title: r['track_title']! as String,
          subtitle: r['track_artist'] as String?,
          trackId: r['track_id'] as String?,
          plays: (r['plays']! as num).toInt(),
          playback: Duration(milliseconds: (r['total']! as num).toInt()),
        ),
    ];
  }

  Future<List<TopListeningItem>> _topBy(
    String column, {
    String? fromDay,
    String? toDay,
    int limit = 5,
  }) async {
    final args = <Object?>[];
    final where = _range(fromDay, toDay, args);
    final rows = await _db.rawQuery(
      '''
      SELECT $column AS name, COUNT(*) AS plays,
        SUM(elapsed_playback_ms) AS total
      FROM listening_sessions
      WHERE $where AND $column IS NOT NULL AND $column != ''
      GROUP BY $column ORDER BY plays DESC, total DESC LIMIT ?
    ''',
      [...args, limit],
    );
    return [
      for (final r in rows)
        TopListeningItem(
          title: r['name']! as String,
          plays: (r['plays']! as num).toInt(),
          playback: Duration(milliseconds: (r['total']! as num).toInt()),
        ),
    ];
  }

  Future<List<TopListeningItem>> topArtists({
    String? fromDay,
    String? toDay,
    int limit = 5,
  }) => _topBy('track_artist', fromDay: fromDay, toDay: toDay, limit: limit);

  Future<List<TopListeningItem>> topAlbums({
    String? fromDay,
    String? toDay,
    int limit = 5,
  }) => _topBy('track_album', fromDay: fromDay, toDay: toDay, limit: limit);

  /// Listening per local hour of the day (24 values, by session start).
  Future<List<Duration>> hourlyListening({
    String? fromDay,
    String? toDay,
  }) async {
    final args = <Object?>[];
    final where = _range(fromDay, toDay, args);
    final rows = await _db.rawQuery('''
      SELECT local_hour AS hour, SUM(elapsed_playback_ms) AS total
      FROM listening_sessions WHERE $where GROUP BY local_hour
    ''', args);
    final hours = List<Duration>.filled(24, Duration.zero);
    for (final r in rows) {
      final h = (r['hour']! as num).toInt();
      if (h >= 0 && h < 24) {
        hours[h] = Duration(milliseconds: (r['total']! as num).toInt());
      }
    }
    return hours;
  }
}
