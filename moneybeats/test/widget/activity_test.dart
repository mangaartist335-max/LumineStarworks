import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/features/activity/activity_screen.dart';
import 'package:moneybeats/features/activity/listening_history_screen.dart';
import 'package:moneybeats/main.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/models/track.dart';
import 'package:moneybeats/services/listening/listening_activity_service.dart';

import '../helpers/fakes.dart';
import '../helpers/test_env.dart';

class _Clock implements MonotonicClock {
  int ms = 0;
  @override
  int get nowMs => ms;
}

class _App {
  _App(this.env, this.audio, this.clock);
  final TestEnv env;
  final FakeAudioPlayerService audio;
  final _Clock clock;
}

const _len = Duration(minutes: 3);

ListeningSession _session(
  String id,
  Track track,
  DateTime start, {
  required int seconds,
  bool completed = true,
}) => ListeningSession(
  id: id,
  trackId: track.id,
  trackTitle: track.title,
  trackArtist: track.artist,
  trackAlbum: track.album,
  startedAt: start.toUtc(),
  endedAt: start.toUtc().add(Duration(seconds: seconds)),
  elapsed: Duration(seconds: seconds),
  mediaDuration: _len,
  mediaContentPlayed: Duration(seconds: seconds),
  uniqueContentPlayed: Duration(seconds: completed ? 180 : seconds),
  status: completed
      ? ListeningSessionStatus.completed
      : ListeningSessionStatus.skipped,
  completionReason: completed
      ? CompletionReason.thresholdMet
      : CompletionReason.skipped,
  createdAt: start.toUtc(),
  updatedAt: start.toUtc(),
  policyVersion: 1,
);

final _alpha = makeTrack(
  'a',
  title: 'Alpha Song',
  artist: 'Ari',
  duration: _len,
);
final _beta = makeTrack('b', title: 'Beta Song', artist: 'Bo', duration: _len);

Future<_App> _open(
  WidgetTester tester, {
  List<ListeningSession> sessions = const [],
  Size size = const Size(420, 3000),
}) async {
  final env = (await tester.runAsync(() async {
    final env = await TestEnv.create(noIsolate: true);
    await env.tracks.insert(_alpha);
    await env.tracks.insert(_beta);
    for (final s in sessions) {
      await env.listening.finalize(s);
    }
    return env;
  }))!;
  addTearDown(() async => tester.runAsync(env.dispose));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final audio = FakeAudioPlayerService();
  final clock = _Clock();
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(env.database),
        storageServiceProvider.overrideWithValue(env.storage),
        audioPlayerServiceProvider.overrideWithValue(audio),
        audioFilePickerProvider.overrideWithValue(FakeAudioFilePicker()),
        listeningActivityServiceProvider.overrideWith((ref) {
          final service = ListeningActivityService(
            player: audio,
            tracks: env.tracks,
            sessions: env.listening,
            settings: env.settings,
            monotonic: clock,
          );
          service.start();
          ref.onDispose(service.dispose);
          return service;
        }),
      ],
      child: const MoneyBeatsApp(),
    ),
  );
  await _settle(tester);
  await tester.tap(find.text('Activity'));
  await _settle(tester);
  expect(find.byType(ActivityScreen), findsOneWidget);
  return _App(env, audio, clock);
}

Future<void> _settle(WidgetTester tester, [int frames = 6]) async {
  for (var i = 0; i < frames; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void activityTest(
  String description,
  Future<void> Function(WidgetTester) body,
) {
  testWidgets(description, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, 5);
  });
}

