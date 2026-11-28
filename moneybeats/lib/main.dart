// MoneyBeats start-up and the root app widget.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart'
    show AndroidEqualizer, AudioPipeline;
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/app_constants.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/core/theme/app_theme.dart';
import 'package:moneybeats/core/utilities/platform_capabilities.dart';
import 'package:moneybeats/features/library/import_controller.dart';
import 'package:moneybeats/features/library/library_providers.dart';
import 'package:moneybeats/features/player/playback_coordinator.dart';
import 'package:moneybeats/platform/media_store.dart';
import 'package:moneybeats/platform/platform_audio.dart';
import 'package:moneybeats/repositories/app_database.dart';
import 'package:moneybeats/services/android_audio_processor.dart';
import 'package:moneybeats/services/audio_service.dart';
import 'package:moneybeats/services/import_service.dart';
import 'package:moneybeats/services/mpv_audio_processor.dart';
import 'package:moneybeats/services/platform_audio_processor.dart';
import 'package:moneybeats/services/storage_service.dart';
import 'package:moneybeats/services/waveform_service.dart';
import 'package:moneybeats/widgets/app_shell.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Color(0x00000000),
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: AppColors.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  final session = await AudioBootstrap.initialize();

  final storage = await StorageService.open();
  if (PlatformCapabilities.usesSqfliteFfi) sqfliteFfiInit();
  final DatabaseFactory factory;
  if (kIsWeb) {
    // SQLite in WebAssembly, saved in the browser's own storage.
    factory = await openWebDatabaseFactory();
  } else {
    factory = PlatformCapabilities.usesSqfliteFfi
        ? databaseFactoryFfi
        : databaseFactory;
  }
  final database = await AppDatabase.open(factory, storage.databasePath);

  // Android's equaliser must be part of the player's audio pipeline.
  final equalizer = PlatformCapabilities.supportsEqualizer
      ? AndroidEqualizer()
      : null;
  // On the web, Studio effects (and the volume) run in a Web Audio graph.
  final browserProcessor = kIsWeb ? createBrowserAudioProcessor() : null;
  final audio = JustAudioPlayerService(
    session: session,
    audioPipeline: equalizer == null
        ? null
        : AudioPipeline(androidAudioEffects: [equalizer]),
    // On the web, songs live in browser storage and play from blob URLs.
    playableUri: kIsWeb ? storage.files.playableUri : null,
    outputVolume: browserProcessor == null
        ? null
        : (volume) => browserOutputVolume(browserProcessor, volume),
  );

  // Audio Studio processing for this platform.
  final PlatformAudioProcessor processor;
  if (browserProcessor != null) {
    processor = browserProcessor;
  } else if (equalizer != null) {
    processor = AndroidAudioProcessor(
      equalizer: equalizer,
      audioSessionIds: audio.audioSessionIdStream,
    );
  } else if (PlatformCapabilities.usesMediaKitBackend) {
    processor = MpvAudioProcessor();
  } else {
    processor = SpeedOnlyAudioProcessor(engine: 'AVPlayer');
  }

  // Waveforms: decoded PCM on phones, MP3 frame loudness on desktop.
  final waveforms = WaveformService(
    storage: storage,
    primary: PlatformCapabilities.isMobile
        ? PcmWaveformExtractor(storage.waveformDir)
        : const Mp3EnvelopeExtractor(),
    fallback: PlatformCapabilities.isMobile
        ? const Mp3EnvelopeExtractor()
        : null,
  );

  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(database),
      storageServiceProvider.overrideWithValue(storage),
      audioPlayerServiceProvider.overrideWithValue(audio),
      platformAudioProcessorProvider.overrideWithValue(processor),
      waveformServiceProvider.overrideWithValue(waveforms),
    ],
    // Surface errors instead of silently retrying.
    retry: (retryCount, error) => null,
  );

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const MoneyBeatsApp(),
    ),
  );

  if (!kIsWeb && AppConstants.seedDirectory.isNotEmpty) {
    unawaited(_seedLibrary(container, AppConstants.seedDirectory));
  }
}

Future<void> _seedLibrary(ProviderContainer container, String path) async {
  try {
    final existing = await container.read(libraryProvider.future);
    if (existing.isNotEmpty) return;
    final dir = Directory(path);
    if (!await dir.exists()) return;
    final files = await dir
        .list()
        .where((e) => e is File && e.path.toLowerCase().endsWith('.mp3'))
        .cast<File>()
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    final result = await container
        .read(importControllerProvider.notifier)
        .importSources([for (final f in files) FileImportSource(f)]);
    debugPrint('Seeded library: ${result.summary}');
  } catch (e) {
    debugPrint('Seeding failed: $e');
  }
}

class MoneyBeatsApp extends ConsumerWidget {
  const MoneyBeatsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Starts session restore, listening tracking and library/queue syncing.
    ref.watch(playbackCoordinatorProvider);
    // Restores and applies the saved Studio sound from the first song.
    ref.watch(audioEffectsServiceProvider);

    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      home: const AppShell(),
    );
  }
}
