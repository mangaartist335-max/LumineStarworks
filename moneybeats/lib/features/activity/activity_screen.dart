import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/navigation.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/core/utilities/formatters.dart';
import 'package:moneybeats/features/activity/activity_providers.dart';
import 'package:moneybeats/features/activity/activity_widgets.dart';
import 'package:moneybeats/features/activity/listening_history_screen.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/services/listening/listening_statistics_service.dart';

/// Listening Activity: time listened, streaks, highlights and the live
/// session, all from playback actually stored on this device.
class ActivityScreen extends ConsumerWidget {
  const ActivityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final period = ref.watch(statsPeriodProvider);
    final statsAsync = ref.watch(listeningStatisticsProvider(period));
    final activity = ref.watch(listeningActivityProvider);
    final stats = statsAsync.value;
    final live = activity.current;
    final liveElapsed = live == null ? Duration.zero : live.elapsed;
    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.desktop;

    void openHistory() => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ListeningHistoryScreen()),
    );

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.lg,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          const Icon(
            Icons.graphic_eq_rounded,
            color: AppColors.primary,
            size: 30,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              'Listening Activity',
              style: theme.textTheme.headlineSmall,
            ),
          ),
          IconButton(
            tooltip: 'Listening history',
            onPressed: openHistory,
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: 'Choose a time period',
            onPressed: () => _pickPeriod(context, ref),
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          IconButton(
            tooltip: 'Listening privacy',
            onPressed: () => showListeningPrivacySheet(context, ref),
            icon: const Icon(Icons.more_vert_rounded),
          ),
        ],
      ),
    );

    final periods = SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        children: [
          for (final p in StatsPeriod.values)
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: ChoiceChip(
                label: Text(p.label),
                selected: p == period,
                onSelected: (_) =>
                    ref.read(statsPeriodProvider.notifier).select(p),
              ),
            ),
        ],
      ),
    );

    if (stats == null) {
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              header,
              periods,
              const Expanded(child: Center(child: CircularProgressIndicator())),
            ],
          ),
        ),
      );
    }

    // Every period ends today, so the live session belongs to all of them.
    final periodPlayback = stats.totals.playback + liveElapsed;

    final statGrid = _Grid(
      children: [
        ActivityStatCard(
          icon: Icons.music_note_outlined,
          value: '${stats.totals.completed}',
          caption: 'Songs completed',
        ),
        ActivityStatCard(
          icon: Icons.local_fire_department_outlined,
          value: stats.currentStreak == 1
              ? '1 day'
              : '${stats.currentStreak} days',
          caption: 'Listening streak',
        ),
        ActivityStatCard(
          icon: Icons.album_outlined,
          value: '${stats.totals.uniqueTracks}',
          caption: 'Unique tracks',
        ),
        ActivityStatCard(
          icon: Icons.headphones_outlined,
          value: formatHours(periodPlayback),
          caption: 'Total listening',
        ),
      ],
    );

    final totalsRow = _Grid(
      columns: 4,
      children: [
        _MiniTotal(label: 'Today', value: stats.today + liveElapsed),
        _MiniTotal(label: '7 days', value: stats.last7Days + liveElapsed),
        _MiniTotal(label: '30 days', value: stats.last30Days + liveElapsed),
        _MiniTotal(label: 'All time', value: stats.lifetime + liveElapsed),
      ],
    );

    final highlights = _Highlights(stats: stats);

    final recent = ActivityCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Recently completed',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: openHistory,
                  child: const Text('See history'),
                ),
              ],
            ),
          ),
          if (stats.recentCompleted.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Text(
                'Songs you listen to all the way through will appear here.',
                style: theme.textTheme.bodyMedium,
              ),
            )
          else
            for (final s in stats.recentCompleted) SessionTile(session: s),
        ],
      ),
    );

    final wallet = WalletSummaryCard(
      onOpen: () => ref.read(shellControllerProvider).selectTab(AppTab.wallet),
    );

    const gap = SizedBox(height: AppSpacing.lg);
    final welcome = stats.isEmpty && live == null
        ? const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.lg),
            child: _WelcomeCard(),
          )
        : const SizedBox.shrink();

    final left = <Widget>[
      welcome,
      ListeningHeroCard(stats: stats, liveElapsed: liveElapsed),
      gap,
      statGrid,
      gap,
      _SectionTitle('Current listening session'),
      const LiveSessionCard(),
      gap,
      wallet,
    ];
    final right = <Widget>[
      _SectionTitle('Listening time'),
      totalsRow,
      gap,
      highlights,
      gap,
      recent,
    ];

    const padding = EdgeInsets.fromLTRB(
      AppSpacing.gutter,
      AppSpacing.sm,
      AppSpacing.gutter,
      AppSpacing.xxl,
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            periods,
            Expanded(
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: ListView(padding: padding, children: left),
                        ),
                        Expanded(
                          child: ListView(padding: padding, children: right),
                        ),
                      ],
                    )
                  : ListView(
                      padding: padding,
                      children: [...left, gap, ...right],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _pickPeriod(BuildContext context, WidgetRef ref) async {
    final current = ref.read(statsPeriodProvider);
    final picked = await showModalBottomSheet<StatsPeriod>(
      context: context,
      useRootNavigator: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(title: Text('Show listening for')),
            for (final p in StatsPeriod.values)
              ListTile(
                leading: Icon(
                  p == current
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: p == current ? AppColors.primary : null,
                ),
                title: Text(p.label),
                onTap: () => Navigator.of(context).pop(p),
              ),
          ],
        ),
      ),
    );
    if (picked != null) ref.read(statsPeriodProvider.notifier).select(picked);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md, top: AppSpacing.xs),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}

