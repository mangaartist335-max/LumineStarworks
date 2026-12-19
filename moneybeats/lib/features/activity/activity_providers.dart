import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/services/listening/listening_statistics_service.dart';

final _activityStreamProvider = StreamProvider<ListeningActivityState>(
  (ref) => ref.watch(listeningActivityServiceProvider).stateStream,
);

/// The live listening session and history setting.
final listeningActivityProvider = Provider<ListeningActivityState>((ref) {
  return ref.watch(_activityStreamProvider).value ??
      ref.read(listeningActivityServiceProvider).state;
});

final listeningStatisticsServiceProvider = Provider<ListeningStatisticsService>(
  (ref) => ListeningStatisticsService(
    ref.watch(listeningSessionRepositoryProvider),
    policy: ref.watch(listeningPolicyProvider),
  ),
);

/// Bumps whenever stored listening data changes.
final listeningDataVersionProvider = StreamProvider<int>((ref) async* {
  var version = 0;
  yield version;
  await for (final _ in ref.watch(listeningSessionRepositoryProvider).changes) {
    yield ++version;
  }
});

class StatsPeriodNotifier extends Notifier<StatsPeriod> {
  @override
  StatsPeriod build() => StatsPeriod.today;

  void select(StatsPeriod period) => state = period;
}

final statsPeriodProvider = NotifierProvider<StatsPeriodNotifier, StatsPeriod>(
  StatsPeriodNotifier.new,
);

/// Statistics for a period, from stored sessions (the live session is added
/// by the screen so it updates every second).
final listeningStatisticsProvider =
    FutureProvider.family<ListeningStatistics, StatsPeriod>((ref, period) {
      ref.watch(listeningDataVersionProvider);
      return ref.read(listeningStatisticsServiceProvider).load(period);
    });

/// What the history screen shows.
class HistoryQuery {
  const HistoryQuery({
    this.text = '',
    this.filter = HistoryFilter.all,
    this.sort = HistorySort.mostRecent,
    this.range,
  });

  final String text;
  final HistoryFilter filter;
  final HistorySort sort;

  /// Null means any date.
  final StatsPeriod? range;

  HistoryQuery copyWith({
    String? text,
    HistoryFilter? filter,
    HistorySort? sort,
    StatsPeriod? range,
    bool anyDate = false,
  }) => HistoryQuery(
    text: text ?? this.text,
    filter: filter ?? this.filter,
    sort: sort ?? this.sort,
    range: anyDate ? null : (range ?? this.range),
  );

  @override
  bool operator ==(Object other) =>
      other is HistoryQuery &&
      other.text == text &&
      other.filter == filter &&
      other.sort == sort &&
      other.range == range;

  @override
  int get hashCode => Object.hash(text, filter, sort, range);
}

class HistoryQueryNotifier extends Notifier<HistoryQuery> {
  @override
  HistoryQuery build() => const HistoryQuery();

  void update(HistoryQuery query) => state = query;
}

final historyQueryProvider =
    NotifierProvider<HistoryQueryNotifier, HistoryQuery>(
      HistoryQueryNotifier.new,
    );

final listeningHistoryProvider = FutureProvider<List<ListeningSession>>((ref) {
  ref.watch(listeningDataVersionProvider);
  final query = ref.watch(historyQueryProvider);
  final range = query.range;
  final now = DateTime.now();
  final start = range == null
      ? null
      : ListeningStatisticsService.startOf(range, now);
  return ref
      .read(listeningSessionRepositoryProvider)
      .history(
        query: query.text,
        filter: query.filter,
        sort: query.sort,
        fromDay: start == null
            ? null
            : ListeningStatisticsService.dayKey(start),
        limit: 500,
      );
});
