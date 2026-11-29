// The web Studio: the player's <audio> element is routed through a Web Audio
// graph. web/index.html hands each audio element over the first time it
// plays (see `moneybeats-audio-element`).
//
//   element ─► pitch ─► EQ (10 peaking filters) ─► bass shelf ─┬─► dry ──┬─► limiter ─► speakers
//                                                              └─► reverb ► wet ┘
//
// Speed is the browser's own playbackRate (pitch preserved). Pitch is our
// own AudioWorklet (web/audio/pitch-shifter.js), which changes pitch without
// touching tempo, so the two combine just like in the desktop app.

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:moneybeats/models/audio_effects.dart';
import 'package:moneybeats/services/platform_audio_processor.dart';
import 'package:web/web.dart' as web;

class WebAudioProcessor implements PlatformAudioProcessor {
  WebAudioProcessor();

  static const _capabilities = AudioEffectsCapabilities(
    engine: 'Web Audio (browser)',
    speed: true,
    pitch: true,
    equalizer: true,
    equalizerBands: referenceEqBands,
    bass: true,
    reverb: true,
    reverbMix: true,
    reverbDecay: true,
    reverbRoomSize: true,
    waveform: WaveformSource.frameEnvelope,
  );

  static const _unavailable = AudioEffectsCapabilities(
    engine: 'Browser audio',
    speed: true,
    pitchNote: "Pitch shifting isn't available in this browser.",
    equalizerNote: "The equaliser isn't available in this browser.",
    bassNote: "Bass boost isn't available in this browser.",
    reverbNote: "Reverb isn't available in this browser.",
    waveform: WaveformSource.frameEnvelope,
  );

  /// Where the browser can't run our pitch shifter (no AudioWorklet, or the
  /// page isn't on HTTPS), everything else still works.
  static const _noPitchNote =
      "Pitch shifting needs a newer browser. Everything else in the Studio "
      'works here.';

  static const _workletUrl = 'audio/pitch-shifter.js';
  static const _workletName = 'moneybeats-pitch-shifter';

  late AudioEffectsCapabilities _caps = !_supported
      ? _unavailable
      : _pitchSupported
      ? _capabilities
      : _capabilities.copyWith(pitch: false, pitchNote: _noPitchNote);

  final _capsController = StreamController<AudioEffectsCapabilities>.broadcast(
    sync: true,
  );

  static bool get _supported => web.window.has('AudioContext');

  static bool get _pitchSupported =>
      web.window.has('AudioWorkletNode') && web.window.isSecureContext;

  web.AudioContext? _context;
  late final web.GainNode _input;
  late final List<web.BiquadFilterNode> _eq;
  late final web.BiquadFilterNode _bass;
  late final web.GainNode _dry;
  late final web.GainNode _wet;
  late final web.ConvolverNode _reverb;
  late final web.DynamicsCompressorNode _limiter;
  web.AudioParam? _pitchParam;
  final _connected = <web.HTMLMediaElement>{};
  AudioEffectSettings _settings = AudioEffectSettings.original;
  double _volume = 1;
  String? _reverbKey;
  JSFunction? _listener;

  @override
  AudioEffectsCapabilities get capabilities => _caps;

  @override
  Stream<AudioEffectsCapabilities> get capabilitiesStream =>
      _capsController.stream;

  /// Pitch happens in the graph, never in the player, so speed and pitch stay
  /// independent.
  @override
  bool get handlesPitch => _supported;

  @override
  Future<void> initialize() async {
    if (!_supported) return;
    final listener = ((web.CustomEvent event) {
      final element = event.detail;
      if (element != null) _attach(element as web.HTMLMediaElement);
    }).toJS;
    _listener = listener;
    web.window.addEventListener('moneybeats-audio-element', listener);
    // Elements that started playing before the app was ready.
    final early = web.window.getProperty<JSArray<web.HTMLMediaElement>?>(
      '__moneybeatsAudioElements'.toJS,
    );
    for (final element in early?.toDart ?? const <web.HTMLMediaElement>[]) {
      _attach(element);
    }
  }

  web.AudioContext _ensureGraph() {
    final existing = _context;
    if (existing != null) return existing;
    final ctx = web.AudioContext();
    _context = ctx;
    // The play() hook in index.html resumes it on every user-started play.
    web.window.setProperty('__moneybeatsAudioContext'.toJS, ctx);

    // Volume (yours times the Studio's headroom) comes first, so boosts
    // after it have room before the limiter.
    _input = ctx.createGain()..gain.value = _volume;
    _eq = [
      for (final f in referenceEqBands)
        ctx.createBiquadFilter()
          ..type = 'peaking'
          ..frequency.value = f
          ..Q.value = 1.41,
    ];
    _bass = ctx.createBiquadFilter()
      ..type = 'lowshelf'
      ..frequency.value = 160;
    _dry = ctx.createGain();
    _wet = ctx.createGain()..gain.value = 0;
    _reverb = ctx.createConvolver();
    _limiter = ctx.createDynamicsCompressor()
      ..threshold.value = -1
      ..knee.value = 0
      ..ratio.value = 20
      ..attack.value = 0.003
      ..release.value = 0.1;

    // Volume, the EQ chain, then bass, then dry/wet, then the limiter.
    _input.connect(_eq.first);
    for (var i = 0; i < _eq.length - 1; i++) {
      _eq[i].connect(_eq[i + 1]);
    }
    _eq.last.connect(_bass);
    _bass.connect(_dry);
    _bass.connect(_reverb);
    _reverb.connect(_wet);
    _dry.connect(_limiter);
    _wet.connect(_limiter);
    _limiter.connect(ctx.destination);

    // A level meter used by the automated browser tests.
    final analyser = ctx.createAnalyser()..fftSize = 8192;
    _limiter.connect(analyser);
    web.window.setProperty('__moneybeatsAnalyser'.toJS, analyser);

    _applyNow(_settings);
    if (_caps.pitch) unawaited(_loadPitchShifter(ctx));
    return ctx;
  }

