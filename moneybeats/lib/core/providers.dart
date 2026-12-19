import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moneybeats/core/config/cloud_config.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/models/rewards.dart';
import 'package:moneybeats/repositories/account_data_repository.dart';
import 'package:moneybeats/repositories/app_database.dart';
import 'package:moneybeats/repositories/audio_preset_repository.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/repositories/playlist_repository.dart';
import 'package:moneybeats/repositories/settings_repository.dart';
import 'package:moneybeats/repositories/track_repository.dart';
import 'package:moneybeats/services/playlist_download.dart';
import 'package:moneybeats/services/audio_effects_service.dart';
import 'package:moneybeats/services/audio_service.dart';
import 'package:moneybeats/services/cloud/account_scope.dart';
import 'package:moneybeats/services/cloud/cloud_backend.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/cloud/device_identity_store.dart';
import 'package:moneybeats/services/import_service.dart';
import 'package:moneybeats/services/listening/listening_activity_service.dart';
import 'package:moneybeats/services/platform_audio_processor.dart';
import 'package:moneybeats/services/rewards/future_rewards.dart';
import 'package:moneybeats/services/rewards/reward_eligibility_policy.dart';
import 'package:moneybeats/services/storage_service.dart';
import 'package:moneybeats/services/sync/cloud_sync_service.dart';
import 'package:moneybeats/services/waveform_service.dart';

// Root dependencies. These are created during start-up (see main.dart) and
// injected with ProviderScope overrides, which also makes them easy to fake
// in tests.

final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('appDatabaseProvider must be overridden'),
);

final storageServiceProvider = Provider<StorageService>(
  (ref) =>
      throw UnimplementedError('storageServiceProvider must be overridden'),
);

/// The one audio engine for the whole app.
final audioPlayerServiceProvider = Provider<AudioPlayerService>(
  (ref) =>
      throw UnimplementedError('audioPlayerServiceProvider must be overridden'),
);

final audioFilePickerProvider = Provider<AudioFilePicker>(
  (ref) => const PlatformAudioFilePicker(),
);

/// Saves files the listener downloads, such as a playlist ZIP.
final fileSaverProvider = Provider<FileSaver>(
  (ref) => const PlatformFileSaver(),
);

final playlistDownloaderProvider = Provider<PlaylistDownloader>((ref) {
  final storage = ref.watch(storageServiceProvider);
  return PlaylistDownloader(readBytes: storage.files.readBytes);
});

// Repositories and services.

final trackRepositoryProvider = Provider<TrackRepository>(
  (ref) => TrackRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(storageServiceProvider),
  ),
);

final playlistRepositoryProvider = Provider<PlaylistRepository>(
  (ref) => PlaylistRepository(
    ref.watch(appDatabaseProvider),
    scope: ref.watch(accountScopeProvider),
  ),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(appDatabaseProvider)),
);

final listeningSessionRepositoryProvider = Provider<ListeningSessionRepository>(
  (ref) => ListeningSessionRepository(
    ref.watch(appDatabaseProvider),
    scope: ref.watch(accountScopeProvider),
  ),
);

/// The listening rules in use (versioned; analytics defaults for now).
final listeningPolicyProvider = Provider<ListeningPolicy>(
  (ref) => ListeningPolicy.standard,
);

