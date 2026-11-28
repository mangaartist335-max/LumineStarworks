import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/models/rewards.dart';
import 'package:moneybeats/repositories/app_database.dart';
import 'package:moneybeats/repositories/audio_preset_repository.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/repositories/playlist_repository.dart';
import 'package:moneybeats/repositories/settings_repository.dart';
import 'package:moneybeats/repositories/track_repository.dart';
import 'package:moneybeats/services/audio_effects_service.dart';
import 'package:moneybeats/services/audio_service.dart';
import 'package:moneybeats/services/import_service.dart';
import 'package:moneybeats/services/listening/listening_activity_service.dart';
import 'package:moneybeats/services/platform_audio_processor.dart';
import 'package:moneybeats/services/rewards/reward_eligibility_policy.dart';
import 'package:moneybeats/services/storage_service.dart';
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

// Repositories and services.

final trackRepositoryProvider = Provider<TrackRepository>(
  (ref) => TrackRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(storageServiceProvider),
  ),
);

final playlistRepositoryProvider = Provider<PlaylistRepository>(
  (ref) => PlaylistRepository(ref.watch(appDatabaseProvider)),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(appDatabaseProvider)),
);

final listeningSessionRepositoryProvider = Provider<ListeningSessionRepository>(
  (ref) => ListeningSessionRepository(ref.watch(appDatabaseProvider)),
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
