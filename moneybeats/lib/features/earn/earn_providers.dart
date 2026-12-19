import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/features/account/account_controller.dart';
import 'package:moneybeats/models/commercial.dart';
import 'package:moneybeats/services/commercial/campaign_services.dart';

final campaignServiceProvider = Provider<CampaignService>(
  (ref) => CampaignService(ref.watch(cloudBackendProvider)),
);

final campaignEligibilityServiceProvider = Provider<CampaignEligibilityService>(
  (ref) => const CampaignEligibilityService(),
);

/// Null when accounts aren't set up in this build.
final campaignParticipationServiceProvider =
    Provider<CampaignParticipationService?>((ref) {
      final cloud = ref.watch(cloudBackendProvider);
      if (cloud == null) return null;
      return CampaignParticipationService(
        cloud: cloud,
        data: ref.watch(accountDataRepositoryProvider),
        devices: ref.watch(deviceIdentityStoreProvider),
        import: ref.watch(musicImportServiceProvider),
      );
    });

final commercialRevenueServiceProvider = Provider<CommercialRevenueService>(
  (ref) => CommercialRevenueService(
    ref.watch(campaignServiceProvider),
    ref.watch(campaignParticipationServiceProvider),
  ),
);

final partnerIntegrationServiceProvider = Provider<PartnerIntegrationService>(
  (ref) => const PartnerIntegrationService(),
);

/// Funded campaigns open right now (refreshes when you sign in or out).
final earnOffersProvider = FutureProvider.autoDispose<List<CampaignOffer>>((
  ref,
) async {
  ref.watch(accountControllerProvider.select((s) => s.user?.id));
  return ref.watch(commercialRevenueServiceProvider).offers();
});

/// Your campaign history and reward commitments.
final myParticipationsProvider =
    FutureProvider.autoDispose<List<CampaignParticipation>>((ref) async {
      final signedIn = ref.watch(
        accountControllerProvider.select((s) => s.isSignedIn),
      );
      if (!signedIn) return const [];
      return ref.watch(commercialRevenueServiceProvider).participations();
    });

/// The Earn screen's selected filter.
final earnCategoryProvider =
    NotifierProvider<EarnCategoryNotifier, EarnCategory>(
      EarnCategoryNotifier.new,
    );

class EarnCategoryNotifier extends Notifier<EarnCategory> {
  @override
  EarnCategory build() => EarnCategory.all;

  void select(EarnCategory category) => state = category;
}
