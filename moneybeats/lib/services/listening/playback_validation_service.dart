// Judges playback observations: did the song really progress, was that a
// seek, a loop, or a gap nobody observed? And how does a session end?

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:moneybeats/models/listening.dart';

/// One look at the engine: where the song was, at what monotonic time.
@immutable
class PlaybackObservation {
  const PlaybackObservation({required this.mediaMs, required this.monoMs});

  /// Position in the song.
  final int mediaMs;

  /// Monotonic clock (never jumps with wall-clock changes).
  final int monoMs;
}

enum ProgressKind {
  /// The song moved forward the way elapsed time and speed predict.
  progressed,

  /// The position jumped forward (a seek); the jumped-over part isn't played.
  jumpedForward,

  /// The position went back (a seek back, a restart or a loop).
  jumpedBack,

  /// Nothing moved, or no real time passed.
  stalled,

  /// Too long passed between observations to trust what happened.
  unverifiedGap,
}

/// What one pair of observations means.
@immutable
class ProgressAssessment {
  const ProgressAssessment({
    required this.kind,
    this.playedFromMs,
    this.playedToMs,
    this.elapsedCreditMs = 0,
    this.flag,
  });

  final ProgressKind kind;

  /// The song content verified as played, if any.
  final int? playedFromMs;
  final int? playedToMs;

  /// Real playback time to credit for this step.
  final int elapsedCreditMs;
  final String? flag;

  int get playedMs => playedFromMs == null
      ? 0
      : (playedToMs! - playedFromMs!).clamp(0, 1 << 31);
}

/// How a session came to an end.
enum SessionEnd {
  /// The listener picked another song.
  userChangedTrack,

  /// The queue moved on by itself after the song finished.
  autoAdvanced,

  /// The same song started again (repeat one, or played again).
  replayed,

  /// Playback stopped: queue cleared, app closing.
  stopped,

  /// Found open at startup; closed from its last checkpoint.
  recovered,
}

/// The final status of a session and why.
@immutable
class SessionOutcome {
  const SessionOutcome(this.status, this.reason);
  final ListeningSessionStatus status;
  final CompletionReason reason;
}

class PlaybackValidationService {
  const PlaybackValidationService([this.policy = ListeningPolicy.standard]);

  final ListeningPolicy policy;

  /// Compares two consecutive observations taken while audio was playing at
  /// [speed].
  ProgressAssessment assess(
    PlaybackObservation previous,
    PlaybackObservation next, {
    required double speed,
  }) {
    final dt = next.monoMs - previous.monoMs;
    if (dt <= 0) return const ProgressAssessment(kind: ProgressKind.stalled);
    final advance = next.mediaMs - previous.mediaMs;
    if (advance < 0 && -advance <= policy.positionJitter.inMilliseconds) {
      // Position jitter, not a seek.
      return const ProgressAssessment(kind: ProgressKind.stalled);
    }
    final expected = dt * speed;
    final tolerance = policy.positionTolerance.inMilliseconds + expected * 0.1;
    final consistent = advance >= 0 && (advance - expected).abs() <= tolerance;
    final withinGap = dt <= policy.maxObservationGap.inMilliseconds;

    if (consistent) {
      if (!withinGap) {
        // A long quiet spell is only trusted if the engine's own position
        // moved almost exactly as real time and speed predict.
        final tight =
            (advance - expected).abs() <= math.max(250, expected * 0.05);
        if (!tight) {
          return const ProgressAssessment(
            kind: ProgressKind.unverifiedGap,
            flag: IntegrityFlag.observationGap,
          );
        }
      }
      if (advance == 0) {
        return const ProgressAssessment(kind: ProgressKind.stalled);
      }
      // Stopwatch time, but never more than the song actually advanced.
      final heard =
          (advance / speed).round() +
          policy.elapsedJitterAllowance.inMilliseconds;
      return ProgressAssessment(
        kind: ProgressKind.progressed,
        playedFromMs: previous.mediaMs,
        playedToMs: next.mediaMs,
        elapsedCreditMs: math.min(dt, heard),
      );
    }

    if (!withinGap) {
      return const ProgressAssessment(
        kind: ProgressKind.unverifiedGap,
        flag: IntegrityFlag.observationGap,
      );
    }
    // A jump. None of the song between the two positions is counted as
    // heard, and at most a moment of real time (a jump's duration can't be
    // trusted as playback).
    return ProgressAssessment(
      kind: advance > 0 ? ProgressKind.jumpedForward : ProgressKind.jumpedBack,
      elapsedCreditMs: math.min(
        dt,
        policy.elapsedJitterAllowance.inMilliseconds,
      ),
      flag: IntegrityFlag.positionDiscontinuity,
    );
  }

  /// Whether [positionMs] is at the end of a song of [durationMs].
  bool isAtEnd(int positionMs, int durationMs) =>
      durationMs > 0 &&
      positionMs >= durationMs - policy.endTolerance.inMilliseconds;

  bool meetsThreshold(ListeningSession session) =>
      session.mediaDuration > Duration.zero &&
      session.completion >= policy.completionThreshold;

  /// The final status for a session that ended by [end].
  SessionOutcome outcome(ListeningSession session, SessionEnd end) {
    if (meetsThreshold(session)) {
      return const SessionOutcome(
        ListeningSessionStatus.completed,
        CompletionReason.thresholdMet,
      );
    }
    if (session.reachedEnd) {
      return const SessionOutcome(
        ListeningSessionStatus.skipped,
        CompletionReason.reachedEndBelowThreshold,
      );
    }
    return switch (end) {
      SessionEnd.userChangedTrack ||
      SessionEnd.autoAdvanced ||
      SessionEnd.replayed => const SessionOutcome(
        ListeningSessionStatus.skipped,
        CompletionReason.skipped,
      ),
      SessionEnd.stopped => const SessionOutcome(
        ListeningSessionStatus.finalized,
        CompletionReason.stopped,
      ),
      SessionEnd.recovered => const SessionOutcome(
        ListeningSessionStatus.finalized,
        CompletionReason.recovered,
      ),
    };
  }

  /// Integrity checks over a whole session. Returns the session's flags plus
  /// anything found here. Ordinary listening is never blocked by these.
  Set<String> validate(ListeningSession session) {
    final flags = {...session.integrityFlags};
    if (session.mediaDuration <= Duration.zero) {
      flags.add(IntegrityFlag.invalidDuration);
    }
    // Content can't outrun real time by more than the fastest speed allows.
    final maxSpeed = math.max(session.speed.max, 1.0);
    final allowed = session.elapsed.inMilliseconds * maxSpeed * 1.15 + 2000;
    if (session.mediaContentPlayed.inMilliseconds > allowed) {
      flags.add(IntegrityFlag.elapsedMismatch);
    }
    if (session.reachedEnd && !meetsThreshold(session)) {
      flags.add(IntegrityFlag.seekToEnd);
    }
    return flags;
  }

  /// Whether the wall clock moved differently from the monotonic clock by
  /// more than a minute (manual changes, time zone or sync jumps).
  bool clockAdjusted({required int wallDeltaMs, required int monoDeltaMs}) =>
      (wallDeltaMs - monoDeltaMs).abs() > 60000;
}
