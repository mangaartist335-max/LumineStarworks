// The MoneyBeats profile: who you are, your real listening numbers, sync
// status and every account setting. Works for guests too.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/navigation.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/core/utilities/formatters.dart';
import 'package:moneybeats/features/account/account_controller.dart';
import 'package:moneybeats/features/account/account_settings_screens.dart';
import 'package:moneybeats/features/account/account_widgets.dart';
import 'package:moneybeats/features/account/auth_screens.dart';
import 'package:moneybeats/features/activity/activity_providers.dart';
import 'package:moneybeats/features/activity/listening_history_screen.dart';
import 'package:moneybeats/services/listening/listening_statistics_service.dart';
import 'package:moneybeats/services/sync/cloud_sync_service.dart';
import 'package:moneybeats/widgets/app_logo.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    listenForAccountNotices(context, ref);
    final theme = Theme.of(context);
    final state = ref.watch(accountControllerProvider);
    final balances = ref.watch(walletBalancesProvider);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(accountControllerProvider.notifier).refreshProfile();
            await ref.read(cloudSyncServiceProvider)?.syncNow();
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.md,
              AppSpacing.gutter,
              AppSpacing.xxl * 3,
            ),
            children: [
              Row(
                children: [
                  if (Navigator.of(context).canPop()) const BackButton(),
                  const AppLogoMark(size: 24),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      state.isSignedIn ? 'Your profile' : 'Profile',
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Privacy and data',
                    onPressed: () => _open(context, const PrivacyDataScreen()),
                    icon: const Icon(Icons.settings_outlined),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              _IdentityCard(state: state),
              if (state.guestRecords != null) ...[
                const SizedBox(height: AppSpacing.lg),
                _GuestDataCard(state: state),
              ],
              if (state.isSignedIn) ...[
                const SizedBox(height: AppSpacing.lg),
                const _SyncCard(),
              ],
              const SizedBox(height: AppSpacing.xl),
              Text(
                state.isSignedIn ? 'Account settings' : 'Settings',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.sm),
              if (state.isSignedIn) ...[
                AccountTile(
                  icon: Icons.person_outline_rounded,
                  title: 'Personal information',
                  onTap: () => _open(context, const PersonalInfoScreen()),
                ),
                AccountTile(
                  icon: Icons.verified_user_outlined,
                  title: 'Password and security',
                  onTap: () => _open(context, const PasswordSecurityScreen()),
                ),
                AccountTile(
                  icon: Icons.phone_iphone_rounded,
                  title: 'Connected devices',
                  onTap: () => _open(context, const ConnectedDevicesScreen()),
                ),
              ],
              AccountTile(
                icon: Icons.lock_outline_rounded,
                title: 'Privacy and data',
                onTap: () => _open(context, const PrivacyDataScreen()),
              ),
              AccountTile(
                icon: Icons.history_rounded,
                title: 'Listening history',
                onTap: () => _open(context, const ListeningHistoryScreen()),
              ),
              AccountTile(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Wallet',
                onTap: () {
                  Navigator.of(context).popUntil((r) => r.isFirst);
                  ref.read(shellControllerProvider).selectTab(AppTab.wallet);
                },
              ),
              if (state.isSignedIn)
                AccountTile(
                  icon: Icons.logout_rounded,
                  title: 'Sign out',
                  onTap: () => _confirmSignOut(context, ref),
                ),
              const SizedBox(height: AppSpacing.lg),
              AccountPanel(
                child: Semantics(
                  container: true,
                  label:
                      'Available cash balance: ${balances.available.format()}. '
                      'Rewards coming soon.',
                  excludeSemantics: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Available cash balance',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        balances.available.format(),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Rewards coming soon',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.rewardsGold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static void _open(BuildContext context, Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  static Future<void> _confirmSignOut(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Your music, playlists and stats stay on this device. Sign in again '
          'any time to keep syncing.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay signed in'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(accountControllerProvider.notifier).signOut();
    }
  }
}

/// Avatar, names, email status and the real listening numbers.
class _IdentityCard extends ConsumerWidget {
  const _IdentityCard({required this.state});

  final AccountState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final stats = ref.watch(listeningStatisticsProvider(StatsPeriod.allTime));
    final profile = state.profile;

    final identity = <Widget>[
      const AccountAvatar(size: 84),
      const SizedBox(height: AppSpacing.md),
      if (state.isSignedIn) ...[
        Text(
          profile?.displayName ?? state.user?.email ?? 'MoneyBeats Listener',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (profile != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text('@${profile.username}', style: theme.textTheme.bodyMedium),
        ],
        if (state.user?.emailConfirmed ?? false) ...[
          const SizedBox(height: AppSpacing.sm),
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.verified_user_outlined,
                size: 16,
                color: AppColors.ice,
              ),
              SizedBox(width: AppSpacing.xs),
              Text('Email verified', style: TextStyle(color: AppColors.ice)),
            ],
          ),
        ],
      ] else if (state.isAvailable) ...[
        Text(
          'Listening as a guest',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Everything works without an account. Create a free one to sync '
          'your presets, playlists and stats across devices.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: AppSpacing.lg),
        AccountButton(
          label: 'Create account',
          onPressed: () => openAuthFlow(context),
        ),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          height: 48,
          child: OutlinedButton(
            onPressed: () => openAuthFlow(context, signIn: true),
            child: const Text('I already have an account'),
          ),
        ),
      ] else ...[
        Text(
          'Listening offline',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          "Accounts aren't switched on in this version of MoneyBeats yet. "
          'Your music, the Studio and your stats all work right here.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
      ],
    ];

    final s = stats.value;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF13233F), Color(0xFF111A2B)],
        ),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          ...identity,
          const SizedBox(height: AppSpacing.lg),
          const Divider(color: AppColors.outline),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              _Stat(
                value: s == null ? '–' : '${s.totals.completed}',
                label: 'Songs completed',
              ),
              _Stat(
                value: s == null ? '–' : formatHours(s.lifetime),
                label: 'Listening',
              ),
              _Stat(
                value: s == null
                    ? '–'
                    : '${s.currentStreak} ${s.currentStreak == 1 ? 'day' : 'days'}',
                label: 'Streak',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Semantics(
        container: true,
        label: '$label: $value',
        excludeSemantics: true,
        child: Column(
          children: [
            Text(
              value,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              label,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// "All records synchronized" and friends. Tap to sync now.
class _SyncCard extends ConsumerWidget {
  const _SyncCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final status = ref.watch(syncStatusProvider).value ?? const SyncStatus();
    final (icon, color) = switch (status.phase) {
      SyncPhase.idle when status.pending == 0 => (
        Icons.check_circle_outline_rounded,
        AppColors.ice,
      ),
      SyncPhase.syncing => (Icons.sync_rounded, AppColors.ice),
      SyncPhase.offline => (Icons.cloud_off_rounded, AppColors.textSecondary),
      SyncPhase.disabled => (Icons.cloud_off_rounded, AppColors.textSecondary),
      SyncPhase.error => (Icons.error_outline_rounded, AppColors.rewardsGold),
      _ => (Icons.cloud_upload_outlined, AppColors.ice),
    };
    return Material(
      color: AppColors.surfaceRaised,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => unawaited(ref.read(cloudSyncServiceProvider)?.syncNow()),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Cloud synchronization',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(status.summary, style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
              Tooltip(
                message: 'Sync now',
                child: Icon(icon, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks once what to do with records made on this device before signing in.
class _GuestDataCard extends ConsumerWidget {
  const _GuestDataCard({required this.state});

  final AccountState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final counts = state.guestRecords!;
    final parts = [
      if (counts.sessions > 0)
        '${counts.sessions} listening ${counts.sessions == 1 ? 'session' : 'sessions'}',
      if (counts.playlists > 0)
        '${counts.playlists} ${counts.playlists == 1 ? 'playlist' : 'playlists'}',
      if (counts.presets > 0)
        '${counts.presets} sound ${counts.presets == 1 ? 'preset' : 'presets'}',
    ];
    final controller = ref.read(accountControllerProvider.notifier);
    return AccountPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.devices_rounded, color: AppColors.ice),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Add this device\'s data to your account?',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Before you signed in, this device saved ${parts.join(', ')}. You '
            'can link them to this account so they sync, or keep them on '
            'this device only. Linked listening history counts for your '
            'stats only, never for rewards.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton(
                onPressed: () => controller.resolveGuestRecords(link: true),
                child: const Text('Link to my account'),
              ),
              OutlinedButton(
                onPressed: () => controller.resolveGuestRecords(link: false),
                child: const Text('Keep on this device'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
