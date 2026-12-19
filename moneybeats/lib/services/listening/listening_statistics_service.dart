// Listening statistics, calculated only from stored playback activity.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';

/// The time ranges the Activity screen offers.
enum StatsPeriod {
  today('Today'),
  last7Days('Last 7 days'),
  last30Days('Last 30 days'),
  thisYear('This year'),
  allTime('All time');

  const StatsPeriod(this.label);
  final String label;
}

/// One bar of the activity chart.
@immutable
class ActivityBar {
  const ActivityBar({
    required this.label,
    required this.playback,
    this.isCurrent = false,
  });

  final String label;
  final Duration playback;

  /// Today, or this month.
  final bool isCurrent;
}

/// Everything the Activity dashboard shows for one period.
@immutable
class ListeningStatistics {
  const ListeningStatistics({
    required this.period,
    required this.totals,
    required this.bars,
    required this.today,
    required this.last7Days,
    required this.last30Days,
    required this.lifetime,
    required this.hourly,
    required this.currentStreak,
    required this.longestStreak,
    required this.recentCompleted,
    this.changeVsUsual,
    this.comparisonLabel,
    this.topTrack,
    this.topArtist,
    this.topAlbum,
  });

  final StatsPeriod period;
  final PeriodTotals totals;
  final List<ActivityBar> bars;

  /// Fixed totals, whatever the selected period.
  final Duration today;
  final Duration last7Days;
  final Duration last30Days;
  final Duration lifetime;

  /// Listening per local hour (24 values) in the period.
  final List<Duration> hourly;

  /// Consecutive listening days up to today (or yesterday).
  final int currentStreak;
  final int longestStreak;
  final List<ListeningSession> recentCompleted;

  /// e.g. 0.32 for "32% above"; null when there's nothing to compare with.
  final double? changeVsUsual;

  /// e.g. "your daily average", "the 7 days before".
  final String? comparisonLabel;
  final TopListeningItem? topTrack;
  final TopListeningItem? topArtist;
  final TopListeningItem? topAlbum;

  bool get isEmpty => lifetime == Duration.zero && totals.sessions == 0;

  /// The hour (0-23) with the most listening, if any.
  int? get favoriteHour {
    var best = -1;
    var bestMs = 0;
    for (var h = 0; h < hourly.length; h++) {
      if (hourly[h].inMilliseconds > bestMs) {
        bestMs = hourly[h].inMilliseconds;
        best = h;
      }
    }
    return best < 0 ? null : best;
  }
}

class ListeningStatisticsService {
  ListeningStatisticsService(
    this._sessions, {
    this.policy = ListeningPolicy.standard,
  });

  final ListeningSessionRepository _sessions;
  final ListeningPolicy policy;

