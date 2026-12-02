import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/features/account/account_widgets.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/navigation.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/features/earn/earn_providers.dart';
import 'package:moneybeats/models/rewards.dart';
import 'package:moneybeats/services/commercial/campaign_services.dart';

/// Reserved for the future rewards system. Every figure is zero: no
/// earnings are calculated, simulated or connected to any bank.
class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final balances = ref.watch(walletBalancesProvider);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            AppSpacing.lg,
            AppSpacing.gutter,
            AppSpacing.xxl,
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Wallet', style: theme.textTheme.headlineSmall),
                ),
                IconButton(
                  tooltip: 'Your profile',
                  onPressed: () => AppNav.openProfile(context, ref),
                  icon: const AccountAvatar(size: 30),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),
            Container(
              padding: const EdgeInsets.all(AppSpacing.xl),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF2A2414), AppColors.surface],
                ),
                border: Border.all(
                  color: AppColors.rewardsGold.withValues(alpha: 0.35),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.account_balance_wallet_rounded,
                        color: AppColors.rewardsGold,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        'Balance',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: AppColors.rewardsGold,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Semantics(
                    label: 'Balance: zero dollars',
                    child: Text(
                      balances.available.format(),
                      key: const Key('wallet-balance'),
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontSize: 44,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.rewardsGold.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Text(
                      'Rewards coming soon',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: AppColors.rewardsGold,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: _SmallBalance(
                    label: 'Pending balance',
                    amount: balances.pending,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: _SmallBalance(
                    label: 'Lifetime paid rewards',
                    amount: balances.lifetimePaid,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              onPressed: () => AppNav.openActivity(context, ref),
              icon: const Icon(Icons.bar_chart_rounded),
              label: const Text('See your listening activity'),
            ),
            const SizedBox(height: AppSpacing.xl),
            const _EarnCard(),
            const SizedBox(height: AppSpacing.xl),
            Text(
              'Something nice is on the way',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              "Rewards aren't active yet. We're building a way for MoneyBeats "
              'to reward you for the music you love, funded by our partners. '
              "Until it launches, listening doesn't change these numbers and "
              "there's nothing to set up, so just keep enjoying your music.",
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
            ),
            const SizedBox(height: AppSpacing.xl),
            const _Upcoming(
              icon: Icons.headphones_rounded,
              title: 'Listening rewards',
              message: 'Earn rewards simply by listening to your music.',
            ),
            const _Upcoming(
              icon: Icons.insights_rounded,
              title: 'Clear activity history',
              message:
                  "See exactly how your rewards add up, in plain language.",
            ),
            const _Upcoming(
              icon: Icons.savings_rounded,
              title: 'Easy withdrawals',
              message: 'Move your balance out whenever you like.',
            ),
          ],
        ),
      ),
    );
  }
}

/// Funded campaigns live on the Earn tab. Their reward commitments are
/// shown here for reference only: they aren't part of the balance above and
/// can't be withdrawn until the wallet opens.
class _EarnCard extends ConsumerWidget {
  const _EarnCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final history = ref.watch(myParticipationsProvider).value ?? const [];
    final summary = CommercialRevenueService.summarize(history);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.paid_rounded, color: AppColors.primary),
              const SizedBox(width: AppSpacing.sm),
              Text('Funded campaigns', style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            summary.count > 0
                ? [
                    if (!summary.committed.isZero)
                      'Reward commitments recorded so far: ${summary.committed.format()}.',
                    if (!summary.sandbox.isZero)
                      'Test campaigns: ${summary.sandbox.format()} recorded (test money, never real).',
                    "They aren't part of your balance and can't be withdrawn yet.",
                  ].join(' ')
                : 'Take part in reviewed, sponsor-funded campaigns on the Earn '
                      'tab. Accepted completions are recorded as reward '
                      "commitments; they aren't part of this balance and can't "
                      'be withdrawn yet.',
            style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
          ),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton.icon(
            onPressed: () => AppNav.openEarn(ref),
            icon: const Icon(Icons.arrow_forward_rounded),
            label: const Text('Open Earn'),
          ),
        ],
      ),
    );
  }
}

class _SmallBalance extends StatelessWidget {
  const _SmallBalance({required this.label, required this.amount});

  final String label;
  final Money amount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Semantics(
        container: true,
        label: '$label: ${amount.format()}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.bodySmall),
            const SizedBox(height: AppSpacing.xs),
            Text(
              amount.format(),
              style: theme.textTheme.titleLarge?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Upcoming extends StatelessWidget {
  const _Upcoming({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: AppColors.primarySoft,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppColors.primary),
          ),
          const SizedBox(width: AppSpacing.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(message, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          Text(
            'Soon',
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}