/// Equal-width cards in rows.
class _Grid extends StatelessWidget {
  const _Grid({required this.children, this.columns = 2});

  final List<Widget> children;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      final row = children.sublist(i, (i + columns).clamp(0, children.length));
      if (rows.isNotEmpty) rows.add(const SizedBox(height: AppSpacing.md));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < row.length; j++) ...[
                if (j > 0) const SizedBox(width: AppSpacing.md),
                Expanded(child: row[j]),
              ],
            ],
          ),
        ),
      );
    }
    return Column(children: rows);
  }
}

class _MiniTotal extends StatelessWidget {
  const _MiniTotal({required this.label, required this.value});

  final String label;
  final Duration value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ActivityCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.md,
      ),
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              formatListening(value),
              style: theme.textTheme.titleMedium?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}

class _Highlights extends StatelessWidget {
  const _Highlights({required this.stats});

  final ListeningStatistics stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(IconData icon, String label, TopListeningItem? item) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Icon(icon, color: AppColors.ice, size: 20),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: theme.textTheme.labelMedium),
                  Text(
                    item == null
                        ? 'Not yet'
                        : [item.title, ?item.subtitle].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            if (item != null)
              Text(
                item.plays == 1 ? '1 play' : '${item.plays} plays',
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      );
    }

    final hour = stats.favoriteHour;
    return ActivityCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Highlights', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          row(Icons.music_note_rounded, 'Most played song', stats.topTrack),
          row(
            Icons.mic_external_on_rounded,
            'Most played artist',
            stats.topArtist,
          ),
          row(Icons.album_rounded, 'Most played album', stats.topAlbum),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Divider(height: 1),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  hour == null
                      ? 'Favourite listening hours'
                      : 'You listen most around ${formatHour(hour)}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                'Longest streak: ${stats.longestStreak} '
                '${stats.longestStreak == 1 ? 'day' : 'days'}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          HourlyListeningChart(hours: stats.hourly),
        ],
      ),
    );
  }
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ActivityCard(
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(colors: AppColors.brandGradient),
            ),
            child: const Icon(Icons.auto_graph_rounded, color: Colors.white),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Your listening story starts here',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Play some music and MoneyBeats keeps track of your '
                  'listening time, favourite songs and streaks, right on '
                  'this device.',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// History collection and clearing, with a plain explanation.
Future<void> showListeningPrivacySheet(BuildContext context, WidgetRef ref) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (context) => const _PrivacySheet(),
  );
}

class _PrivacySheet extends ConsumerWidget {
  const _PrivacySheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final enabled = ref.watch(listeningActivityProvider).historyEnabled;
    final service = ref.read(listeningActivityServiceProvider);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Your listening data', style: theme.textTheme.titleLarge),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'MoneyBeats measures playback: how long the audio actually '
              'played and how much of each song. It stays on this device '
              "and is never uploaded. It can't tell whether you're paying "
              'attention, and it never uses the microphone or camera.',
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
            const SizedBox(height: AppSpacing.md),
            SwitchListTile(
              key: const Key('history-switch'),
              contentPadding: EdgeInsets.zero,
              value: enabled,
              onChanged: service.setHistoryEnabled,
              title: const Text('Save listening history'),
              subtitle: const Text(
                'When off, new listening isn\'t recorded. "Recently played" '
                'on Home still updates.',
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Clear listening history'),
              subtitle: const Text('Removes all sessions and statistics.'),
              onTap: () async {
                final ok = await confirmClearHistory(context);
                if (ok && context.mounted) {
                  await service.clearHistory();
                  if (context.mounted) Navigator.of(context).pop();
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> confirmClearHistory(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    useRootNavigator: true,
    builder: (context) => AlertDialog(
      title: const Text('Clear listening history?'),
      content: const Text(
        'All listening sessions and statistics on this device will be '
        'removed. Your music and playlists stay as they are.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Keep it'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Clear'),
        ),
      ],
    ),
  );
  return result ?? false;
}