/// The Listening Intelligence Engine: one per app, attached to the single
/// audio engine. Starts (recovering any open sessions) when first read.
final listeningActivityServiceProvider = Provider<ListeningActivityService>((
  ref,
) {
  final service = ListeningActivityService(
    player: ref.watch(audioPlayerServiceProvider),
    tracks: ref.watch(trackRepositoryProvider),
    sessions: ref.watch(listeningSessionRepositoryProvider),
    settings: ref.watch(settingsRepositoryProvider),
    policy: ref.watch(listeningPolicyProvider),
  );
  unawaited(service.start());
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

/// Future reward checks. A local preview only; it never credits anything.
final rewardEligibilityPolicyProvider = Provider<RewardEligibilityPolicy>(
  (ref) => const LocalRewardEligibilityPolicy(),
);

/// The Wallet's figures: all zero until funded rewards exist.
final walletBalancesProvider = Provider<WalletBalances>(
  (ref) => const WalletBalances(),
);

// Future rewards: funded campaigns arrive in Phase 5 (see
// features/earn/earn_providers.dart); the wallet stays inactive until Phase 6.

final rewardProgramConfigProvider = Provider<RewardProgramConfig>(
  (ref) => const RewardProgramConfig(),
);
final commercialCampaignServiceProvider = Provider<CommercialCampaignService>(
  (ref) => const InactiveCampaignService(),
);
final rewardEligibilityServiceProvider = Provider<RewardEligibilityService>(
  (ref) => const InactiveEligibilityService(),
);
final rewardAuthorizationServiceProvider = Provider<RewardAuthorizationService>(
  (ref) => const DisabledRewardAuthorization(),
);
final walletRepositoryProvider = Provider<WalletRepository>(
  (ref) => const ZeroWalletRepository(),
);
final payoutServiceProvider = Provider<PayoutService>(
  (ref) => const DisabledPayoutService(),
);

// Phase 6 interfaces (inactive in Phase 5): the reward ledger, wallet
// balances and settlement. Campaign completions only create commitment
// records on the server; nothing here holds or moves money yet.
final rewardLedgerServiceProvider = Provider<RewardLedgerService>(
  (ref) => const EmptyRewardLedger(),
);
final walletBalanceServiceProvider = Provider<WalletBalanceService>(
  (ref) => const ZeroWalletBalanceService(),
);
final rewardSettlementServiceProvider = Provider<RewardSettlementService>(
  (ref) => const DisabledRewardSettlement(),
);

// Accounts and cloud sync (Phase 4).

/// This build's cloud settings. Overridden in main.dart.
final cloudConfigProvider = Provider<CloudConfig>(
  (ref) => const CloudConfig(environment: CloudEnvironment.development),
);

/// The cloud, or null when accounts aren't set up in this build (the app
/// then works exactly as before, offline).
final cloudBackendProvider = Provider<CloudBackend?>((ref) => null);

/// Which account new local records belong to (none while signed out).
final accountScopeProvider = Provider<AccountScope>((ref) => AccountScope());

final accountDataRepositoryProvider = Provider<AccountDataRepository>(
  (ref) => AccountDataRepository(ref.watch(appDatabaseProvider)),
);

final deviceIdentityStoreProvider = Provider<DeviceIdentityStore>(
  (ref) => DeviceIdentityStore(ref.watch(settingsRepositoryProvider)),
);

final cloudSyncServiceProvider = Provider<CloudSyncService?>((ref) {
  final cloud = ref.watch(cloudBackendProvider);
  if (cloud == null) return null;
  final service = CloudSyncService(
    cloud: cloud,
    data: ref.watch(accountDataRepositoryProvider),
    settings: ref.watch(settingsRepositoryProvider),
    devices: ref.watch(deviceIdentityStoreProvider),
    changes: ref.watch(appDatabaseProvider).changes,
  );
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

final syncStatusProvider = StreamProvider<SyncStatus>((ref) {
  final service = ref.watch(cloudSyncServiceProvider);
  if (service == null) return Stream.value(const SyncStatus());
  return Stream.multi((controller) {
    controller.add(service.status);
    final sub = service.statusStream.listen(controller.add);
    controller.onCancel = sub.cancel;
  });
});

/// This account's connected devices (read from the cloud).
final connectedDevicesProvider = FutureProvider.autoDispose<List<CloudDevice>>((
  ref,
) async {
  final cloud = ref.watch(cloudBackendProvider);
  if (cloud == null || cloud.auth.currentUser == null) return const [];
  return cloud.devices.list();
});

/// This install's device id, to mark "this device" in the list.
final currentDeviceIdProvider = FutureProvider<String>(
  (ref) async =>
      (await ref.watch(deviceIdentityStoreProvider).current()).deviceId,
);

final musicImportServiceProvider = Provider<MusicImportService>(
  (ref) => MusicImportService(
    tracks: ref.watch(trackRepositoryProvider),
    storage: ref.watch(storageServiceProvider),
  ),
);

// Audio Studio.

/// The platform's effects processor (Android effects, libmpv filters, or
/// speed-only). Overridden in main.dart per platform.
final platformAudioProcessorProvider = Provider<PlatformAudioProcessor>(
  (ref) => SpeedOnlyAudioProcessor(engine: 'Default'),
);

final audioPresetRepositoryProvider = Provider<AudioPresetRepository>(
  (ref) => AudioPresetRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(settingsRepositoryProvider),
    scope: ref.watch(accountScopeProvider),
  ),
);

/// The single owner of effect settings. Starts (and restores saved
/// settings) as soon as it is first read.
final audioEffectsServiceProvider = Provider<AudioEffectsService>((ref) {
  final service = AudioEffectsService(
    player: ref.watch(audioPlayerServiceProvider),
    processor: ref.watch(platformAudioProcessorProvider),
    presets: ref.watch(audioPresetRepositoryProvider),
  );
  unawaited(service.initialize());
  ref.onDispose(() {
    service.stopTimers();
    unawaited(service.dispose());
  });
  return service;
});

/// Waveform extraction and caching. Overridden in main.dart so phones use
/// decoded PCM; the default reads MP3 frames (works everywhere, incl. tests).
final waveformServiceProvider = Provider<WaveformService>(
  (ref) => WaveformService(
    storage: ref.watch(storageServiceProvider),
    primary: const Mp3EnvelopeExtractor(),
  ),
);
