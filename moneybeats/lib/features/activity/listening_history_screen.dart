import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/features/activity/activity_providers.dart';
import 'package:moneybeats/features/activity/activity_screen.dart';
import 'package:moneybeats/features/activity/activity_widgets.dart';
import 'package:moneybeats/features/library/library_providers.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/services/listening/listening_statistics_service.dart';
import 'package:moneybeats/widgets/common.dart';

/// Every finished listening session, searchable and filterable.
class ListeningHistoryScreen extends ConsumerStatefulWidget {
  const ListeningHistoryScreen({super.key});

  @override
  ConsumerState<ListeningHistoryScreen> createState() =>
      _ListeningHistoryScreenState();
}

class _ListeningHistoryScreenState
    extends ConsumerState<ListeningHistoryScreen> {
  late final _search = TextEditingController(
    text: ref.read(historyQueryProvider).text,
  );

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _update(HistoryQuery query) =>
      ref.read(historyQueryProvider.notifier).update(query);

  Future<void> _play(ListeningSession session) async {
    final track = ref.read(tracksByIdProvider)[session.trackId];
    if (track == null) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text("That song isn't in your library anymore."),
          ),
        );
      return;
    }
    await ref.read(audioPlayerServiceProvider).playTracks([
      track,
    ], sourceLabel: 'Listening history');
  }

  Future<void> _delete(ListeningSession session) async {
    await ref
        .read(listeningSessionRepositoryProvider)
        .deleteSession(session.id);
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Removed "${session.trackTitle}" from history')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = ref.watch(historyQueryProvider);
    final history = ref.watch(listeningHistoryProvider);

    Widget chip(String label, bool selected, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
      ),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.xs,
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Text(
                      'Listening history',
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  PopupMenuButton<HistorySort>(
                    tooltip: 'Sort history',
                    icon: const Icon(Icons.sort_rounded),
                    initialValue: query.sort,
                    onSelected: (sort) => _update(query.copyWith(sort: sort)),
                    itemBuilder: (context) => const [
                      PopupMenuItem(
                        value: HistorySort.mostRecent,
                        child: Text('Most recent'),
                      ),
                      PopupMenuItem(
                        value: HistorySort.longestListening,
                        child: Text('Longest listening'),
                      ),
                    ],
                  ),
                  IconButton(
                    tooltip: 'Clear listening history',
                    onPressed: () async {
                      if (await confirmClearHistory(context)) {
                        await ref
                            .read(listeningActivityServiceProvider)
                            .clearHistory();
                      }
                    },
                    icon: const Icon(Icons.delete_sweep_outlined),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: TextField(
                controller: _search,
                onChanged: (text) => _update(query.copyWith(text: text)),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search songs, artists or albums',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: query.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _search.clear();
                            _update(query.copyWith(text: ''));
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.gutter,
                ),
                children: [
                  chip(
                    'All',
                    query.filter == HistoryFilter.all,
                    () => _update(query.copyWith(filter: HistoryFilter.all)),
                  ),
                  chip(
                    'Completed',
                    query.filter == HistoryFilter.completed,
                    () => _update(
                      query.copyWith(filter: HistoryFilter.completed),
                    ),
                  ),
                  chip(
                    'Skipped',
                    query.filter == HistoryFilter.skipped,
                    () =>
                        _update(query.copyWith(filter: HistoryFilter.skipped)),
                  ),
                  const VerticalDivider(width: AppSpacing.lg),
                  chip(
                    'Any time',
                    query.range == null,
                    () => _update(query.copyWith(anyDate: true)),
                  ),
                  for (final p in [
                    StatsPeriod.today,
                    StatsPeriod.last7Days,
                    StatsPeriod.last30Days,
                    StatsPeriod.thisYear,
                  ])
                    chip(
                      p.label,
                      query.range == p,
                      () => _update(query.copyWith(range: p)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: history.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => const EmptyState(
                  icon: Icons.history_rounded,
                  title: "History couldn't be loaded",
                  message: 'Please try again in a moment.',
                ),
                data: (sessions) {
                  if (sessions.isEmpty) {
                    final filtered =
                        query.text.isNotEmpty ||
                        query.filter != HistoryFilter.all ||
                        query.range != null;
                    return EmptyState(
                      icon: Icons.history_rounded,
                      title: filtered
                          ? 'Nothing matches'
                          : 'No listening history yet',
                      message: filtered
                          ? 'Try another search or filter.'
                          : 'Songs you play will show up here, with how long '
                                'you listened and how much of each song.',
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      0,
                      AppSpacing.md,
                      AppSpacing.xxl,
                    ),
                    itemCount: sessions.length,
                    itemBuilder: (context, i) {
                      final s = sessions[i];
                      return Dismissible(
                        key: ValueKey(s.id),
                        direction: DismissDirection.endToStart,
                        onDismissed: (_) => _delete(s),
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: AppSpacing.xl),
                          decoration: BoxDecoration(
                            color: AppColors.danger.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(AppRadius.md),
                          ),
                          child: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.danger,
                          ),
                        ),
                        child: SessionTile(session: s, onTap: () => _play(s)),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
