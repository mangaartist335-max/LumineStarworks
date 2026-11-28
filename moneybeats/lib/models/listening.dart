// Listening activity: sessions, events and the rules used to measure them.
//
// A session is one playback attempt of one track. It keeps two clocks apart:
// real elapsed playback time (a monotonic stopwatch, only while audio is
// actually playing) and media content (which parts of the song the engine
// played). At 2x speed, four minutes of song take two minutes of real time,
// and both numbers are stored as they are.
//
// This verifies observable playback, not whether a person is listening.

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Where a session is in its life. The first five are "open" (still being
/// observed); the last three are final.
enum ListeningSessionStatus {
  created,
  active,
  paused,
  buffering,
  interrupted,
  completed,
  skipped,
  finalized;

  bool get isOpen => index <= ListeningSessionStatus.interrupted.index;
  bool get isFinal => !isOpen;

  static ListeningSessionStatus fromName(String? name) =>
      ListeningSessionStatus.values.firstWhere(
        (s) => s.name == name,
        orElse: () => ListeningSessionStatus.finalized,
      );
}

/// Why a session ended the way it did.
enum CompletionReason {
  /// Unique coverage reached the policy threshold.
  thresholdMet('threshold_met'),

  /// The song played to its end, but too little of it was actually heard
  /// (for example after seeking forward).
  reachedEndBelowThreshold('reached_end_below_threshold'),

  /// Another song was chosen before this one met the threshold.
  skipped('skipped'),

  /// Playback stopped (queue cleared, app closed).
  stopped('stopped'),

  /// The session was still open when the app last closed; recovered from its
  /// last checkpoint without crediting any unobserved time.
  recovered('recovered'),

  /// Imported from the Phase 1/2 listening table.
  legacy('legacy');

  const CompletionReason(this.code);
  final String code;

  static CompletionReason? fromCode(String? code) {
    for (final r in values) {
      if (r.code == code) return r;
    }
    return null;
  }
}

/// Kinds of listening event. Only meaningful moments are stored, never every
/// position update.
enum ListeningEventType {
  sessionCreated('session_created'),
  playbackStarted('playback_started'),
  playbackPaused('playback_paused'),
  playbackResumed('playback_resumed'),
  playbackInterrupted('playback_interrupted'),
  playbackStopped('playback_stopped'),
  trackChanged('track_changed'),
  trackCompleted('track_completed'),
  trackReplayed('track_replayed'),
  positionCheckpoint('position_changed'),
  seekPerformed('seek_performed'),
  speedChanged('speed_changed'),
  outputChanged('audio_output_changed'),
  playbackError('playback_error'),
  sessionFinalized('session_finalized');

  const ListeningEventType(this.code);
  final String code;

  static ListeningEventType? fromCode(String? code) {
    for (final t in values) {
      if (t.code == code) return t;
    }
    return null;
  }
}

/// Integrity observations attached to a session. They never stop normal
/// listening statistics; they matter for future reward eligibility, which a
/// trusted server will have to confirm anyway.
abstract final class IntegrityFlag {
  static const duplicateCompletionEvent = 'duplicate_completion_event';
  static const repeatedFinalization = 'repeated_finalization';
  static const positionDiscontinuity = 'position_discontinuity';
  static const seekToEnd = 'seek_to_end';
  static const elapsedMismatch = 'elapsed_mismatch';
  static const clockAdjusted = 'clock_adjusted';
  static const invalidDuration = 'invalid_duration';
  static const observationGap = 'observation_gap';
  static const interrupted = 'interrupted';
  static const recovered = 'recovered';
  static const conflictingSession = 'conflicting_session';
}

/// The measuring rules. Versioned, so stored sessions say which rules they
/// were measured with. These are analytics defaults for testing, not reward
/// rules: a funded campaign will bring its own.
@immutable
class ListeningPolicy {
  const ListeningPolicy({
    this.version = 1,
    this.completionThreshold = 0.9,
    this.minimumRecordedPlayback = const Duration(seconds: 2),
    this.maxObservationGap = const Duration(seconds: 5),
    this.positionTolerance = const Duration(milliseconds: 1500),
    this.elapsedJitterAllowance = const Duration(milliseconds: 250),
    this.positionJitter = const Duration(milliseconds: 50),
    this.checkpointInterval = const Duration(seconds: 15),
    this.endTolerance = const Duration(milliseconds: 1200),
    this.streakMinimumPerDay = const Duration(minutes: 1),
    this.eventRetention = const Duration(days: 30),
    this.maxStoredEvents = 20000,
  });

  static const standard = ListeningPolicy();

  final int version;

  /// Share of the song's unique content that counts as "completed".
  final double completionThreshold;

  /// Sessions shorter than this (and with no content) aren't stored.
  final Duration minimumRecordedPlayback;

  /// Longest wait between two position observations that is still trusted
  /// without further checks.
  final Duration maxObservationGap;

  /// How far the position may differ from what elapsed time and speed
  /// predict before it counts as a jump (seek, loop, glitch).
  final Duration positionTolerance;

  /// Real time credited for a step is never more than the song actually
  /// advanced (divided by the speed) plus this allowance for timing jitter.
  /// Engines can say "playing" a moment before sound flows; that wait isn't
  /// listening.
  final Duration elapsedJitterAllowance;

  /// Tiny backwards steps some engines report while playing; not seeks.
  final Duration positionJitter;

  /// How often an open session is saved while playing.
  final Duration checkpointInterval;

  /// How close to the end counts as "reached the end".
  final Duration endTolerance;

  /// Listening needed on a day for it to count towards a streak.
  final Duration streakMinimumPerDay;

  final Duration eventRetention;
  final int maxStoredEvents;
}

/// Speeds seen during a session, weighted by real playback time.
@immutable
class SpeedSummary {
  const SpeedSummary({
    this.min = 1.0,
    this.max = 1.0,
    this.weightedAverage = 1.0,
  });

  final double min;
  final double max;
  final double weightedAverage;

  bool get isNormal => (min - 1).abs() < 0.001 && (max - 1).abs() < 0.001;

  String toJsonString() => jsonEncode({
    'min': _round(min),
    'max': _round(max),
    'avg': _round(weightedAverage),
  });

  static SpeedSummary fromJsonString(String? text) {
    if (text == null || text.isEmpty) return const SpeedSummary();
    try {
      final map = jsonDecode(text) as Map<String, dynamic>;
      double read(String key) => (map[key] as num?)?.toDouble() ?? 1.0;
      return SpeedSummary(
        min: read('min'),
        max: read('max'),
        weightedAverage: read('avg'),
      );
    } catch (_) {
      return const SpeedSummary();
    }
  }

  static double _round(double v) => (v * 1000).round() / 1000;

  @override
  bool operator ==(Object other) =>
      other is SpeedSummary &&
      other.min == min &&
      other.max == max &&
      other.weightedAverage == weightedAverage;

  @override
  int get hashCode => Object.hash(min, max, weightedAverage);
}

/// One playback attempt of one track, as stored and as shown.
@immutable
class ListeningSession {
  const ListeningSession({
    required this.id,
    required this.trackId,
    required this.trackTitle,
    required this.startedAt,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.policyVersion,
    this.trackArtist,
    this.trackAlbum,
    this.endedAt,
    this.elapsed = Duration.zero,
    this.mediaDuration = Duration.zero,
    this.mediaContentPlayed = Duration.zero,
    this.uniqueContentPlayed = Duration.zero,
    this.completionReason,
    this.speed = const SpeedSummary(),
    this.intervals = const [],
    this.integrityFlags = const {},
    this.position = Duration.zero,
    this.reachedEnd = false,
  });

  final String id;

  /// Null when the song has since been removed from the library; the title
  /// and artist below are kept so history still reads well.
  final String? trackId;
  final String trackTitle;
  final String? trackArtist;
  final String? trackAlbum;

  /// UTC.
  final DateTime startedAt;
  final DateTime? endedAt;

  /// Real time the audio was actually playing (monotonic clock).
  final Duration elapsed;
  final Duration mediaDuration;

  /// Song content the engine played, counting repeats.
  final Duration mediaContentPlayed;

  /// Distinct parts of the song played (repeats counted once).
  final Duration uniqueContentPlayed;
  final ListeningSessionStatus status;
  final CompletionReason? completionReason;
  final SpeedSummary speed;

  /// Played parts of the song as `[start, end)` milliseconds, merged.
  final List<(int, int)> intervals;
  final Set<String> integrityFlags;

  /// Last observed position in the song (live sessions).
  final Duration position;
  final bool reachedEnd;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int policyVersion;

  /// Unique coverage of the song, 0 to 1 (0 when the length is unknown).
  double get completion => mediaDuration <= Duration.zero
      ? 0
      : math.min(
          1,
          uniqueContentPlayed.inMilliseconds / mediaDuration.inMilliseconds,
        );

  double get completionPercentage => (completion * 1000).round() / 10;

  bool get isCompleted => status == ListeningSessionStatus.completed;

  ListeningSession copyWith({
    String? trackTitle,
    DateTime? endedAt,
    Duration? elapsed,
    Duration? mediaDuration,
    Duration? mediaContentPlayed,
    Duration? uniqueContentPlayed,
    ListeningSessionStatus? status,
    CompletionReason? completionReason,
    SpeedSummary? speed,
    List<(int, int)>? intervals,
    Set<String>? integrityFlags,
    Duration? position,
    bool? reachedEnd,
    DateTime? updatedAt,
    bool clearTrack = false,
  }) {
    return ListeningSession(
      id: id,
      trackId: clearTrack ? null : trackId,
      trackTitle: trackTitle ?? this.trackTitle,
      trackArtist: trackArtist,
      trackAlbum: trackAlbum,
      startedAt: startedAt,
      endedAt: endedAt ?? this.endedAt,
      elapsed: elapsed ?? this.elapsed,
      mediaDuration: mediaDuration ?? this.mediaDuration,
      mediaContentPlayed: mediaContentPlayed ?? this.mediaContentPlayed,
      uniqueContentPlayed: uniqueContentPlayed ?? this.uniqueContentPlayed,
      status: status ?? this.status,
      completionReason: completionReason ?? this.completionReason,
      speed: speed ?? this.speed,
      intervals: intervals ?? this.intervals,
      integrityFlags: integrityFlags ?? this.integrityFlags,
      position: position ?? this.position,
      reachedEnd: reachedEnd ?? this.reachedEnd,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      policyVersion: policyVersion,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ListeningSession &&
      other.id == id &&
      other.status == status &&
      other.elapsed == elapsed &&
      other.uniqueContentPlayed == uniqueContentPlayed &&
      other.mediaContentPlayed == mediaContentPlayed &&
      other.position == position &&
      other.mediaDuration == mediaDuration &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    id,
    status,
    elapsed,
    uniqueContentPlayed,
    mediaContentPlayed,
    position,
    mediaDuration,
    updatedAt,
  );

  @override
  String toString() =>
      'ListeningSession($trackTitle, ${status.name}, elapsed $elapsed, '
      'unique $uniqueContentPlayed of $mediaDuration)';
}

/// A meaningful moment in a session.
@immutable
class ListeningEvent {
  const ListeningEvent({
    required this.id,
    required this.sessionId,
    required this.type,
    required this.at,
    required this.elapsedInSession,
    required this.mediaPosition,
    this.speed = 1.0,
    this.processingState,
    this.metadata,
  });

  final String id;
  final String sessionId;
  final ListeningEventType type;

  /// UTC wall-clock time (for display); ordering uses [elapsedInSession].
  final DateTime at;
  final Duration elapsedInSession;
  final Duration mediaPosition;
  final double speed;
  final String? processingState;
  final Map<String, Object?>? metadata;
}

/// What the Activity screen shows about the live session.
enum LiveSessionLabel {
  listening('Listening active'),
  paused('Paused'),
  processing('Processing'),
  completed('Session completed');

  const LiveSessionLabel(this.text);
  final String text;
}

/// The live listening state for the UI.
@immutable
class ListeningActivityState {
  const ListeningActivityState({
    this.current,
    this.historyEnabled = true,
    this.lastFinished,
    this.completionThreshold = 0.9,
  });

  /// The session being observed right now, if any.
  final ListeningSession? current;

  /// The most recently finished session (for "Session completed").
  final ListeningSession? lastFinished;
  final bool historyEnabled;

  /// The policy's completion threshold, for "Session completed".
  final double completionThreshold;

  bool get currentMeetsThreshold {
    final s = current;
    return s != null && s.completion >= completionThreshold;
  }

  LiveSessionLabel? get label {
    final s = current;
    if (s == null) return null;
    if (s.status == ListeningSessionStatus.completed || currentMeetsThreshold) {
      return LiveSessionLabel.completed;
    }
    return switch (s.status) {
      ListeningSessionStatus.active => LiveSessionLabel.listening,
      ListeningSessionStatus.buffering => LiveSessionLabel.processing,
      _ => LiveSessionLabel.paused,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is ListeningActivityState &&
      other.current == current &&
      other.lastFinished?.id == lastFinished?.id &&
      other.historyEnabled == historyEnabled;

  @override
  int get hashCode => Object.hash(current, lastFinished?.id, historyEnabled);
}
