import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/core/utilities/formatters.dart';
import 'package:moneybeats/features/activity/activity_providers.dart';
import 'package:moneybeats/features/library/library_providers.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/services/listening/listening_statistics_service.dart';
import 'package:moneybeats/widgets/artwork.dart';

/// A rounded dark card, matching the Studio's cards.
class ActivityCard extends StatelessWidget {
  const ActivityCard({
    super.key,
    required this.child,
    this.padding,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      padding: padding ?? const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.outline.withValues(alpha: 0.5)),
      ),
      child: child,
    );
    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: onTap,
        child: card,
      ),
    );
  }
}

/// The big blue card: total for the period, comparison and the chart.
class ListeningHeroCard extends StatelessWidget {
  const ListeningHeroCard({
    super.key,
    required this.stats,
    required this.liveElapsed,
  });

  final ListeningStatistics stats;

  /// Listening in the session still playing (not stored yet).
  final Duration liveElapsed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = stats.totals.playback + liveElapsed;
    final title = switch (stats.period) {
      StatsPeriod.today => "TODAY'S LISTENING",
      StatsPeriod.last7Days => 'LAST 7 DAYS',
      StatsPeriod.last30Days => 'LAST 30 DAYS',
      StatsPeriod.thisYear => 'THIS YEAR',
      StatsPeriod.allTime => 'ALL TIME',
    };
    final bars = [
      for (final bar in stats.bars)
        bar.isCurrent
            ? ActivityBar(
                label: bar.label,
                playback: bar.playback + liveElapsed,
                isCurrent: true,
              )
            : bar,
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.lg,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF16305F), Color(0xFF121A2C)],
        ),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              color: AppColors.ice,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            label: 'Listening time ${formatListening(total)}',
            child: Text(
              formatListening(total),
              key: const Key('activity-total'),
              style: theme.textTheme.displaySmall?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          _ComparisonLine(stats: stats, total: total),
          const SizedBox(height: AppSpacing.lg),
          SizedBox(height: 150, child: ActivityBarChart(bars: bars)),
        ],
      ),
    );
  }
}

class _ComparisonLine extends StatelessWidget {
  const _ComparisonLine({required this.stats, required this.total});

  final ListeningStatistics stats;
  final Duration total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = stats.comparisonLabel;
    final stored = stats.totals.playback.inMilliseconds;
    final change = stats.changeVsUsual;
    String text;
    IconData icon;
    if (label == null || change == null) {
      text = total == Duration.zero
          ? 'Press play and your listening shows up here'
          : 'Keep it going, every song counts';
      icon = Icons.music_note_rounded;
    } else {
      // Include the live session in the comparison too. When the period
      // had no stored listening (change == -100%), the usual amount can't
      // be recovered from it, so the stored change is used as it is.
      final denominator = 1 + change;
      final base = denominator > 0 ? stored / denominator : double.nan;
      final adjusted = base.isFinite && base > 0
          ? total.inMilliseconds / base - 1
          : change;
      final percent = adjusted.isFinite ? (adjusted * 100).round() : 0;
      if (percent.abs() < 3) {
        text = 'Right on $label';
        icon = Icons.horizontal_rule_rounded;
      } else if (percent > 0) {
        text = '$percent% above $label';
        icon = Icons.trending_up_rounded;
      } else {
        text = '${percent.abs()}% below $label';
        icon = Icons.trending_flat_rounded;
      }
    }
    return Row(
      children: [
        Icon(icon, size: 20, color: AppColors.ice),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.ice),
          ),
        ),
      ],
    );
  }
}

/// Rounded gradient bars with labels; the current day or month glows.
class ActivityBarChart extends StatelessWidget {
  const ActivityBarChart({super.key, required this.bars});

