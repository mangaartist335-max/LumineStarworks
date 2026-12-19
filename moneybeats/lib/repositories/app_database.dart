import 'dart:async';

import 'package:sqflite/sqflite.dart';

/// Which part of the data changed. Repositories broadcast these so state
/// providers know when to reload.
enum DataChange { tracks, playlists, presets, listening }

/// Owns the SQLite connection, the schema and its migrations.
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;
  final _changes = StreamController<DataChange>.broadcast();

  /// v1: library, playlists, listening sessions, settings (Phase 1).
  /// v2: audio presets, per-track presets, media time in listening sessions.
  /// v3: listening intelligence: sessions with coverage and status, events
  ///     and daily statistics (Phase 3). Earlier sessions are carried over.
  /// v4: accounts and cloud sync (Phase 4): record ownership, the sync
  ///     queue and state, and playlist songs that aren't on this device.
  ///     Everything that already exists stays a guest record.
  static const schemaVersion = 4;

  Stream<DataChange> get changes => _changes.stream;

  void notify(DataChange change) {
    if (!_changes.isClosed) _changes.add(change);
  }

  /// Opens (and creates or migrates) the database at [path] using [factory].
  ///
  /// Pass `inMemoryDatabasePath` as [path] in tests.
  static Future<AppDatabase> open(DatabaseFactory factory, String path) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          final batch = db.batch();
          _createSchema(batch);
          _createV2(batch);
          _upgradeToV3(batch);
          _upgradeToV4(batch);
          await batch.commit(noResult: true);
        },
        onUpgrade: (db, from, to) async {
          // Additive migrations only: existing library data is never touched.
          final batch = db.batch();
          if (from < 2) {
            _createV2(batch);
            batch.execute(
              'ALTER TABLE listening_sessions ADD COLUMN media_ms INTEGER NOT NULL DEFAULT 0',
            );
          }
          if (from < 3) _upgradeToV3(batch);
          if (from < 4) _upgradeToV4(batch);
          await batch.commit(noResult: true);
        },
      ),
    );
    return AppDatabase._(db);
  }

  static void _createSchema(Batch batch) {
    batch.execute('''
      CREATE TABLE tracks (
        id TEXT PRIMARY KEY,
        file_name TEXT NOT NULL,
        original_file_name TEXT NOT NULL,
        title TEXT NOT NULL,
        artist TEXT,
        album TEXT,
        album_artist TEXT,
        genre TEXT,
        track_number INTEGER,
        year INTEGER,
        duration_ms INTEGER NOT NULL DEFAULT 0,
        artwork_file_name TEXT,
        file_size INTEGER NOT NULL DEFAULT 0,
        content_hash TEXT NOT NULL UNIQUE,
        date_added INTEGER NOT NULL,
        last_played_at INTEGER,
        play_count INTEGER NOT NULL DEFAULT 0,
        is_favorite INTEGER NOT NULL DEFAULT 0,
        favorited_at INTEGER
      )
    ''');
    batch.execute(
      'CREATE INDEX idx_tracks_last_played ON tracks(last_played_at)',
    );
    batch.execute('CREATE INDEX idx_tracks_date_added ON tracks(date_added)');

    batch.execute('''
      CREATE TABLE playlists (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE playlist_tracks (
        playlist_id TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
        track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        added_at INTEGER NOT NULL,
        PRIMARY KEY (playlist_id, track_id)
      )
    ''');
    batch.execute(
      'CREATE INDEX idx_playlist_tracks_order ON playlist_tracks(playlist_id, position)',
    );

    // One row per continuous stretch of listening. This is the foundation for
    // the future rewards system; Phase 1 only records it locally.
    batch.execute('''
      CREATE TABLE listening_sessions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        track_id TEXT NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
        started_at INTEGER NOT NULL,
        listened_ms INTEGER NOT NULL,
        completed INTEGER NOT NULL DEFAULT 0,
        media_ms INTEGER NOT NULL DEFAULT 0
      )
    ''');
    batch.execute(
      'CREATE INDEX idx_listening_started ON listening_sessions(started_at)',
    );

    batch.execute('''
      CREATE TABLE settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
  }

  /// Phase 2 tables (Audio Studio).
  static void _createV2(Batch batch) {
    // User-made sound presets. Built-in presets live in code.
    batch.execute('''
      CREATE TABLE audio_presets (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        settings TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    // A preset chosen for one specific song (built-in or custom id).
    batch.execute('''
      CREATE TABLE track_audio_presets (
        track_id TEXT PRIMARY KEY REFERENCES tracks(id) ON DELETE CASCADE,
        preset_id TEXT NOT NULL,
        assigned_at INTEGER NOT NULL
      )
    ''');
  }

  /// Phase 3: the listening intelligence tables. The Phase 1/2 sessions
  /// table is renamed, its rows copied into the new shape (marked "legacy"),
  /// then removed. Nothing about the library changes.
  static void _upgradeToV3(Batch batch) {
    batch
      ..execute('DROP INDEX IF EXISTS idx_listening_started')
      ..execute(
        'ALTER TABLE listening_sessions RENAME TO listening_sessions_v2',
      );

    // One row per playback attempt of one track. Title/artist/album are
    // copied in so history still reads well if the song is later removed.
    batch.execute('''
      CREATE TABLE listening_sessions (
        session_id TEXT PRIMARY KEY,
        track_id TEXT REFERENCES tracks(id) ON DELETE SET NULL,
        track_title TEXT NOT NULL,
        track_artist TEXT,
        track_album TEXT,
        started_at_utc INTEGER NOT NULL,
        ended_at_utc INTEGER,
        local_day TEXT NOT NULL,
        local_hour INTEGER NOT NULL,
        elapsed_playback_ms INTEGER NOT NULL DEFAULT 0,
        media_duration_ms INTEGER NOT NULL DEFAULT 0,
        media_content_played_ms INTEGER NOT NULL DEFAULT 0,
        unique_content_played_ms INTEGER NOT NULL DEFAULT 0,
        completion_percentage REAL NOT NULL DEFAULT 0,
        session_status TEXT NOT NULL,
        completion_reason TEXT,
        playback_speed_summary TEXT,
        coverage_intervals TEXT,
        integrity_flags TEXT,
        last_position_ms INTEGER NOT NULL DEFAULT 0,
        reached_end INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        policy_version INTEGER NOT NULL
      )
    ''');
    batch
      ..execute(
        'CREATE INDEX idx_sessions_day ON listening_sessions(local_day)',
      )
      ..execute(
        'CREATE INDEX idx_sessions_track ON listening_sessions(track_id)',
      )
      ..execute(
        'CREATE INDEX idx_sessions_started ON listening_sessions(started_at_utc)',
      )
      ..execute(
        'CREATE INDEX idx_sessions_status ON listening_sessions(session_status)',
      );

    // Meaningful moments only (start, pause, seek, completion...), never
    // every position update. Old events are pruned.
    batch.execute('''
      CREATE TABLE listening_events (
        event_id TEXT PRIMARY KEY,
        session_id TEXT NOT NULL
          REFERENCES listening_sessions(session_id) ON DELETE CASCADE,
        event_type TEXT NOT NULL,
        timestamp_utc INTEGER NOT NULL,
        elapsed_session_ms INTEGER NOT NULL,
        media_position_ms INTEGER NOT NULL,
        playback_speed REAL NOT NULL DEFAULT 1,
        processing_state TEXT,
        optional_metadata TEXT
      )
    ''');
    batch
      ..execute(
        'CREATE INDEX idx_events_session ON listening_events(session_id)',
      )
      ..execute(
        'CREATE INDEX idx_events_time ON listening_events(timestamp_utc)',
      );

    // Per-day totals for fast charts, rebuilt from the sessions of that day.
    batch.execute('''
      CREATE TABLE listening_daily_stats (
        date TEXT PRIMARY KEY,
        total_playback_ms INTEGER NOT NULL DEFAULT 0,
        tracks_started INTEGER NOT NULL DEFAULT 0,
        tracks_completed INTEGER NOT NULL DEFAULT 0,
        unique_tracks_played INTEGER NOT NULL DEFAULT 0,
        session_count INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // Carry the earlier sessions over. Their "unique" content is the best
    // estimate the old data allows (forward progress, capped at the length).
    batch.execute('''
      INSERT INTO listening_sessions (
        session_id, track_id, track_title, track_artist, track_album,
        started_at_utc, ended_at_utc, local_day, local_hour,
        elapsed_playback_ms, media_duration_ms, media_content_played_ms,
        unique_content_played_ms, completion_percentage, session_status,
        completion_reason, created_at, updated_at, policy_version
      )
      SELECT
        'legacy-' || s.id, s.track_id, COALESCE(t.title, 'Unknown song'),
        t.artist, t.album,
        s.started_at, s.started_at + s.listened_ms,
        strftime('%Y-%m-%d', s.started_at / 1000, 'unixepoch', 'localtime'),
        CAST(strftime('%H', s.started_at / 1000, 'unixepoch', 'localtime')
          AS INTEGER),
        s.listened_ms, COALESCE(t.duration_ms, 0), s.media_ms,
        CASE WHEN COALESCE(t.duration_ms, 0) > 0
          THEN MIN(s.media_ms, t.duration_ms) ELSE s.media_ms END,
        CASE WHEN COALESCE(t.duration_ms, 0) > 0
          THEN MIN(100.0, 100.0 * s.media_ms / t.duration_ms) ELSE 0 END,
        CASE WHEN s.completed = 1 THEN 'completed' ELSE 'finalized' END,
        'legacy', s.started_at, s.started_at + s.listened_ms, 0
      FROM listening_sessions_v2 s
      LEFT JOIN tracks t ON t.id = s.track_id
    ''');
    batch
      ..execute('DROP TABLE listening_sessions_v2')
      ..execute('''
        INSERT INTO listening_daily_stats (
          date, total_playback_ms, tracks_started, tracks_completed,
          unique_tracks_played, session_count
        )
        SELECT local_day, SUM(elapsed_playback_ms), COUNT(*),
          SUM(CASE WHEN session_status = 'completed' THEN 1 ELSE 0 END),
          COUNT(DISTINCT COALESCE(track_id, track_title)), COUNT(*)
        FROM listening_sessions
        GROUP BY local_day
      ''');
  }

  /// Phase 4: accounts and sync. Only adds columns and tables.
  static void _upgradeToV4(Batch batch) {
    // Who a record belongs to. NULL means it was made as a guest, which is
    // what every record from before Phase 4 is.
    batch
      ..execute('ALTER TABLE listening_sessions ADD COLUMN owner_user_id TEXT')
      ..execute(
        "ALTER TABLE listening_sessions ADD COLUMN origin TEXT NOT NULL DEFAULT 'guest'",
      )
      // The server's answer once uploaded: stored / duplicate / cleared.
      ..execute('ALTER TABLE listening_sessions ADD COLUMN cloud_status TEXT')
      ..execute(
        'ALTER TABLE listening_sessions ADD COLUMN cloud_submission_id TEXT',
      )
      // The server's assessment: accepted / flagged / rejected.
      ..execute(
        'ALTER TABLE listening_sessions ADD COLUMN cloud_assessment TEXT',
      )
      ..execute(
        'ALTER TABLE listening_sessions ADD COLUMN cloud_synced_at INTEGER',
      )
      ..execute(
        'CREATE INDEX idx_sessions_cloud ON listening_sessions(owner_user_id, cloud_status)',
      )
      ..execute('ALTER TABLE audio_presets ADD COLUMN owner_user_id TEXT')
      ..execute('ALTER TABLE playlists ADD COLUMN owner_user_id TEXT');

    // The cloud version each synced preset or playlist was last saved at,
    // and the local change time that version matches.
    batch.execute('''
      CREATE TABLE sync_state (
        owner_user_id TEXT NOT NULL,
        record_type TEXT NOT NULL,
        record_id TEXT NOT NULL,
        remote_version INTEGER NOT NULL,
        local_updated_at INTEGER NOT NULL,
        synced_at INTEGER NOT NULL,
        PRIMARY KEY (owner_user_id, record_type, record_id)
      )
    ''');

    // Changes waiting to reach the cloud (deletions, mostly; edits are
    // found by comparing change times). One entry per record and operation,
    // so repeated changes don't pile up.
    batch.execute('''
      CREATE TABLE sync_queue (
        op_id TEXT PRIMARY KEY,
        owner_user_id TEXT NOT NULL,
        record_type TEXT NOT NULL,
        record_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload TEXT,
        attempts INTEGER NOT NULL DEFAULT 0,
        next_attempt_at INTEGER NOT NULL,
        last_error TEXT,
        created_at INTEGER NOT NULL,
        UNIQUE (owner_user_id, record_type, record_id, operation)
      )
    ''');

    // A synced playlist's full song list from the cloud. Songs that aren't
    // on this device show as unavailable (the music itself never syncs).
    batch.execute('''
      CREATE TABLE playlist_remote_tracks (
        playlist_id TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        fingerprint TEXT NOT NULL,
        title TEXT,
        artist TEXT,
        duration_ms INTEGER,
        PRIMARY KEY (playlist_id, position)
      )
    ''');
  }

  Future<void> close() async {
    await _changes.close();
    await db.close();
  }
}