  static String dayKey(DateTime localDay) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${localDay.year}-${two(localDay.month)}-${two(localDay.day)}';
  }

  static DateTime _date(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Calendar days (safe across daylight-saving changes, unlike
  /// subtracting 24-hour durations).
  static DateTime _shift(DateTime day, int days) =>
      DateTime(day.year, day.month, day.day + days);

  /// First local day of [period] (inclusive), or null for all time.
  static DateTime? startOf(StatsPeriod period, DateTime now) {
    final today = _date(now);
    return switch (period) {
      StatsPeriod.today => today,
      StatsPeriod.last7Days => _shift(today, -6),
      StatsPeriod.last30Days => _shift(today, -29),
      StatsPeriod.thisYear => DateTime(now.year),
      StatsPeriod.allTime => null,
    };
  }

  Future<ListeningStatistics> load(StatsPeriod period, {DateTime? now}) async {
    final clock = (now ?? DateTime.now()).toLocal();
    final today = _date(clock);
    final todayKey = dayKey(today);
    final start = startOf(period, clock);
    final fromKey = start == null ? null : dayKey(start);

    final totals = await _sessions.totals(fromDay: fromKey, toDay: todayKey);
    final topTracks = await _sessions.topTracks(
      fromDay: fromKey,
      toDay: todayKey,
      limit: 1,
    );
    final topArtists = await _sessions.topArtists(
      fromDay: fromKey,
      toDay: todayKey,
      limit: 1,
    );
    final topAlbums = await _sessions.topAlbums(
      fromDay: fromKey,
      toDay: todayKey,
      limit: 1,
    );
    final hourly = await _sessions.hourlyListening(
      fromDay: fromKey,
      toDay: todayKey,
    );

    // A year of daily totals covers every chart and comparison.
    final yearAgo = _shift(today, -400);
    final daily = {
      for (final d in await _sessions.dailyStats(dayKey(yearAgo), todayKey))
        d.date: d.totalPlayback,
    };
    Duration sumDays(DateTime from, DateTime to) {
      var total = Duration.zero;
      for (var d = from; !d.isAfter(to); d = _shift(d, 1)) {
        total += daily[dayKey(d)] ?? Duration.zero;
      }
      return total;
    }

    final lifetime = (await _sessions.totals()).playback;
    final days = await _sessions.listeningDays(policy.streakMinimumPerDay);
    final streaks = streaksFor(days, today);

    final (change, label) = _comparison(period, today, daily, totals.playback);

    return ListeningStatistics(
      period: period,
      totals: totals,
      bars: _bars(period, today, daily),
      today: daily[todayKey] ?? Duration.zero,
      last7Days: sumDays(_shift(today, -6), today),
      last30Days: sumDays(_shift(today, -29), today),
      lifetime: lifetime,
      hourly: hourly,
      currentStreak: streaks.$1,
      longestStreak: streaks.$2,
      recentCompleted: await _sessions.history(
        filter: HistoryFilter.completed,
        limit: 5,
      ),
      changeVsUsual: change,
      comparisonLabel: label,
      topTrack: topTracks.firstOrNull,
      topArtist: topArtists.firstOrNull,
      topAlbum: topAlbums.firstOrNull,
    );
  }

  (double?, String?) _comparison(
    StatsPeriod period,
    DateTime today,
    Map<String, Duration> daily,
    Duration current,
  ) {
    switch (period) {
      case StatsPeriod.today:
        // Compared with the average of listening days in the last 30.
        final previous = [
          for (var i = 1; i <= 30; i++) daily[dayKey(_shift(today, -i))],
        ].nonNulls.where((d) => d > Duration.zero).toList();
        if (previous.isEmpty) return (null, null);
        final average =
            previous.fold<int>(0, (a, d) => a + d.inMilliseconds) /
            previous.length;
        return (current.inMilliseconds / average - 1, 'your daily average');
      case StatsPeriod.last7Days || StatsPeriod.last30Days:
        final length = period == StatsPeriod.last7Days ? 7 : 30;
        var before = 0;
        for (var i = length; i < length * 2; i++) {
          before += daily[dayKey(_shift(today, -i))]?.inMilliseconds ?? 0;
        }
        if (before == 0) return (null, null);
        return (current.inMilliseconds / before - 1, 'the $length days before');
      case StatsPeriod.thisYear || StatsPeriod.allTime:
        return (null, null);
    }
  }

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _months = [
    'J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D', //
  ];

  List<ActivityBar> _bars(
    StatsPeriod period,
    DateTime today,
    Map<String, Duration> daily,
  ) {
    List<ActivityBar> lastDays(int count, String Function(DateTime d) label) =>
        [
          for (var i = count - 1; i >= 0; i--)
            () {
              final d = _shift(today, -i);
              return ActivityBar(
                label: label(d),
                playback: daily[dayKey(d)] ?? Duration.zero,
                isCurrent: i == 0,
              );
            }(),
        ];

    Duration month(int year, int month) {
      var total = Duration.zero;
      final prefix = '$year-${month.toString().padLeft(2, '0')}-';
      for (final e in daily.entries) {
        if (e.key.startsWith(prefix)) total += e.value;
      }
      return total;
    }

    return switch (period) {
      StatsPeriod.today ||
      StatsPeriod.last7Days => lastDays(7, (d) => _weekdays[d.weekday - 1]),
      StatsPeriod.last30Days => lastDays(
        30,
        (d) => d.day % 5 == 0 ? '${d.day}' : '',
      ),
      StatsPeriod.thisYear => [
        for (var m = 1; m <= 12; m++)
          ActivityBar(
            label: _months[m - 1],
            playback: m > today.month ? Duration.zero : month(today.year, m),
            isCurrent: m == today.month,
          ),
      ],
      StatsPeriod.allTime => [
        for (var i = 11; i >= 0; i--)
          () {
            final d = DateTime(today.year, today.month - i);
            return ActivityBar(
              label: _months[d.month - 1],
              playback: month(d.year, d.month),
              isCurrent: i == 0,
            );
          }(),
      ],
    };
  }

  /// (current, longest) streaks from sorted `YYYY-MM-DD` listening days. The
  /// current streak still counts if today hasn't been listened to yet.
  static (int, int) streaksFor(List<String> sortedDays, DateTime today) {
    if (sortedDays.isEmpty) return (0, 0);
    final set = sortedDays.toSet();
    var longest = 0;
    var run = 0;
    DateTime? previous;
    for (final key in sortedDays) {
      final parts = key.split('-').map(int.parse).toList();
      final day = DateTime(parts[0], parts[1], parts[2]);
      if (previous != null && _shift(previous, 1) == day) {
        run++;
      } else {
        run = 1;
      }
      longest = math.max(longest, run);
      previous = day;
    }
    var current = 0;
    var cursor = _date(today);
    if (!set.contains(dayKey(cursor))) {
      cursor = _shift(cursor, -1);
    }
    while (set.contains(dayKey(cursor))) {
      current++;
      cursor = _shift(cursor, -1);
    }
    return (current, longest);
  }
}
