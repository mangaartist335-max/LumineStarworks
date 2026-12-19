import 'package:moneybeats/platform/web_audio_processor.dart';
import 'package:moneybeats/services/platform_audio_processor.dart';

/// Studio effects through the browser's Web Audio API.
PlatformAudioProcessor createBrowserAudioProcessor() => WebAudioProcessor();

/// Sends the player's volume into the Web Audio graph.
bool browserOutputVolume(PlatformAudioProcessor processor, double volume) =>
    processor is WebAudioProcessor && processor.setOutputVolume(volume);
