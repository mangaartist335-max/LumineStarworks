// The Listening Intelligence Engine, driven by a fake audio engine and a
// hand-controlled monotonic clock.

import 'package:flutter_test/flutter_test.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/models/playback.dart';
import 'package:moneybeats/models/rewards.dart';
import 'package:moneybeats/models/track.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/services/listening/coverage_map.dart';
import 'package:moneybeats/services/listening/listening_activity_service.dart';
import 'package:moneybeats/services/listening/listening_statistics_service.dart';
import 'package:moneybeats/services/listening/playback_validation_service.dart';
import 'package:moneybeats/services/rewards/reward_eligibility_policy.dart';

import '../helpers/fakes.dart';
import '../helpers/test_env.dart';

class FakeMonotonicClock implements MonotonicClock {
  int ms = 0;
  @override
  int get nowMs => ms;
}

Future<void> pump() => Future<void>.delayed(Duration.zero);

const _threeMinutes = Duration(minutes: 3);

void main() {
  group('CoverageMap', () {
    test('merges overlapping, touching and out-of-order parts', () {
      final map = CoverageMap()
        ..add(10000, 20000)
        ..add(50000, 60000)
        ..add(15000, 30000) // overlaps the first
        ..add(30000, 35000) // touches it
        ..add(0, 1000);
      expect(map.intervals, [(0, 1000), (10000, 35000), (50000, 60000)]);
      expect(map.totalMs, 1000 + 25000 + 10000);
    });

    test('replaying a part adds nothing; fractions respect the length', () {
      final map = CoverageMap()..add(0, 60000);
      map.add(0, 60000);
      map.add(20000, 40000);
      expect(map.totalMs, 60000);
      expect(map.fractionOf(120000), 0.5);
      expect(map.fractionOf(0), 0);
      final restored = CoverageMap.fromJsonString(map.toJsonString());
      expect(restored.intervals, map.intervals);
    });
  });

  group('PlaybackValidationService', () {
    const v = PlaybackValidationService();
    PlaybackObservation o(int media, int mono) =>
        PlaybackObservation(mediaMs: media, monoMs: mono);

    test('steady progress counts, at any speed', () {
      final step = v.assess(o(1000, 0), o(1250, 250), speed: 1);
      expect(step.kind, ProgressKind.progressed);
      expect((step.playedFromMs, step.playedToMs), (1000, 1250));
      expect(step.elapsedCreditMs, 250);
      final fast = v.assess(o(1000, 0), o(1500, 250), speed: 2);
      expect(fast.kind, ProgressKind.progressed);
      expect(fast.playedMs, 500);
      expect(fast.elapsedCreditMs, 250, reason: 'real time stays real time');
    });

    test('jumps are not counted as played content', () {
      final forward = v.assess(o(1000, 0), o(90000, 250), speed: 1);
      expect(forward.kind, ProgressKind.jumpedForward);
      expect(forward.playedMs, 0);
      expect(forward.flag, IntegrityFlag.positionDiscontinuity);
      final back = v.assess(o(90000, 0), o(1000, 250), speed: 1);
      expect(back.kind, ProgressKind.jumpedBack);
      expect(back.playedMs, 0);
    });

    test('long unobserved gaps are only trusted when the engine agrees', () {
      final trusted = v.assess(o(0, 0), o(60000, 60000), speed: 1);
      expect(trusted.kind, ProgressKind.progressed);
      expect(trusted.elapsedCreditMs, 60000);
      final doubtful = v.assess(o(0, 0), o(10000, 60000), speed: 1);
      expect(doubtful.kind, ProgressKind.unverifiedGap);
      expect(doubtful.elapsedCreditMs, 0);
      expect(doubtful.flag, IntegrityFlag.observationGap);
    });

    test('clock adjustments are spotted', () {
      expect(v.clockAdjusted(wallDeltaMs: 7200000, monoDeltaMs: 15000), isTrue);
      expect(v.clockAdjusted(wallDeltaMs: 15200, monoDeltaMs: 15000), isFalse);
    });
  });

  group('ListeningActivityService', () {
    late TestEnv env;
    late FakeAudioPlayerService player;
    late FakeMonotonicClock clock;
    late DateTime wall;
    late ListeningActivityService service;
    late Track a;
    late Track b;

    ListeningActivityService create() => ListeningActivityService(
      player: player,
      tracks: env.tracks,
      sessions: env.listening,
      settings: env.settings,
      monotonic: clock,
      wallClock: () => wall,
    );

    setUp(() async {
      env = await TestEnv.create();
      player = FakeAudioPlayerService();
      clock = FakeMonotonicClock();
      wall = DateTime(2026, 6, 1, 12);
      a = makeTrack(
        'a',
        title: 'Alpha',
        artist: 'Ari',
        duration: _threeMinutes,
      );
      b = makeTrack('b', title: 'Beta', artist: 'Bo', duration: _threeMinutes);
      await env.tracks.insert(a);
      await env.tracks.insert(b);
      service = create();
      await service.start();
    });

    tearDown(() async {
      await service.dispose();
      await player.dispose();
      await env.dispose();
    });

    int pos = 0;

    /// Plays for [ms] of real time at the player's speed, in 250 ms steps.
    Future<void> playFor(int ms) async {
      for (var t = 0; t < ms; t += 250) {
        clock.ms += 250;
        wall = wall.add(const Duration(milliseconds: 250));
        pos = (pos + (250 * player.speed).round()).clamp(
          0,
          _threeMinutes.inMilliseconds,
        );
        player.emitPosition(
          Duration(milliseconds: pos),
          duration: _threeMinutes,
        );
        await pump();
      }
    }

    Future<void> start(List<Track> tracks) async {
      pos = 0;
      player.emitPosition(Duration.zero, duration: _threeMinutes);
      await player.playTracks(tracks);
      await pump();
    }

    Future<List<ListeningSession>> stored() async {
      await service.flush();
      return env.listening.history(sort: HistorySort.mostRecent);
    }

    test('a full listen is one completed session with both clocks', () async {
      await start([a]);
      await playFor(180000);
      await player.pause();
      await pump();
      service = await _restart(service, create);

      final s = (await stored()).single;
      expect(s.status, ListeningSessionStatus.completed);
      expect(s.completionReason, CompletionReason.thresholdMet);
      expect(s.elapsed.inSeconds, closeTo(180, 1));
      expect(s.uniqueContentPlayed.inSeconds, closeTo(180, 1));
      expect(s.completionPercentage, greaterThan(99));
      expect((await env.tracks.getById('a'))!.playCount, 1);
      final day = localDayOf(s.startedAt);
      final daily = (await env.listening.dailyStats(day, day)).single;
      expect(daily.tracksCompleted, 1);
      expect(daily.totalPlayback.inSeconds, closeTo(180, 1));
    });

    test('paused time is never counted', () async {
      await start([a]);
      await playFor(30000);
      await player.pause();
      await pump();
      clock.ms += 300000; // five minutes paused
      wall = wall.add(const Duration(minutes: 5));
      await player.play();
      await pump();
      await playFor(30000);
      await player.skipToQueueIndex(0); // same index, no change
      await player.playTracks([b]);
      await pump();

      final s = (await stored()).single;
      expect(s.trackId, 'a');
      expect(s.elapsed.inSeconds, closeTo(60, 1));
      expect(s.status, ListeningSessionStatus.skipped);
      expect(s.completionReason, CompletionReason.skipped);
      expect(service.state.current?.trackId, 'b');
    });

    test(
      'seeking forward skips content; ending early is not completion',
      () async {
        await start([a]);
        await playFor(20000);
        await player.seek(const Duration(seconds: 150));
        player.emitLifecycle(PlaybackLifecycleType.seeked);
        pos = 150000;
        await pump();
        await playFor(31000); // to the end
        player.emitStatus(
          const PlaybackStatus(playing: true, phase: PlaybackPhase.completed),
        );
        await pump();

        final s = (await stored()).single;
        expect(s.uniqueContentPlayed.inSeconds, closeTo(50, 1));
        expect(s.reachedEnd, isTrue);
        expect(s.status, ListeningSessionStatus.skipped);
        expect(s.completionReason, CompletionReason.reachedEndBelowThreshold);
        expect(s.integrityFlags, contains(IntegrityFlag.seekToEnd));
        expect(
          s.integrityFlags,
          isNot(contains(IntegrityFlag.positionDiscontinuity)),
          reason: 'an announced seek is ordinary use',
        );
      },
    );

    test('replaying a section adds time but not unique coverage', () async {
      await start([a]);
      await playFor(60000);
      await player.seek(Duration.zero);
      pos = 0;
      await pump();
      await playFor(60000);
      await player.playTracks([b]);
      await pump();

      final s = (await stored()).single;
      expect(s.elapsed.inSeconds, closeTo(120, 1));
      expect(s.mediaContentPlayed.inSeconds, closeTo(120, 1));
      expect(s.uniqueContentPlayed.inSeconds, closeTo(60, 1));
    });

    test('2x speed: half the real time, all of the song', () async {
      await player.setSpeed(2.0);
      await start([a]);
      await playFor(90000);
      await player.playTracks([b]);
      await pump();

      final s = (await stored()).single;
      expect(s.elapsed.inSeconds, closeTo(90, 1));
      expect(s.uniqueContentPlayed.inSeconds, closeTo(180, 1));
      expect(s.status, ListeningSessionStatus.completed);
      expect(s.speed.max, 2.0);
      expect(
        const PlaybackValidationService().validate(s),
        isNot(contains(IntegrityFlag.elapsedMismatch)),
      );
    });

    test('repeat one: each loop is its own session', () async {
      await start([a]);
      await playFor(180000);
      pos = 0; // the song starts again
      await playFor(10000);
      expect(service.state.current?.trackId, 'a');
      await player.pause();
      await pump();
      await player.playTracks([b]);
      await pump();

      final sessions = await stored();
      expect(sessions, hasLength(2));
      expect(sessions.map((s) => s.status), [
        ListeningSessionStatus.skipped, // the 10 s second loop
        ListeningSessionStatus.completed,
      ]);
      final events = await env.listening.eventsFor(sessions.first.id);
      expect(
        events.map((e) => e.type),
        contains(ListeningEventType.trackReplayed),
      );
    });

    test('the queue moving on by itself after a full song', () async {
      await start([a, b]);
      await playFor(180000);
      player.emitLifecycle(PlaybackLifecycleType.trackCompleted);
      player.emitLifecycle(PlaybackLifecycleType.trackCompleted); // duplicate
      await pump();
      pos = 0;
      await player.skipToNext();
      await pump();
      await playFor(5000);

      final first = (await stored()).single;
      expect(first.trackId, 'a');
      expect(first.status, ListeningSessionStatus.completed);
      expect(
        first.integrityFlags,
        contains(IntegrityFlag.duplicateCompletionEvent),
      );
      expect(service.state.current?.trackId, 'b');
      final day = localDayOf(first.startedAt);
      expect(
        (await env.listening.dailyStats(day, day)).single.tracksCompleted,
        1,
      );
    });

    test('finalizing twice changes nothing', () async {
      await start([a]);
      await playFor(20000);
      await player.playTracks([b]);
      await pump();
      final s = (await stored()).single;
      expect(await env.listening.finalize(s), isFalse);
      final day = localDayOf(s.startedAt);
      expect((await env.listening.dailyStats(day, day)).single.sessionCount, 1);
    });

    test(
      'an unobserved gap with no matching progress is not credited',
      () async {
        await start([a]);
        await playFor(10000);
        clock.ms += 60000; // a minute with no observations...
        pos += 5000; // ...in which the song only moved 5 s
        player.emitPosition(
          Duration(milliseconds: pos),
          duration: _threeMinutes,
        );
        await pump();
        await playFor(10000);
        await player.playTracks([b]);
        await pump();

        final s = (await stored()).single;
        expect(s.elapsed.inSeconds, closeTo(20, 1));
        expect(s.integrityFlags, contains(IntegrityFlag.observationGap));
      },
    );

    test('wall-clock changes are noted; elapsed time is unaffected', () async {
      await start([a]);
      await playFor(5000);
      wall = wall.add(const Duration(hours: 2)); // someone changed the clock
      await playFor(16000); // passes a checkpoint
      await player.playTracks([b]);
      await pump();

      final s = (await stored()).single;
      expect(s.elapsed.inSeconds, closeTo(21, 1));
      expect(s.integrityFlags, contains(IntegrityFlag.clockAdjusted));
    });

    test('an interruption pauses the clock and is recorded', () async {
      await start([a]);
      await playFor(10000);
      player.emitLifecycle(PlaybackLifecycleType.interrupted);
      await pump();
      expect(service.state.current?.status, ListeningSessionStatus.interrupted);
      clock.ms += 20000;
      player.emitPosition(const Duration(seconds: 30), duration: _threeMinutes);
      await pump();
      await player.playTracks([b]);
      await pump();
      final s = (await stored()).single;
      expect(s.elapsed.inSeconds, closeTo(10, 1));
      expect(s.integrityFlags, contains(IntegrityFlag.interrupted));
    });

    test('after a crash, only the last checkpoint is kept', () async {
      await start([a]);
      await playFor(20000); // checkpoints at the start and after 15 s
      await service.flush();
      // The app is killed: no dispose. A new run recovers the session.
      final next = create();
      await next.start();
      await next.flush();
      final s = (await env.listening.history()).single;
      expect(s.completionReason, CompletionReason.recovered);
      expect(s.status, ListeningSessionStatus.finalized);
      expect(s.integrityFlags, contains(IntegrityFlag.recovered));
      expect(s.elapsed.inSeconds, closeTo(15, 1), reason: 'no unobserved time');
      await next.dispose();
      // The old instance must not complete it again.
      await player.playTracks([b]);
      await pump();
      await service.flush();
      expect((await env.listening.history()).single.id, s.id);
    });

    test('a crash right after pressing play leaves nothing behind', () async {
      await start([a]);
      await playFor(500); // saved as soon as it started, then the app died
      await service.flush();
      final crashed = service.state.current!.id;
      expect(await env.listening.session(crashed), isNotNull);
      final next = create();
      await next.start();
      await next.flush();
      expect(await env.listening.session(crashed), isNull);
      expect(await env.listening.history(), isEmpty);
      await next.dispose();
    });

    test('a brief skip is not recorded', () async {
      await start([a]);
      await playFor(1000);
      await player.playTracks([b]);
      await pump();
      expect(await stored(), isEmpty);
    });

    test(
      'with history off nothing is stored, but the live view works',
      () async {
        await service.setHistoryEnabled(false);
        await start([a]);
        await playFor(30000);
        expect(service.state.current?.elapsed.inSeconds, closeTo(30, 1));
        expect(service.state.historyEnabled, isFalse);
        await player.playTracks([b]);
        await pump();
        expect(await stored(), isEmpty);
        expect(
          await env.settings.getString(
            ListeningActivityService.historyEnabledKey,
          ),
          'false',
        );
      },
    );

    test('clearing history removes sessions and statistics', () async {
      await start([a]);
      await playFor(30000);
      await player.playTracks([b]);
      await pump();
      expect(await stored(), hasLength(1));
      await service.clearHistory();
      expect(await stored(), isEmpty);
      expect(
        await env.listening.dailyStats('2000-01-01', '2100-01-01'),
        isEmpty,
      );
    });

    test('deleting one history entry keeps the day totals right', () async {
      await start([a]);
      await playFor(30000);
      await player.playTracks([b]);
      await pump();
      await playFor(20000);
      await player.playTracks([a]);
      await pump();
      final sessions = await stored();
      expect(sessions, hasLength(2));
      final day = localDayOf(sessions.first.startedAt);
      await env.listening.deleteSession(sessions.first.id);
      final daily = (await env.listening.dailyStats(day, day)).single;
      expect(daily.sessionCount, 1);
      expect(daily.totalPlayback.inSeconds, closeTo(30, 1));
    });
  });

  group('statistics', () {
    late TestEnv env;
    late ListeningStatisticsService stats;
    final now = DateTime(2026, 6, 10, 20);

    ListeningSession session(
      String id,
      DateTime localStart, {
      required int seconds,
      String track = 'a',
      String title = 'Alpha',
      String artist = 'Ari',
      String album = 'First',
      bool completed = true,
    }) {
      final start = localStart.toUtc();
      return ListeningSession(
        id: id,
        trackId: track,
        trackTitle: title,
        trackArtist: artist,
        trackAlbum: album,
        startedAt: start,
        endedAt: start.add(Duration(seconds: seconds)),
        elapsed: Duration(seconds: seconds),
        mediaDuration: _threeMinutes,
        mediaContentPlayed: Duration(seconds: seconds),
        uniqueContentPlayed: Duration(seconds: completed ? 180 : seconds),
        status: completed
            ? ListeningSessionStatus.completed
            : ListeningSessionStatus.skipped,
        completionReason: completed
            ? CompletionReason.thresholdMet
            : CompletionReason.skipped,
        createdAt: start,
        updatedAt: start,
        policyVersion: 1,
      );
    }

    setUp(() async {
      env = await TestEnv.create();
      await env.tracks.insert(makeTrack('a', title: 'Alpha', artist: 'Ari'));
      await env.tracks.insert(makeTrack('b', title: 'Beta', artist: 'Bo'));
      stats = ListeningStatisticsService(env.listening);
      // June 7, 8, 9 and 10 (today): a four-day streak. May 1-2: two days.
      for (final (i, day) in [7, 8, 9, 10].indexed) {
        await env.listening.finalize(
          session('s$day', DateTime(2026, 6, day, 21), seconds: 180),
        );
        if (i.isEven) {
          await env.listening.finalize(
            session(
              't$day',
              DateTime(2026, 6, day, 8),
              seconds: 60,
              track: 'b',
              title: 'Beta',
              artist: 'Bo',
              album: 'Second',
              completed: false,
            ),
          );
        }
      }
      await env.listening.finalize(
        session('m1', DateTime(2026, 5, 1, 9), seconds: 600),
      );
      await env.listening.finalize(
        session('m2', DateTime(2026, 5, 2, 9), seconds: 600),
      );
    });
    tearDown(() async => env.dispose());

    test(
      'totals, top lists, hours and streaks come from stored sessions',
      () async {
        final week = await stats.load(StatsPeriod.last7Days, now: now);
        expect(week.totals.sessions, 6);
        expect(week.totals.completed, 4);
        expect(week.totals.uniqueTracks, 2);
        expect(week.totals.playback, const Duration(seconds: 4 * 180 + 2 * 60));
        expect(week.topTrack!.title, 'Alpha');
        expect(week.topArtist!.title, 'Ari');
        expect(week.topAlbum!.title, 'First');
        expect(week.favoriteHour, 21);
        expect(week.currentStreak, 4);
        expect(week.longestStreak, 4);
        expect(week.bars, hasLength(7));
        expect(week.bars.last.isCurrent, isTrue);
        expect(week.bars.last.playback, const Duration(seconds: 180));
        expect(week.lifetime, const Duration(seconds: 4 * 180 + 2 * 60 + 1200));
        expect(week.recentCompleted.first.id, 's10');
      },
    );

    test('today is compared with the usual day', () async {
      final today = await stats.load(StatsPeriod.today, now: now);
      expect(today.totals.playback, const Duration(seconds: 180));
      // Earlier listening days: 240, 180, 240 s (June) and 600, 600 (May).
      expect(today.comparisonLabel, 'your daily average');
      expect(today.changeVsUsual, isNotNull);
      expect(today.changeVsUsual!, lessThan(0));
    });

    test('the streak still counts before listening today', () {
      final days = ['2026-06-07', '2026-06-08', '2026-06-09'];
      expect(
        ListeningStatisticsService.streaksFor(days, DateTime(2026, 6, 10)),
        (3, 3),
      );
      expect(
        ListeningStatisticsService.streaksFor(days, DateTime(2026, 6, 11)),
        (0, 3),
      );
      expect(ListeningStatisticsService.streaksFor([], DateTime(2026, 6, 11)), (
        0,
        0,
      ));
    });

    test('the year chart has twelve months', () async {
      final year = await stats.load(StatsPeriod.thisYear, now: now);
      expect(year.bars, hasLength(12));
      expect(year.bars[4].playback, const Duration(seconds: 1200)); // May
      expect(year.bars[5].isCurrent, isTrue);
    });
  });

  group('reward eligibility (preview only)', () {
    const policy = LocalRewardEligibilityPolicy();
    final now = DateTime.utc(2026, 6, 1);
    final completed = ListeningSession(
      id: 's',
      trackId: 'a',
      trackTitle: 'Alpha',
      startedAt: now,
      elapsed: _threeMinutes,
      mediaDuration: _threeMinutes,
      mediaContentPlayed: _threeMinutes,
      uniqueContentPlayed: _threeMinutes,
      status: ListeningSessionStatus.completed,
      createdAt: now,
      updatedAt: now,
      policyVersion: 1,
    );
    const campaign = RewardCampaignReference(
      id: 'c1',
      name: 'Test campaign',
      reward: Money(500), // $5.00
      budget: Money(100000),
      policyVersion: RewardPolicyVersion(1),
      requiredListening: Duration(minutes: 2),
      funded: true,
    );

    test('without a funded campaign nothing qualifies', () {
      final r = policy.evaluate(
        completed,
        context: RewardCheckContext(now: now),
      );
      expect(r.reasons, contains(RewardValidationReason.noFundedCampaign));
      expect(r.meetsLocalRules, isFalse);
      expect(r.creditedLocally, const Money.zero());
    });

    test('meeting campaign rules locally still credits nothing', () {
      final r = policy.evaluate(
        completed,
        campaign: campaign,
        context: RewardCheckContext(now: now),
      );
      expect(r.meetsLocalRules, isTrue);
      expect(r.requiresServerAuthorization, isTrue);
      expect(r.creditedLocally.minorUnits, 0);
      expect(const WalletBalances().available, const Money.zero());
    });

    test('campaign rules: speed, completion, limits, expiry, budget', () {
      final fast = completed.copyWith(
        speed: const SpeedSummary(min: 1, max: 2, weightedAverage: 1.6),
      );
      final r = policy.evaluate(
        fast,
        campaign: campaign,
        context: RewardCheckContext(now: now, qualifyingListensToday: 1),
      );
      expect(
        r.reasons,
        containsAll([
          RewardValidationReason.speedTooHigh,
          RewardValidationReason.dailyLimitReached,
        ]),
      );
      final partial = completed.copyWith(
        uniqueContentPlayed: const Duration(minutes: 1),
      );
      final expired = RewardCampaignReference(
        id: 'old',
        name: 'Old',
        reward: const Money(500),
        budget: const Money(100),
        policyVersion: const RewardPolicyVersion(1),
        expiresAt: now,
        funded: true,
      );
      final r2 = policy.evaluate(
        partial,
        campaign: expired,
        context: RewardCheckContext(now: now),
      );
      expect(
        r2.reasons,
        containsAll([
          RewardValidationReason.completionTooLow,
          RewardValidationReason.campaignExpired,
          RewardValidationReason.budgetExhausted,
        ]),
      );
    });

    test('money is whole cents', () {
      expect(const Money(1050).format(), r'$10.50');
      expect((const Money(500) + const Money(250)).minorUnits, 750);
      expect(
        () => const Money(1) + const Money(1, currency: 'EUR'),
        throwsArgumentError,
      );
    });
  });
}

/// Disposes [service] (finalizing its session) and starts a fresh one.
Future<ListeningActivityService> _restart(
  ListeningActivityService service,
  ListeningActivityService Function() create,
) async {
  await service.dispose();
  final next = create();
  await next.start();
  return next;
}
