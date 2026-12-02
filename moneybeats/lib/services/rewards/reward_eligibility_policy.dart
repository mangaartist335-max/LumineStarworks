// Future reward eligibility: checks a listening session against a funded
// campaign's rules. Locally this is only ever a preview. It never creates a
// balance; a trusted backend makes the real decision.

import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/models/rewards.dart';
import 'package:moneybeats/services/listening/playback_validation_service.dart';

/// Context a campaign check may need beyond the session itself.
class RewardCheckContext {
  const RewardCheckContext({
    required this.now,
    this.qualifyingListensToday = 0,
    this.isReplay = false,
    this.feedbackGiven = false,
  });

  final DateTime now;
  final int qualifyingListensToday;
  final bool isReplay;
  final bool feedbackGiven;
}

/// Decides whether a session would qualify for a campaign.
abstract class RewardEligibilityPolicy {
  RewardPolicyVersion get version;

  RewardEligibilityResult evaluate(
    ListeningSession session, {
    RewardCampaignReference? campaign,
    required RewardCheckContext context,
  });
}

/// The on-device preview of a campaign's rules. Useful for showing people
/// how a future campaign would work, and for tests; never authoritative.
class LocalRewardEligibilityPolicy implements RewardEligibilityPolicy {
  const LocalRewardEligibilityPolicy({
    this.validation = const PlaybackValidationService(),
  });

  final PlaybackValidationService validation;

  @override
  RewardPolicyVersion get version => RewardPolicyVersion.none;

  /// Integrity findings that would stop a reward (ordinary listening
  /// statistics ignore these).
  static const _blocking = {
    IntegrityFlag.elapsedMismatch,
    IntegrityFlag.seekToEnd,
    IntegrityFlag.invalidDuration,
    IntegrityFlag.clockAdjusted,
    IntegrityFlag.recovered,
    IntegrityFlag.repeatedFinalization,
    IntegrityFlag.duplicateCompletionEvent,
  };

  @override
  RewardEligibilityResult evaluate(
    ListeningSession session, {
    RewardCampaignReference? campaign,
    required RewardCheckContext context,
  }) {
    final reasons = <RewardValidationReason>{
      RewardValidationReason.serverValidationRequired,
    };
    if (campaign == null) {
      reasons.add(RewardValidationReason.noFundedCampaign);
      return RewardEligibilityResult(reasons: reasons, policyVersion: version);
    }
    if (!campaign.funded) reasons.add(RewardValidationReason.campaignNotFunded);

    final expires = campaign.expiresAt;
    if (expires != null && !context.now.isBefore(expires)) {
      reasons.add(RewardValidationReason.campaignExpired);
    }
    if (campaign.budget < campaign.reward) {
      reasons.add(RewardValidationReason.budgetExhausted);
    }
    final eligible = campaign.eligibleTrackIds;
    if (eligible != null && !eligible.contains(session.trackId)) {
      reasons.add(RewardValidationReason.trackNotEligible);
    }
    if (session.elapsed < campaign.requiredListening) {
      reasons.add(RewardValidationReason.listeningTooShort);
    }
    if (session.completion < campaign.requiredCompletion) {
      reasons.add(RewardValidationReason.completionTooLow);
    }
    if (session.speed.min < campaign.minimumSpeed - 0.001) {
      reasons.add(RewardValidationReason.speedTooLow);
    }
    if (session.speed.max > campaign.maximumSpeed + 0.001) {
      reasons.add(RewardValidationReason.speedTooHigh);
    }
    if (context.isReplay && !campaign.replaysEligible) {
      reasons.add(RewardValidationReason.replayNotEligible);
    }
    if (context.qualifyingListensToday >= campaign.dailyLimit) {
      reasons.add(RewardValidationReason.dailyLimitReached);
    }
    if (campaign.requiresFeedback && !context.feedbackGiven) {
      reasons.add(RewardValidationReason.feedbackRequired);
    }
    if (validation.validate(session).any(_blocking.contains)) {
      reasons.add(RewardValidationReason.integrityCheckFailed);
    }

    const informational = {RewardValidationReason.serverValidationRequired};
    if (reasons.difference(informational).isEmpty) {
      reasons.add(RewardValidationReason.meetsCampaignRules);
    }
    return RewardEligibilityResult(
      reasons: reasons,
      policyVersion: campaign.policyVersion,
      campaign: campaign,
    );
  }
}
