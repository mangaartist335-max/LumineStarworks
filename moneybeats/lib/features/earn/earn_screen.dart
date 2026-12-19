import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/navigation.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/features/account/account_controller.dart';
import 'package:moneybeats/features/account/account_widgets.dart';
import 'package:moneybeats/features/earn/campaign_screen.dart';
import 'package:moneybeats/features/earn/earn_providers.dart';
import 'package:moneybeats/features/earn/earn_widgets.dart';
import 'package:moneybeats/models/commercial.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/commercial/campaign_services.dart';

/// Funded earning opportunities. Only campaigns that are genuinely open,
/// funded and have a place left are shown.
class EarnScreen extends ConsumerWidget {
  const EarnScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final cloud = ref.watch(cloudBackendProvider);
    final account = ref.watch(accountControllerProvider);
    final category = ref.watch(earnCategoryProvider);
    final offers = ref.watch(earnOffersProvider);
    final mine = ref.watch(myParticipationsProvider);

    Future<void> refresh() async {
      ref.invalidate(earnOffersProvider);
      ref.invalidate(myParticipationsProvider);
      await ref
          .read(earnOffersProvider.future)
          .catchError((_) => <CampaignOffer>[]);
    }

    final body = <Widget>[
      Row(
        children: [
          Expanded(child: Text('Earn', style: theme.textTheme.headlineSmall)),
          IconButton(
            tooltip: 'Your profile',
            onPressed: () => AppNav.openProfile(context, ref),
            icon: const AccountAvatar(size: 30),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.xs),
      Text(
        'Funded listening opportunities from sponsors MoneyBeats has reviewed.',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: AppColors.textSecondary,
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
      SizedBox(
        height: 38,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final c in EarnCategory.values)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: ChoiceChip(
                  label: Text(c.label),
                  selected: c == category,
                  onSelected: (_) =>
                      ref.read(earnCategoryProvider.notifier).select(c),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
    ];

    if (cloud == null) {
      body.add(
        const EarnMessage(
          icon: Icons.cloud_off_rounded,
          title: 'Coming soon',
          message:
              "Earning opportunities need a MoneyBeats account, and accounts "
              "aren't set up in this version yet. Your music works exactly as "
              'usual.',
        ),
      );
    } else if (!account.isSignedIn) {
      body.add(
        EarnMessage(
          icon: Icons.lock_open_rounded,
          title: 'Sign in to see funded campaigns',
          message:
              'Campaigns are funded by sponsors and need an account so your '
              'place can be reserved and your completion recorded.',
          actionLabel: 'Sign in or create an account',
          onAction: () => AppNav.openProfile(context, ref),
        ),
      );
    } else if (category == EarnCategory.optionalCommercial) {
      body.add(
        EarnMessage(
          icon: Icons.handshake_rounded,
          title: 'Optional activities',
          message: ref.watch(partnerIntegrationServiceProvider).explanation,
          color: AppColors.textSecondary,
        ),
      );
    } else {
      body.add(
        offers.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.xl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => EarnMessage(
            icon: Icons.wifi_off_rounded,
            title: "Couldn't load campaigns",
            message: error is CloudFailure
                ? error.message
                : error is CampaignFailure
                ? error.message
                : 'Please check your connection and try again.',
            actionLabel: 'Try again',
            onAction: refresh,
          ),
          data: (list) {
            final shown = CampaignService.filter(list, category);
            if (shown.isEmpty) {
              return const EarnMessage(
                icon: Icons.music_note_rounded,
                title: 'No funded opportunities right now',
                message:
                    'When a sponsor funds a campaign, it appears here. Until '
                    'then, keep enjoying your music.',
              );
            }
            return Column(
              children: [
                for (final offer in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: OfferCard(offer: offer),
                  ),
              ],
            );
          },
        ),
      );
      body.add(const SizedBox(height: AppSpacing.md));
      body.add(const CommitmentNote(compact: true));
      final history = mine.value ?? const <CampaignParticipation>[];
      if (history.isNotEmpty) {
        final summary = CommercialRevenueService.summarize(history);
        body.addAll([
          const SizedBox(height: AppSpacing.xl),
          Text('Your campaigns', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          if (summary.count > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                [
                  if (!summary.committed.isZero)
                    '${summary.committed.format()} in reward commitments',
                  if (!summary.sandbox.isZero)
                    '${summary.sandbox.format()} in test campaigns (not real money)',
                ].join(' · '),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          for (final p in history.take(20)) _HistoryTile(participation: p),
        ]);
      }
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.gutter,
              AppSpacing.lg,
              AppSpacing.gutter,
              AppSpacing.xxl,
            ),
            children: body,
          ),
        ),
      ),
    );
  }
}

class OfferCard extends StatelessWidget {
  const OfferCard({super.key, required this.offer});

  final CampaignOffer offer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mine = offer.myParticipation;
    return Material(
      color: AppColors.surfaceRaised,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CampaignScreen(campaignId: offer.id),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                    ),
                    child: Icon(
                      campaignIcon(offer.type),
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(offer.name, style: theme.textTheme.titleMedium),
                        const SizedBox(height: 2),
                        Text(
                          'Sponsored by ${offer.sponsorName}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    offer.reward.format(),
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: earnGreen,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                offer.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  if (offer.isSandbox) const SandboxChip(),
                  if (mine != null) ParticipationChip(status: mine.status),
                  EarnChip(
                    label: offer.type.label,
                    icon: campaignIcon(offer.type),
                  ),
                  EarnChip(
                    label: 'About ${offer.estimatedMinutes} min',
                    icon: Icons.schedule_rounded,
                  ),
                  EarnChip(
                    label: offer.slotsRemaining == 1
                        ? '1 place left'
                        : '${offer.slotsRemaining} places left',
                    icon: Icons.people_alt_rounded,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({required this.participation});

  final CampaignParticipation participation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = participation.commitment;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        campaignIcon(participation.campaignType),
        color: AppColors.textSecondary,
      ),
      title: Text(participation.campaignName),
      subtitle: Text(
        c != null && c.committed
            ? '${c.amount.format()} reward commitment'
                  '${participation.isSandbox ? ' (test, not real money)' : ''} · not withdrawable yet'
            : participation.reasonCodes.isNotEmpty &&
                  !participation.status.isOpen &&
                  participation.status != ParticipationStatus.approved
            ? describeCampaignReason(participation.reasonCodes.last)
            : participation.sponsorName,
        style: theme.textTheme.bodySmall,
      ),
      trailing: ParticipationChip(status: participation.status),
    );
  }
}
