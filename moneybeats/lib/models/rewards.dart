// The shape of future listening rewards. Nothing here pays anything: real
// rewards need a funded campaign and a trusted server's approval, neither of
// which exists yet. Amounts are whole minor units (cents), never doubles.

import 'package:flutter/foundation.dart';

/// An amount of money in minor units (e.g. cents) and an ISO 4217 currency.
@immutable
class Money {
  const Money(this.minorUnits, {this.currency = 'USD'});

  const Money.zero({this.currency = 'USD'}) : minorUnits = 0;

  final int minorUnits;
  final String currency;

  bool get isZero => minorUnits == 0;

  Money operator +(Money other) {
    _sameCurrency(other);
    return Money(minorUnits + other.minorUnits, currency: currency);
  }

  Money operator -(Money other) {
    _sameCurrency(other);
    return Money(minorUnits - other.minorUnits, currency: currency);
  }

  bool operator <(Money other) {
    _sameCurrency(other);
    return minorUnits < other.minorUnits;
  }

  void _sameCurrency(Money other) {
    if (other.currency != currency) {
      throw ArgumentError('Cannot mix $currency and ${other.currency}');
    }
  }

  /// `$12.34` style text (two-decimal currencies).
  String format() {
    final negative = minorUnits < 0;
    final abs = minorUnits.abs();
    final whole = abs ~/ 100;
    final cents = (abs % 100).toString().padLeft(2, '0');
    final symbol = currency == 'USD' ? r'$' : '$currency ';
    return '${negative ? '-' : ''}$symbol$whole.$cents';
  }

  @override
  bool operator ==(Object other) =>
      other is Money &&
      other.minorUnits == minorUnits &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(minorUnits, currency);

  @override
  String toString() => format();
}

/// Which rules a reward decision was made under.
@immutable
class RewardPolicyVersion {
  const RewardPolicyVersion(this.version, {this.description = ''});

  /// No reward rules are active yet.
  static const none = RewardPolicyVersion(
    0,
    description: 'No funded campaigns. Rewards are not active.',
  );

  final int version;
  final String description;
}

/// A future funded campaign, as a trusted backend would describe it.
@immutable
class RewardCampaignReference {
  const RewardCampaignReference({
    required this.id,
    required this.name,
    required this.reward,
    required this.budget,
    required this.policyVersion,
    this.eligibleTrackIds,
    this.requiredListening = Duration.zero,
    this.requiredCompletion = 0.9,
    this.minimumSpeed = 1.0,
    this.maximumSpeed = 1.0,
    this.replaysEligible = false,
    this.dailyLimit = 1,
    this.expiresAt,
    this.requiresFeedback = false,
    this.funded = false,
  });

  final String id;
  final String name;

  /// Per qualifying listen, in minor units (e.g. 500 = $5.00).
  final Money reward;

  /// Money left in the campaign.
  final Money budget;
  final RewardPolicyVersion policyVersion;

  /// Null means every track.
  final Set<String>? eligibleTrackIds;
  final Duration requiredListening;
  final double requiredCompletion;
  final double minimumSpeed;
  final double maximumSpeed;
  final bool replaysEligible;
  final int dailyLimit;
  final DateTime? expiresAt;
  final bool requiresFeedback;

  /// Confirmed by the backend as actually funded.
  final bool funded;
}

/// Why a listen would or wouldn't qualify.
enum RewardValidationReason {
  noFundedCampaign,
  campaignNotFunded,
  serverValidationRequired,
  trackNotEligible,
  listeningTooShort,
  completionTooLow,
  speedTooLow,
  speedTooHigh,
  replayNotEligible,
  dailyLimitReached,
  campaignExpired,
  budgetExhausted,
  integrityCheckFailed,
  feedbackRequired,
  meetsCampaignRules,
}

/// The answer for one listening session.
@immutable
class RewardEligibilityResult {
  const RewardEligibilityResult({
    required this.reasons,
    required this.policyVersion,
    this.campaign,
  });

  final Set<RewardValidationReason> reasons;
  final RewardPolicyVersion policyVersion;
  final RewardCampaignReference? campaign;

  /// Whether the session matches the campaign's published rules. This is a
  /// local preview only.
  bool get meetsLocalRules =>
      reasons.contains(RewardValidationReason.meetsCampaignRules);

  /// Always true: only a trusted backend can approve a reward.
  bool get requiresServerAuthorization => true;

  /// Locally decided rewards are always zero. A credit can only come from a
  /// server that confirms funding and validates the listen.
  Money get creditedLocally =>
      Money.zero(currency: campaign?.reward.currency ?? 'USD');
}

/// The Wallet's figures. All zero until rewards exist.
@immutable
class WalletBalances {
  const WalletBalances({
    this.available = const Money.zero(),
    this.pending = const Money.zero(),
    this.lifetimePaid = const Money.zero(),
  });

  final Money available;
  final Money pending;
  final Money lifetimePaid;
}