void main() {
  activityTest('a new listener gets a friendly empty dashboard', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('Listening Activity'), findsOneWidget);
    expect(find.text('Your listening story starts here'), findsOneWidget);
    expect(find.text("TODAY'S LISTENING"), findsOneWidget);
    expect(
      find.textContaining('Play a song and your listening session'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('activity-wallet-balance')), findsOneWidget);
    expect(find.text(r'$0.00'), findsOneWidget);
    expect(find.text('Rewards coming soon'), findsOneWidget);
    // The phone bar from the design.
    for (final tab in ['Home', 'Library', 'Studio', 'Activity', 'Wallet']) {
      expect(find.text(tab), findsWidgets, reason: tab);
    }
  });

  activityTest('statistics come from stored listening', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 0, 30);
    await _open(
      tester,
      sessions: [
        _session('t1', _alpha, today, seconds: 180),
        _session(
          't2',
          _alpha,
          today.add(const Duration(minutes: 5)),
          seconds: 180,
        ),
        _session(
          't3',
          _beta,
          today.add(const Duration(minutes: 9)),
          seconds: 40,
          completed: false,
        ),
        _session(
          'y1',
          _beta,
          today.subtract(const Duration(days: 1)),
          seconds: 600,
        ),
      ],
    );
    expect(find.text('6m'), findsWidgets, reason: "today's 400 s");
    expect(find.bySemanticsLabel('Songs completed: 2'), findsOneWidget);
    expect(find.bySemanticsLabel('Unique tracks: 2'), findsOneWidget);
    expect(find.bySemanticsLabel('Listening streak: 2 days'), findsOneWidget);
    expect(find.textContaining('Alpha Song · Ari'), findsOneWidget);
    expect(find.textContaining('% below your daily average'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Last 7 days'));
    await _settle(tester);
    expect(find.text('LAST 7 DAYS'), findsOneWidget);
    expect(find.bySemanticsLabel('Unique tracks: 2'), findsOneWidget);
    expect(find.text('16m'), findsWidgets, reason: '1000 s over two days');
  });

  activityTest('history can be searched, filtered and trimmed', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 0, 30);
    final app = await _open(
      tester,
      sessions: [
        _session('h1', _alpha, today, seconds: 180),
        _session(
          'h2',
          _beta,
          today.add(const Duration(minutes: 4)),
          seconds: 30,
          completed: false,
        ),
      ],
    );
    await tester.tap(find.byTooltip('Listening history'));
    await _settle(tester);
    expect(find.byType(ListeningHistoryScreen), findsOneWidget);
    expect(find.text('Alpha Song'), findsOneWidget);
    expect(find.text('Beta Song'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'bo');
    await _settle(tester);
    expect(find.text('Beta Song'), findsOneWidget);
    expect(find.text('Alpha Song'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await _settle(tester);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Completed'));
    await _settle(tester);
    expect(find.text('Alpha Song'), findsOneWidget);
    expect(find.text('Beta Song'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await _settle(tester);

    // Tap to play it again.
    await tester.tap(find.text('Alpha Song'));
    await _settle(tester);
    expect(app.audio.calls, contains('playTracks:0:ordered'));

    // Swipe to remove one entry.
    await tester.drag(find.text('Beta Song'), const Offset(-500, 0));
    await _settle(tester, 8);
    expect(find.text('Beta Song'), findsNothing);
    final left = await tester.runAsync(() => app.env.listening.history());
    expect(left!.map((s) => s.trackTitle), ['Alpha Song']);
  });

  activityTest('the live session shows real progress and status', (
    tester,
  ) async {
    final app = await _open(tester);
    await app.audio.playTracks([_alpha]);
    await _settle(tester, 3);
    // 45 s of steady playback, observed every 250 ms.
    for (var ms = 250; ms <= 45000; ms += 250) {
      app.clock.ms = ms;
      app.audio.emitPosition(Duration(milliseconds: ms), duration: _len);
      await tester.pump(); // deliver it before the clock moves on
      if (ms % 5000 == 0) await _settle(tester, 1);
    }
    await _settle(tester, 3);
    expect(find.byKey(const Key('live-session')), findsOneWidget);
    expect(find.text('Alpha Song'), findsWidgets);
    final status = tester.widget<Text>(find.byKey(const Key('live-status')));
    expect(status.data, 'Listening active');
    final completion = tester.widget<Text>(
      find.byKey(const Key('live-completion')),
    );
    expect(completion.data, '25% completed');

    await app.audio.pause();
    await _settle(tester, 3);
    expect(
      tester.widget<Text>(find.byKey(const Key('live-status'))).data,
      'Paused',
    );
  });

  activityTest('listening history can be switched off', (tester) async {
    await _open(tester);
    await tester.tap(find.byTooltip('Listening privacy'));
    await _settle(tester);
    expect(find.textContaining('never uploaded'), findsOneWidget);
    await tester.tap(find.byKey(const Key('history-switch')));
    await _settle(tester);
    final switchTile = tester.widget<SwitchListTile>(
      find.byKey(const Key('history-switch')),
    );
    expect(switchTile.value, isFalse);
  });
}
