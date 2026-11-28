// Listening activity measured on the real audio engine with a real
// stopwatch: 6-second test tones, played, sped up, skipped and looped.
//
//   flutter test integration_test/listening_test.dart -d linux
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:moneybeats/core/utilities/platform_capabilities.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/models/playback.dart';
import 'package:moneybeats/models/track.dart';
import 'package:moneybeats/repositories/app_database.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/repositories/settings_repository.dart';
import 'package:moneybeats/repositories/track_repository.dart';
import 'package:moneybeats/services/audio_service.dart';
import 'package:moneybeats/services/import_service.dart';
import 'package:moneybeats/services/listening/listening_activity_service.dart';
import 'package:moneybeats/services/storage_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _fixturesDefine = String.fromEnvironment('MB_FIXTURES');
String get _fixtures => _fixturesDefine.isNotEmpty
    ? _fixturesDefine
    : '${Directory.current.path}/test/fixtures';

Future<void> _waitFor(
  String what,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('Timed out waiting for: $what');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  late Directory tempDir;
  late AppDatabase database;
  late JustAudioPlayerService audio;
  late ListeningSessionRepository sessions;
  late ListeningActivityService listening;
  late Map<String, Track> tracks;
  final report = StringBuffer();

  setUpAll(() async {
    final session = await AudioBootstrap.initialize();
    tempDir = await Directory.systemTemp.createTemp('moneybeats_listening_');
    final storage = StorageService(tempDir);
    await storage.ensureCreated();
    if (PlatformCapabilities.usesSqfliteFfi) sqfliteFfiInit();
    database = await AppDatabase.open(
      PlatformCapabilities.usesSqfliteFfi
          ? databaseFactoryFfi
          : databaseFactory,
      storage.databasePath,
    );
    final trackRepo = TrackRepository(database, storage);
    final result = await MusicImportService(tracks: trackRepo, storage: storage)
        .importAll([
          for (final name in [
            'tone_440.mp3',
            'two_tone.mp3',
            'tone_bursts.mp3',
          ])
            FileImportSource(File('$_fixtures/$name')),
        ]);
    expect(result.failures, isEmpty, reason: result.summary);
    tracks = {for (final t in result.imported) t.title: t};

    audio = JustAudioPlayerService(session: session);
    sessions = ListeningSessionRepository(database);
    listening = ListeningActivityService(
      player: audio,
      tracks: trackRepo,
      sessions: sessions,
      settings: SettingsRepository(database),
    );
    await listening.start();
  });

  tearDownAll(() async {
    await audio.pause();
    await listening.dispose();
    await audio.dispose();
    await database.close();
    await tempDir.delete(recursive: true);
    debugPrint('LISTENING:\n$report');
  });

  /// Plays [title] on its own; returns once audio is flowing.
  Future<void> play(String title) async {
    await audio.playTracks([tracks[title]!]);
    await _waitFor('$title playing', () => audio.status.isActuallyPlaying);
  }

  /// Ends whatever is playing by switching to another song, and returns the
  /// stored session for [title].
  Future<ListeningSession> finishAndRead(String title) async {
    final other = tracks.values.firstWhere((t) => t.title != title);
    await audio.playTracks([other]);
    await audio.pause();
    await listening.flush();
    await _waitFor('$title stored', () => true);
    final all = await sessions.history(query: title);
    return all.first;
  }

  Future<void> reset() async {
    await audio.pause();
    await audio.setSpeed(1.0);
    await audio.setRepeatMode(PlayerRepeatMode.off);
    await listening.clearHistory();
  }

  String line(String label, ListeningSession s) =>
      '$label: elapsed ${(s.elapsed.inMilliseconds / 1000).toStringAsFixed(2)} s, '
      'unique ${(s.uniqueContentPlayed.inMilliseconds / 1000).toStringAsFixed(2)} s '
      'of ${(s.mediaDuration.inMilliseconds / 1000).toStringAsFixed(2)} s, '
      '${s.status.name} (${s.completionReason?.code})';

  testWidgets('a full listen at normal speed is a completed session', (
    tester,
  ) async {
    await reset();
    await play('Tone 440');
    await _waitFor(
      'Tone 440 ends',
      () => audio.status.phase == PlaybackPhase.completed,
    );
    await listening.flush();
    final s = (await sessions.history()).single;
    report.writeln(line('normal speed', s));
    expect(s.status, ListeningSessionStatus.completed);
    expect(s.elapsed.inMilliseconds, closeTo(6000, 700));
    expect(s.uniqueContentPlayed.inMilliseconds, closeTo(6000, 700));
  });

  testWidgets('2x speed: about half the real time, the whole song', (
    tester,
  ) async {
    await reset();
    await audio.setSpeed(2.0);
    await play('Two Tone');
    await _waitFor(
      'Two Tone ends',
      () => audio.status.phase == PlaybackPhase.completed,
    );
    await listening.flush();
    final s = (await sessions.history()).single;
    report.writeln(line('2x speed', s));
    expect(s.status, ListeningSessionStatus.completed);
    expect(s.elapsed.inMilliseconds, closeTo(3000, 600));
    expect(s.uniqueContentPlayed.inMilliseconds, closeTo(6000, 800));
    expect(s.speed.max, 2.0);
  });

  testWidgets(
    'seeking forward skips content; the early end is not completion',
    (tester) async {
      await reset();
      await play('Tone Bursts');
      await Future<void>.delayed(const Duration(milliseconds: 1000));
      await audio.seek(const Duration(seconds: 5));
      await _waitFor(
        'Tone Bursts ends',
        () => audio.status.phase == PlaybackPhase.completed,
      );
      await listening.flush();
      final s = (await sessions.history()).single;
      report.writeln(line('seek forward', s));
      expect(s.uniqueContentPlayed.inMilliseconds, closeTo(2000, 700));
      expect(s.status, ListeningSessionStatus.skipped);
      expect(s.completionReason, CompletionReason.reachedEndBelowThreshold);
    },
  );

  testWidgets('paused time is not counted', (tester) async {
    await reset();
    await play('Tone 440');
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    await audio.pause();
    await Future<void>.delayed(const Duration(milliseconds: 2000));
    await audio.play();
    await _waitFor('resumed', () => audio.status.isActuallyPlaying);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final s = await finishAndRead('Tone 440');
    report.writeln(line('pause excluded', s));
    expect(s.elapsed.inMilliseconds, closeTo(3000, 700));
    expect(s.status, ListeningSessionStatus.skipped);
  });

  testWidgets('repeat one: every loop is its own session', (tester) async {
    await reset();
    await audio.setRepeatMode(PlayerRepeatMode.one);
    await play('Tone 440');
    await Future<void>.delayed(const Duration(milliseconds: 8000));
    await audio.pause();
    await audio.setRepeatMode(PlayerRepeatMode.off);
    await finishAndRead('Tone 440');
    final all = await sessions.history(query: 'Tone 440');
    report.writeln(
      'repeat one: ${all.length} sessions, '
      '${all.map((s) => '${s.status.name} ${s.completionPercentage.round()}%').join(', ')}',
    );
    expect(all, hasLength(2));
    expect(all.last.status, ListeningSessionStatus.completed);
  });
}