  final List<ActivityBar> bars;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final peak = bars.fold<int>(
      0,
      (m, b) => math.max(m, b.playback.inMilliseconds),
    );
    final dense = bars.length > 12;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final bar in bars)
          Expanded(
            child: Tooltip(
              message: formatListening(bar.playback),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final fraction = peak == 0
                            ? 0.0
                            : bar.playback.inMilliseconds / peak;
                        final height = math.max(
                          bar.playback > Duration.zero ? 6.0 : 3.0,
                          c.maxHeight * fraction,
                        );
                        return Align(
                          alignment: Alignment.bottomCenter,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 450),
                            curve: Curves.easeOutCubic,
                            height: height,
                            margin: EdgeInsets.symmetric(
                              horizontal: dense ? 1.5 : 7,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(
                                dense ? 3 : 8,
                              ),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: bar.isCurrent
                                    ? const [AppColors.ice, AppColors.electric]
                                    : [
                                        AppColors.primary.withValues(
                                          alpha: 0.75,
                                        ),
                                        AppColors.electric.withValues(
                                          alpha: 0.45,
                                        ),
                                      ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SizedBox(
                    height: 18,
                    child: Text(
                      bar.label,
                      maxLines: 1,
                      overflow: TextOverflow.visible,
                      softWrap: false,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: bar.isCurrent
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Icon, big value and caption.
class ActivityStatCard extends StatelessWidget {
  const ActivityStatCard({
    super.key,
    required this.icon,
    required this.value,
    required this.caption,
  });

  final IconData icon;
  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ActivityCard(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Semantics(
        container: true,
        label: '$caption: $value',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.ice, size: 24),
            const SizedBox(height: AppSpacing.md),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: theme.textTheme.headlineSmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(caption, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

/// The live session: what's playing, how far, and its status.
class LiveSessionCard extends ConsumerWidget {
  const LiveSessionCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final activity = ref.watch(listeningActivityProvider);
    final session = activity.current;
    if (session == null) {
      return ActivityCard(
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: const Icon(Icons.headphones_rounded, color: AppColors.ice),
            ),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Text(
                'Play a song and your listening session shows up here, live.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      );
    }

    final track = ref.watch(tracksByIdProvider)[session.trackId];
    final duration = session.mediaDuration;
    final position = session.position > duration && duration > Duration.zero
        ? duration
        : session.position;
    final progress = duration <= Duration.zero
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
    final label = activity.label ?? LiveSessionLabel.paused;
    final active = label == LiveSessionLabel.listening;

    return ActivityCard(
      key: const Key('live-session'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ArtworkImage(
                path: track?.artworkPath,
                seed: session.trackAlbum ?? session.trackTitle,
                size: 64,
                radius: AppRadius.md,
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      session.trackTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      session.trackArtist ?? 'Your music library',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              AnimatedOpacity(
                duration: const Duration(milliseconds: 300),
                opacity: active ? 1 : 0.35,
                child: const Icon(
                  Icons.graphic_eq_rounded,
                  color: AppColors.ice,
                  size: 28,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: progress),
              duration: const Duration(milliseconds: 260),
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 6,
                color: AppColors.primary,
                backgroundColor: AppColors.outline,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Text(
                '${formatDuration(position)} / ${formatDuration(duration)}',
                style: theme.textTheme.bodyMedium,
              ),
              const Spacer(),
              Text(
                '${session.completionPercentage.round()}% completed',
                key: const Key('live-completion'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.ice,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Divider(height: 1),
          ),
          Row(
            children: [
              Icon(
                label == LiveSessionLabel.completed
                    ? Icons.verified_rounded
                    : Icons.shield_outlined,
                color: AppColors.ice,
                size: 20,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  label.text,
                  key: const Key('live-status'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Text(
                'Played ${formatDuration(session.elapsed)}'
                '${session.speed.weightedAverage != 1 ? ' · ${session.speed.weightedAverage.toStringAsFixed(2)}×' : ''}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
          if (!activity.historyEnabled) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              "Listening history is off, so this session won't be saved.",
              style: theme.textTheme.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}

/// Listening by hour of day, as a slim 24-bar strip.
class HourlyListeningChart extends StatelessWidget {
  const HourlyListeningChart({super.key, required this.hours});

  final List<Duration> hours;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final peak = hours.fold<int>(0, (m, h) => math.max(m, h.inMilliseconds));
    return Column(
      children: [
        SizedBox(
          height: 56,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final h in hours)
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    height: peak == 0
                        ? 3
                        : math.max(3, 56 * h.inMilliseconds / peak),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      color: h.inMilliseconds == peak && peak > 0
                          ? AppColors.ice
                          : AppColors.primary.withValues(alpha: 0.55),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final label in ['12 AM', '6 AM', '12 PM', '6 PM', '11 PM'])
              Text(label, style: theme.textTheme.labelSmall),
          ],
        ),
      ],
    );
  }
}

/// "Available cash balance $0.00 · Rewards coming soon", linking to Wallet.
class WalletSummaryCard extends ConsumerWidget {
  const WalletSummaryCard({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final balances = ref.watch(walletBalancesProvider);
    return ActivityCard(
      onTap: onOpen,
      child: Row(
        children: [
          const Icon(
            Icons.account_balance_wallet_outlined,
            color: AppColors.ice,
            size: 28,
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Available cash balance',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  balances.available.format(),
                  key: const Key('activity-wallet-balance'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          Text(
            'Rewards coming soon',
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
        ],
      ),
    );
  }
}

/// A finished session in a list (recent completions, history).
class SessionTile extends ConsumerWidget {
  const SessionTile({super.key, required this.session, this.onTap});

  final ListeningSession session;
  final VoidCallback? onTap;

  static String statusText(ListeningSession s) => switch (s.status) {
    ListeningSessionStatus.completed => 'Completed',
    ListeningSessionStatus.skipped => 'Skipped',
    _ => switch (s.completionReason) {
      CompletionReason.recovered => 'Recovered',
      CompletionReason.legacy => 'Earlier listen',
      _ => 'Stopped',
    },
  };

  static String whenText(DateTime utc, DateTime now) {
    final t = utc.toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(t.year, t.month, t.day);
    final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final time =
        '$hour:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
    if (day == today) return 'Today, $time';
    if (day == DateTime(today.year, today.month, today.day - 1)) {
      return 'Yesterday, $time';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final year = t.year == now.year ? '' : ' ${t.year}';
    return '${months[t.month - 1]} ${t.day}$year, $time';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final track = ref.watch(tracksByIdProvider)[session.trackId];
    final completed = session.isCompleted;
    final speed = session.speed;
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      leading: ArtworkImage(
        path: track?.artworkPath,
        seed: session.trackAlbum ?? session.trackTitle,
        size: 48,
      ),
      title: Text(
        session.trackTitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleSmall?.copyWith(
          color: AppColors.textPrimary,
        ),
      ),
      subtitle: Text(
        [
          ?session.trackArtist,
          whenText(session.startedAt, DateTime.now()),
          'played ${formatDuration(session.elapsed)} of '
              '${formatDuration(session.mediaDuration)}',
          if (!speed.isNormal) '${speed.weightedAverage.toStringAsFixed(2)}×',
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '${session.completionPercentage.round()}%',
            style: theme.textTheme.titleSmall?.copyWith(
              color: completed ? AppColors.ice : AppColors.textSecondary,
            ),
          ),
          Text(
            statusText(session),
            style: theme.textTheme.labelSmall?.copyWith(
              color: completed ? AppColors.ice : AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// A one-line live session readout for Now Playing; opens Activity.
class LiveSessionChip extends ConsumerWidget {
  const LiveSessionChip({super.key, required this.trackId, this.onTap});

  final String trackId;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final activity = ref.watch(listeningActivityProvider);
    final session = activity.current;
    if (session == null || session.trackId != trackId) {
      return const SizedBox(height: 28);
    }
    final label = activity.label ?? LiveSessionLabel.paused;
    final live = label == LiveSessionLabel.listening;
    return SizedBox(
      height: 28,
      child: Center(
        child: Semantics(
          button: true,
          label:
              'Listening session: ${label.text}, '
              '${session.completionPercentage.round()} percent of the song',
          excludeSemantics: true,
          child: InkWell(
            key: const Key('now-playing-session'),
            borderRadius: BorderRadius.circular(100),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: 4,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: live ? AppColors.ice : AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      '${label.text} · '
                      '${session.completionPercentage.round()}% of this song',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: live ? AppColors.ice : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
