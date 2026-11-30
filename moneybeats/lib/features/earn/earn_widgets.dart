import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/models/commercial.dart';

const earnGreen = Color(0xFF22C55E);

IconData campaignIcon(CampaignType type) => switch (type) {
  CampaignType.sponsoredListening => Icons.headphones_rounded,
  CampaignType.artistDiscovery => Icons.auto_awesome_rounded,
  CampaignType.audioEvaluation => Icons.graphic_eq_rounded,
  CampaignType.commercialResearch => Icons.forum_rounded,
  CampaignType.partnerActivity => Icons.handshake_rounded,
};

/// A small rounded label.
class EarnChip extends StatelessWidget {
  const EarnChip({
    super.key,
    required this.label,
    this.color = AppColors.textSecondary,
    this.background,
    this.icon,
  });

  final String label;
  final Color color;
  final Color? background;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background ?? color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// "Test campaign" label for sandbox (test money) campaigns.
class SandboxChip extends StatelessWidget {
  const SandboxChip({super.key});

  @override
  Widget build(BuildContext context) => const EarnChip(
    label: 'Test campaign',
    color: AppColors.rewardsGold,
    icon: Icons.science_rounded,
  );
}

class ParticipationChip extends StatelessWidget {
  const ParticipationChip({super.key, required this.status});

  final ParticipationStatus status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      ParticipationStatus.approved => earnGreen,
      ParticipationStatus.reserved ||
      ParticipationStatus.inProgress ||
      ParticipationStatus.submitted => AppColors.ice,
      _ => AppColors.textSecondary,
    };
    return EarnChip(label: status.label, color: color);
  }
}

/// A friendly card with a message (and optional action).
class EarnMessage extends StatelessWidget {
  const EarnMessage({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.color = AppColors.primary,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
          Icon(icon, color: color),
          const SizedBox(height: AppSpacing.sm),
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          Text(
            message,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
              height: 1.45,
            ),
          ),
          if (actionLabel != null) ...[
            const SizedBox(height: AppSpacing.md),
            FilledButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

/// The honest note about what rewards are in this version.
class CommitmentNote extends StatelessWidget {
  const CommitmentNote({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.rewardsGold.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppColors.rewardsGold,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              compact
                  ? 'Accepted completions are recorded as reward commitments. '
                        "They can't be withdrawn yet."
                  : 'When a completion is accepted, its reward is recorded as '
                        "a commitment from the sponsor's funded budget. In this "
                        "version commitments can't be withdrawn and your Wallet "
                        'stays at \$0.00; withdrawals arrive in a later update.',
              style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
