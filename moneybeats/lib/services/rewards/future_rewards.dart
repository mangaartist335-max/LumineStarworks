// The shape of the future rewards system.
//
// Phase 5 added funded campaigns (lib/services/commercial/): the server can
// now record campaign completion decisions and reward *commitments*. The
// wallet side stays switched off until Phase 6: no reward ledger, every
// balance is $0.00, nothing is withdrawable and payouts aren't possible.
// The Phase 6 interfaces below (RewardLedgerService, WalletBalanceService,
// RewardSettlementService) mark where that work plugs in.
//
// Rules the real versions must follow (they're why these interfaces look
// the way they do):
//   * money is integer minor units (cents), never floating point
//   * only a trusted server authorises a reward, after confirming the
//     campaign's funding and validating the listen
//   * a reward can be issued once (idempotent, auditable records)
//   * pending and available balances stay separate
//   * nothing on the device can raise a balance

import 'package:flutter/foundation.dart';
import 'package:moneybeats/models/rewards.dart';

/// The intended reward range per funded song or activity. Configurable,
/// and only meaningful once commercial funding is verified.
@immutable
class RewardProgramConfig {
  const RewardProgramConfig({
    this.targetMin = const Money(500),
    this.targetMax = const Money(1000),
    this.fundingVerified = false,
  });

  /// $5.00 and $10.00 by default.
  final Money targetMin;
  final Money targetMax;

  /// False until commercial funding has been confirmed.
  final bool fundingVerified;

  /// Rewards stay off until funding is verified (and the rest of the
  /// infrastructure exists).
  bool get rewardsActive => false;
}

/// Why something money-related isn't available.
enum RewardsUnavailableReason {
  rewardsNotActive,
  fundingNotVerified,
  serverAuthorizationRequired,
  payoutsNotAvailable,
}

class RewardsUnavailable implements Exception {
  const RewardsUnavailable(this.reason);

  final RewardsUnavailableReason reason;

  @override
  String toString() => 'RewardsUnavailable(${reason.name})';
}

/// Funded campaigns people could take part in.
abstract class CommercialCampaignService {
  Future<List<RewardCampaignReference>> activeCampaigns();
}

/// Whether a listen would qualify for a campaign (a server decision).
abstract class RewardEligibilityService {
  Future<RewardEligibilityResult?> checkEligibility(String submissionId);
}

/// Issues rewards. Only a trusted backend can, exactly once per listen.
abstract class RewardAuthorizationService {
  Future<Money> authorize(String submissionId, {required String campaignId});
}

/// The wallet's balances, read from the server's ledger.
abstract class WalletRepository {
  Future<WalletBalances> balances();
}

/// Withdrawals to a bank or payment provider.
abstract class PayoutService {
  bool get available;
  Future<void> requestPayout(Money amount);
}

// ------------------------------------------------ Phase 6 (interfaces only)

/// An entry in the future reward ledger (append-only, server-written).
class RewardLedgerEntry {
  const RewardLedgerEntry({
    required this.id,
    required this.amount,
    required this.kind,
    required this.createdAt,
  });

  final String id;
  final Money amount;

  /// e.g. 'commitment_settled', 'payout', 'reversal'.
  final String kind;
  final DateTime createdAt;
}

/// Reads the user's reward ledger. Phase 6 creates it on the server from
/// settled campaign commitments; Phase 5 has none.
abstract class RewardLedgerService {
  Future<List<RewardLedgerEntry>> entries();
}

/// The wallet's balances, derived from the ledger on the server.
abstract class WalletBalanceService {
  Future<WalletBalances> balances();
}

/// Turns campaign commitments into ledger entries once a campaign's funds
/// have settled (server-side, Phase 6).
abstract class RewardSettlementService {
  bool get active;
  Future<void> settle(String commitmentId);
}

// ---------------------------------------- Inactive until Phase 6 (wallet)

class InactiveCampaignService implements CommercialCampaignService {
  const InactiveCampaignService();

  @override
  Future<List<RewardCampaignReference>> activeCampaigns() async => const [];
}

class InactiveEligibilityService implements RewardEligibilityService {
  const InactiveEligibilityService();

  @override
  Future<RewardEligibilityResult?> checkEligibility(
    String submissionId,
  ) async => null;
}

class DisabledRewardAuthorization implements RewardAuthorizationService {
  const DisabledRewardAuthorization();

  @override
  Future<Money> authorize(
    String submissionId, {
    required String campaignId,
  }) async =>
      throw const RewardsUnavailable(RewardsUnavailableReason.rewardsNotActive);
}

/// Always $0.00: there is no ledger in Phase 4, and listening never changes
/// these numbers.
class ZeroWalletRepository implements WalletRepository {
  const ZeroWalletRepository();

  @override
  Future<WalletBalances> balances() async => const WalletBalances();
}

class DisabledPayoutService implements PayoutService {
  const DisabledPayoutService();

  @override
  bool get available => false;

  @override
  Future<void> requestPayout(Money amount) async =>
      throw const RewardsUnavailable(
        RewardsUnavailableReason.payoutsNotAvailable,
      );
}

class EmptyRewardLedger implements RewardLedgerService {
  const EmptyRewardLedger();

  @override
  Future<List<RewardLedgerEntry>> entries() async => const [];
}

/// $0.00 everywhere until the Phase 6 ledger exists.
class ZeroWalletBalanceService implements WalletBalanceService {
  const ZeroWalletBalanceService();

  @override
  Future<WalletBalances> balances() async => const WalletBalances();
}

class DisabledRewardSettlement implements RewardSettlementService {
  const DisabledRewardSettlement();

  @override
  bool get active => false;

  @override
  Future<void> settle(String commitmentId) async =>
      throw const RewardsUnavailable(
        RewardsUnavailableReason.payoutsNotAvailable,
      );
}