  /// Loads the pitch worklet and slots it in between volume and the EQ.
  /// Until it's ready (a few milliseconds) the sound goes straight through.
  Future<void> _loadPitchShifter(web.AudioContext ctx) async {
    try {
      await ctx.audioWorklet.addModule(_workletUrl).toDart;
      final node = web.AudioWorkletNode(
        ctx,
        _workletName,
        web.AudioWorkletNodeOptions(
          numberOfInputs: 1,
          numberOfOutputs: 1,
          outputChannelCount: [2.toJS].toJS,
        ),
      );
      _pitchParam = node.parameters.callMethod<web.AudioParam>(
        'get'.toJS,
        'pitch'.toJS,
      );
      _pitchParam!.value = _settings.pitchFactor;
      _input.disconnect();
      _input.connect(node);
      node.connect(_eq.first);
    } catch (e) {
      debugPrint('The pitch shifter could not start: $e');
      _setCaps(_caps.copyWith(pitch: false, pitchNote: _noPitchNote));
    }
  }

  void _setCaps(AudioEffectsCapabilities caps) {
    _caps = caps;
    if (!_capsController.isClosed) _capsController.add(caps);
  }

  void _attach(web.HTMLMediaElement element) {
    if (_connected.contains(element)) return;
    try {
      final ctx = _ensureGraph();
      ctx.createMediaElementSource(element).connect(_input);
      _connected.add(element);
      if (ctx.state == 'suspended') unawaited(ctx.resume().toDart);
    } catch (e) {
      debugPrint('Web Audio could not take over the player: $e');
    }
  }

  /// Applies the player's volume inside the graph. Returns false where Web
  /// Audio isn't available, so the player keeps handling volume itself.
  bool setOutputVolume(double volume) {
    if (!_supported) return false;
    _volume = volume.clamp(0.0, 1.0);
    final ctx = _context;
    if (ctx != null) {
      _input.gain.setTargetAtTime(_volume, ctx.currentTime, 0.02);
    }
    return true;
  }

  @override
  Future<void> apply(AudioEffectSettings settings) async {
    _settings = settings;
    if (_context != null) _applyNow(settings);
  }

  void _applyNow(AudioEffectSettings s) {
    final ctx = _context!;
    final now = ctx.currentTime;
    void glide(web.AudioParam param, double value) =>
        param.setTargetAtTime(value, now, 0.03);

    for (var i = 0; i < _eq.length; i++) {
      glide(_eq[i].gain, i < s.eqGains.length ? s.eqGains[i] : 0);
    }
    glide(_bass.gain, s.bassBoostDb);
    // Exactly 1.0 lets the shifter pass the sound through untouched.
    _pitchParam?.value = _caps.pitch ? s.pitchFactor : 1.0;

    // Equal-power wet/dry mix.
    final mix = s.hasReverb ? s.reverbMix.clamp(0.0, 1.0) : 0.0;
    glide(_dry.gain, math.cos(mix * math.pi / 2));
    glide(_wet.gain, math.sin(mix * math.pi / 2));
    if (s.hasReverb) _updateImpulse(ctx, s);
  }

  /// A decaying stereo noise tail shaped by decay time and room size.
  void _updateImpulse(web.AudioContext ctx, AudioEffectSettings s) {
    final key =
        '${s.reverbType.name}:${s.reverbDecay.toStringAsFixed(2)}:'
        '${s.reverbRoomSize.toStringAsFixed(2)}';
    if (key == _reverbKey) return;
    _reverbKey = key;
    final rate = ctx.sampleRate;
    final decay = s.reverbDecay.clamp(0.2, 8.0);
    final preDelay = 0.004 + s.reverbRoomSize * 0.03;
    final length = ((preDelay + decay) * rate).round();
    final buffer = ctx.createBuffer(2, length, rate);
    final random = math.Random(key.hashCode);
    final start = (preDelay * rate).round();
    for (var channel = 0; channel < 2; channel++) {
      final data = buffer.getChannelData(channel).toDart;
      for (var i = start; i < length; i++) {
        final t = (i - start) / rate;
        // -60 dB at the decay time; bigger rooms sound smoother.
        final envelope = math.exp(-6.9 * t / decay);
        final noise = random.nextDouble() * 2 - 1;
        data[i] = noise * envelope;
      }
      buffer.copyToChannel(data.toJS, channel);
    }
    _reverb.buffer = buffer;
  }

  @override
  Future<void> dispose() async {
    final listener = _listener;
    if (listener != null) {
      web.window.removeEventListener('moneybeats-audio-element', listener);
    }
    await _capsController.close();
    await _context?.close().toDart;
  }
}
