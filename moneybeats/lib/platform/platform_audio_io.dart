import 'package:moneybeats/services/platform_audio_processor.dart';

/// Only used by the web build.
PlatformAudioProcessor createBrowserAudioProcessor() =>
    throw UnsupportedError('Web Audio is only available in browsers.');

/// Only used by the web build.
bool browserOutputVolume(PlatformAudioProcessor processor, double volume) =>
    false;
