// The room the web Studio's reverb plays the song into: a stereo impulse
// response for the browser's ConvolverNode.
//
//   * a few early reflections off nearby walls, spread wider in bigger rooms
//   * a dense tail that builds up smoothly and dies away by 60 dB over the
//     decay time, losing its highs faster than its lows the way real rooms
//     do (so it sounds like a space, not hiss)
//   * left and right are different, so the reverb surrounds the song
//
// The response carries the same energy as the dry sound (sum of squares 1
// per channel), so the Studio's wet/dry mix sets how loud the room is: at
// 30% you clearly hear the space, at 60% you're deep inside it.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:moneybeats/models/audio_effects.dart';

/// How each space sounds: the share of energy in early reflections, and how
/// bright its tail is at the start and at the end (Hz).
({double early, double brightStart, double brightEnd}) _character(
  ReverbType type,
) => switch (type) {
  ReverbType.smallRoom => (early: 0.35, brightStart: 10000, brightEnd: 4000),
  ReverbType.largeRoom => (early: 0.25, brightStart: 9000, brightEnd: 3000),
  ReverbType.concertHall => (early: 0.15, brightStart: 8000, brightEnd: 2500),
  ReverbType.ambientSpace => (early: 0.06, brightStart: 12000, brightEnd: 5000),
  ReverbType.cathedral => (early: 0.12, brightStart: 7000, brightEnd: 2000),
};

/// Builds the two channels (left, right) of the impulse response.
List<Float32List> reverbImpulse({
  required double sampleRate,
  required ReverbType type,
  required double decay,
  required double roomSize,
  int seed = 1,
}) {
  final rate = sampleRate;
  final seconds = decay.clamp(0.2, 8.0);
  final size = roomSize.clamp(0.0, 1.0);
  final look = _character(type);

  // The tail starts once the first reflections have had time to arrive.
  final preDelay = 0.005 + size * 0.025;
  final start = (preDelay * rate).round();
  final length = ((preDelay + seconds * 1.1) * rate).ceil();
  // -60 dB after [seconds].
  final perSample = math.exp(-6.907755 / (seconds * rate));
  // How quickly the tail fills in (a time constant in samples).
  final buildUp = math.exp(-1 / ((0.003 + size * 0.025) * rate));
  final earlyEnd = 0.012 + size * 0.07;

  var state = 1 + (seed.abs() % 2147483646);
  double noise() {
    state = (state * 16807) % 2147483647;
    return state / 2147483647 * 2 - 1;
  }

  final channels = <Float32List>[];
  for (var ch = 0; ch < 2; ch++) {
    final data = Float32List(length);
    var env = 1.0;
    var gap = 1.0;
    var smooth = 0.0;
    var a = 0.0;
    var tail = 0.0;
    for (var i = start; i < length; i++) {
      final n = i - start;
      if (n % 64 == 0) {
        final progress = math.min(1.0, n / (seconds * rate));
        final cutoff =
            look.brightStart *
            math.pow(look.brightEnd / look.brightStart, progress);
        a = math.exp(-2 * math.pi * cutoff / rate);
      }
      smooth = (1 - a) * noise() + a * smooth;
      gap *= buildUp;
      final v = smooth * env * (1 - gap);
      data[i] = v;
      tail += v * v;
      env *= perSample;
    }

    // Early reflections: single bounces, louder first, different on each
    // side.
    final count = 6 + (size * 8).round();
    final times = [
      for (var r = 0; r < count; r++)
        ((0.002 + (earlyEnd - 0.002) * (noise() * 0.5 + 0.5)) * rate).round(),
    ]..sort();
    final shape = <double>[];
    for (var r = 0; r < count; r++) {
      final fall = 1 - 0.6 * r / math.max(1, count - 1);
      shape.add(fall * (noise() < 0 ? -1 : 1));
    }
    final shapeEnergy = shape.fold<double>(0, (sum, v) => sum + v * v);
    final wanted = tail * look.early / (1 - look.early);
    final scale = shapeEnergy > 0 ? math.sqrt(wanted / shapeEnergy) : 0.0;
    for (var r = 0; r < count; r++) {
      final at = times[r].clamp(0, length - 1);
      data[at] += shape[r] * scale;
    }

    // Same energy as the dry sound.
    var energy = 0.0;
    for (final v in data) {
      energy += v * v;
    }
    final norm = energy > 0 ? 1 / math.sqrt(energy) : 0.0;
    for (var i = 0; i < length; i++) {
      data[i] *= norm;
    }
    channels.add(data);
  }
  return channels;
}
