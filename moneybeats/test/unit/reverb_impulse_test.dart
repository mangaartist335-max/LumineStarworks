import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moneybeats/models/audio_effects.dart';
import 'package:moneybeats/services/reverb_impulse.dart';

double _energy(Float32List data, [int from = 0, int? to]) {
  var e = 0.0;
  for (var i = from; i < (to ?? data.length); i++) {
    e += data[i] * data[i];
  }
  return e;
}

/// Energy in 10 ms blocks around [seconds] (dB).
double _levelAt(Float32List data, double rate, double seconds) {
  final at = (seconds * rate).round();
  final half = (0.01 * rate).round();
  final e = _energy(data, at - half, at + half) / (2 * half);
  return 10 * math.log(e + 1e-30) / math.ln10;
}

void main() {
  const rate = 48000.0;

  test('every space carries the same energy as the dry sound', () {
    for (final type in ReverbType.values) {
      final ir = reverbImpulse(
        sampleRate: rate,
        type: type,
        decay: type.defaultDecay,
        roomSize: type.defaultRoomSize,
      );
      expect(ir, hasLength(2));
      for (final channel in ir) {
        expect(_energy(channel), closeTo(1, 1e-3), reason: type.name);
      }
    }
  });

  test('the tail dies away by about 60 dB over the decay time', () {
    for (final decay in [0.6, 2.4, 5.5]) {
      final ir = reverbImpulse(
        sampleRate: rate,
        type: ReverbType.concertHall,
        decay: decay,
        roomSize: 0.5,
      );
      final early = _levelAt(ir.first, rate, 0.08);
      final late = _levelAt(ir.first, rate, 0.08 + decay * 0.5);
      // Half the decay time: about 30 dB down (the highs fade a bit faster).
      expect(early - late, inInclusiveRange(24, 40), reason: 'decay $decay');
      expect(ir.first.length / rate, closeTo(0.0175 + decay * 1.1, 0.02));
    }
  });

  test('left and right differ, so the room surrounds the song', () {
    final ir = reverbImpulse(
      sampleRate: rate,
      type: ReverbType.largeRoom,
      decay: 1.4,
      roomSize: 0.55,
    );
    var dot = 0.0;
    for (var i = 0; i < ir[0].length; i++) {
      dot += ir[0][i] * ir[1][i];
    }
    expect(dot.abs(), lessThan(0.2));
  });

  test('small rooms reflect early; big spaces build up later', () {
    double earlyShare(ReverbType type) {
      final ir = reverbImpulse(
        sampleRate: rate,
        type: type,
        decay: type.defaultDecay,
        roomSize: type.defaultRoomSize,
      );
      return _energy(ir.first, 0, (0.02 * rate).round());
    }

    expect(
      earlyShare(ReverbType.smallRoom),
      greaterThan(earlyShare(ReverbType.cathedral)),
    );
  });

  test('the highs fade faster than the lows', () {
    final ir = reverbImpulse(
      sampleRate: rate,
      type: ReverbType.concertHall,
      decay: 2.4,
      roomSize: 0.75,
    ).first;
    // Share of the energy in sample-to-sample changes (a rough brightness).
    double brightness(int from, int to) {
      var diff = 0.0;
      for (var i = from + 1; i < to; i++) {
        final d = ir[i] - ir[i - 1];
        diff += d * d;
      }
      return diff / (_energy(ir, from, to) + 1e-30);
    }

    final start = brightness((0.05 * rate).round(), (0.25 * rate).round());
    final end = brightness((1.6 * rate).round(), (1.8 * rate).round());
    expect(end, lessThan(start * 0.6));
  });

  test('the same settings always build the same room', () {
    List<Float32List> build() => reverbImpulse(
      sampleRate: 44100,
      type: ReverbType.cathedral,
      decay: 5.5,
      roomSize: 1,
      seed: 42,
    );
    final a = build();
    final b = build();
    expect(a[0], equals(b[0]));
    expect(a[1], equals(b[1]));
  });

  test('extreme settings stay safe', () {
    for (final (decay, size) in [(0.0, 0.0), (20.0, 3.0), (0.2, 1.0)]) {
      final ir = reverbImpulse(
        sampleRate: 96000,
        type: ReverbType.smallRoom,
        decay: decay,
        roomSize: size,
      );
      for (final channel in ir) {
        expect(channel.every((v) => v.isFinite), isTrue);
        expect(_energy(channel), closeTo(1, 1e-3));
      }
    }
  });
}
