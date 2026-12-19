// The Listening Intelligence Engine: one source of truth for listening
// activity, wired straight into the single audio engine (so it keeps working
// on every screen, in the background and from lock-screen controls).
//
// For each playback attempt of a track it keeps a session with:
// * real elapsed playback time, from a monotonic clock, credited only for
//   stretches where the engine was playing and its position moved the way
//   time and speed predict;
// * the song content played, as merged intervals: seeking forward doesn't
//   count the skipped part, replaying a part doesn't count it twice;
// * a status (created, active, paused, buffering, interrupted, completed,
//   skipped, finalized), meaningful events, and integrity notes.
//
// It verifies observable playback, not attention.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/models/playback.dart';
import 'package:moneybeats/models/track.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/repositories/settings_repository.dart';
import 'package:moneybeats/repositories/track_repository.dart';
import 'package:moneybeats/services/audio_service.dart';
import 'package:moneybeats/services/listening/coverage_map.dart';
import 'package:moneybeats/services/listening/playback_validation_service.dart';
import 'package:rxdart/rxdart.dart';
import 'package:uuid/uuid.dart';

/// A clock that only moves forward, unaffected by wall-clock changes.
abstract class MonotonicClock {
  int get nowMs;
}

/// [Stopwatch]-based monotonic time.
class StopwatchClock implements MonotonicClock {
  StopwatchClock() : _watch = Stopwatch()..start();
  final Stopwatch _watch;

  @override
  int get nowMs => _watch.elapsedMilliseconds;
}

/// The mutable state of the session being observed.
class _LiveSession {
  _LiveSession({
    required this.id,
    required this.track,
    required this.startedAt,
    required this.durationMs,
    required this.recordable,
    required this.monoAtStart,
    required this.wallAtStart,
  });

  final String id;
  Track track;
  final DateTime startedAt;
  int durationMs;

  /// False when history is off (or was cleared mid-session).
  bool recordable;

  ListeningSessionStatus status = ListeningSessionStatus.created;
  final coverage = CoverageMap();
  int elapsedMs = 0;
  int contentMs = 0;
  int positionMs = 0;

  /// Furthest point reached by verified playback (not by seeking).
  int furthestPlayedMs = 0;
  bool reachedEnd = false;
  bool endEventSeen = false;
  bool finalized = false;
  bool persisted = false;
  bool countedPlay = false;
  bool seekAnnounced = false;
  final flags = <String>{};

  double speedMin = double.infinity;
  double speedMax = 0;
  double speedWeighted = 0;

  PlaybackObservation? lastObservation;
  int lastCheckpointElapsed = 0;
  final int monoAtStart;
  final int wallAtStart;
  int? lastClockCheckMono;
  int? lastClockCheckWall;
  final pendingEvents = <ListeningEvent>[];
}

class ListeningActivityService {
  ListeningActivityService({
    required this._player,
    required this._tracks,
    required this._sessions,
    required this._settings,
    this.policy = ListeningPolicy.standard,
    MonotonicClock? monotonic,
    DateTime Function()? wallClock,
    Uuid? uuid,
  }) : _validation = PlaybackValidationService(policy),
       _mono = monotonic ?? StopwatchClock(),
       _wall = wallClock ?? DateTime.now,
       _uuid = uuid ?? const Uuid();

  static const historyEnabledKey = 'listening.historyEnabled';

  final AudioPlayerService _player;
  final TrackRepository _tracks;
  final ListeningSessionRepository _sessions;
  final SettingsRepository _settings;
  final ListeningPolicy policy;
  final PlaybackValidationService _validation;
  final MonotonicClock _mono;
  final DateTime Function() _wall;
  final Uuid _uuid;

  final _subscriptions = <StreamSubscription<Object?>>[];
  final _state = BehaviorSubject<ListeningActivityState>.seeded(
    const ListeningActivityState(),
  );

  _LiveSession? _live;
  ListeningSession? _lastFinished;
  bool _historyEnabled = true;
  bool _started = false;

  /// Database writes run one at a time, in order.
  Future<void> _writes = Future.value();

  ListeningActivityState get state => _state.value;
  Stream<ListeningActivityState> get stateStream => _state.stream;
  bool get historyEnabled => _historyEnabled;

  DateTime _nowUtc() => _wall().toUtc();

  // ------------------------------------------------------------ lifecycle

  /// Recovers sessions left open by the last run, then starts observing.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      _historyEnabled =
          (await _settings.getString(historyEnabledKey)) != 'false';
      await _recoverOpenSessions();
      await _sessions.pruneEvents(
        now: _nowUtc(),
        keep: policy.eventRetention,
        maxEvents: policy.maxStoredEvents,
      );
    } catch (e) {
      debugPrint('Listening history could not be prepared: $e');
    }
    _emit();

    _subscriptions
      ..add(_player.queueStream.listen(_onQueue))
      ..add(_player.statusStream.listen(_onStatus))
      ..add(_player.positionStream.listen((p) => _observe(p.position)))
      ..add(_player.lifecycleStream.listen(_onLifecycle))
      ..add(_player.errorStream.listen(_onError));
  }

  /// Closes sessions found open at startup, using only what their last
  /// checkpoint observed. Unobserved time is never credited.
  Future<void> _recoverOpenSessions() async {
    for (final open in await _sessions.openSessions()) {
      final tooShort =
          open.elapsed < policy.minimumRecordedPlayback &&
          open.uniqueContentPlayed < policy.minimumRecordedPlayback;
      if (tooShort) {
        // Nothing meaningful was observed before the app stopped.
        await _sessions.deleteSession(open.id);
        continue;
      }
      final recovered = open.copyWith(
        integrityFlags: {...open.integrityFlags, IntegrityFlag.recovered},
      );
      final outcome = _validation.outcome(recovered, SessionEnd.recovered);
      await _sessions.finalize(
        recovered.copyWith(
          status: outcome.status,
          completionReason: outcome.reason,
          endedAt: open.updatedAt,
          integrityFlags: _validation.validate(recovered),
        ),
      );
    }
  }

  /// Finalizes the current session (app closing) and stops observing.
  Future<void> dispose() async {
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _end(SessionEnd.stopped);
    await _writes;
    await _state.close();
  }

  /// Waits for pending database writes (tests, shutdown).
  Future<void> flush() => _writes;

  // ------------------------------------------------------- privacy controls

  /// Turns listening history on or off. When off, nothing is stored; the
  /// live session still shows on the Activity screen.
  Future<void> setHistoryEnabled(bool enabled) async {
    _historyEnabled = enabled;
    await _settings.setString(historyEnabledKey, enabled ? 'true' : 'false');
    final live = _live;
    if (live != null && !enabled) live.recordable = false;
    _emit();
  }

  /// Deletes all listening history and statistics. The song playing now
  /// isn't recorded either.
  Future<void> clearHistory() async {
    _live?.recordable = false;
    _lastFinished = null;
    await _enqueue(_sessions.clearAll);
    _emit();
  }

  // ---------------------------------------------------------- engine input

  void _onQueue(QueueState queue) {
    final track = queue.currentTrack;
    final live = _live;
    if (track == null) {
      if (live != null) _end(SessionEnd.stopped);
      return;
    }
    if (live != null && live.track.id == track.id) {
      // Same song: pick up details such as an exact length found later.
      live.track = track;
      if (track.duration > Duration.zero) {
        live.durationMs = track.duration.inMilliseconds;
      }
      return;
    }
    if (live != null) {
      _end(
        live.reachedEnd || live.endEventSeen
            ? SessionEnd.autoAdvanced
            : SessionEnd.userChangedTrack,
      );
    }
    _begin(track, replay: false);
  }

  void _onStatus(PlaybackStatus status) {
    var live = _live;
    if (live == null) {
      // Played again after the queue finished, or the first play of a
      // restored queue.
      final track = _player.queue.currentTrack;
      if (track == null || !status.isActuallyPlaying) return;
      live = _begin(track, replay: _lastFinished?.trackId == track.id);
    }
    if (live.finalized) return;

    if (status.phase == PlaybackPhase.completed) {
      // The queue played to its end.
      if (live.status == ListeningSessionStatus.active) {
        _observe(_player.positionState.position, allowReplay: false);
      }
      _creditTail(live);
      live.reachedEnd = true;
      _end(SessionEnd.autoAdvanced);
      _emit();
      return;
    }

    final next = status.phase == PlaybackPhase.completed
        ? ListeningSessionStatus.paused
        : status.isActuallyPlaying
        ? ListeningSessionStatus.active
        : (status.playing && status.isBusy)
        ? ListeningSessionStatus.buffering
        : ListeningSessionStatus.paused;

    if (live.status == ListeningSessionStatus.active &&
        next != ListeningSessionStatus.active) {
      // Credit the last stretch up to this moment before stopping the clock.
      _observe(_player.positionState.position, allowReplay: false);
      live.lastObservation = null;
    }

    final previous = live.status;
    if (next == ListeningSessionStatus.active &&
        previous != ListeningSessionStatus.active &&
        previous != ListeningSessionStatus.created &&
        _playedToEnd(live) &&
        _player.positionState.position.inMilliseconds < 3000) {
      // Some engines pass through buffering when a song loops (repeat one):
      // sound starting again from the top after the end is a new session.
      _restart(live, _player.positionState.position.inMilliseconds);
      return;
    }
    if (next != previous) {
      live.status = next;
      if (next == ListeningSessionStatus.active) {
        live.lastObservation = PlaybackObservation(
          mediaMs: _player.positionState.position.inMilliseconds,
          monoMs: _mono.nowMs,
        );
        _event(
          live,
          previous == ListeningSessionStatus.created
              ? ListeningEventType.playbackStarted
              : ListeningEventType.playbackResumed,
        );
        _countPlay(live);
        _persist(live);
      } else if (next == ListeningSessionStatus.paused &&
          previous != ListeningSessionStatus.interrupted) {
        _event(live, ListeningEventType.playbackPaused);
        _checkpoint(live);
      }
    }

    _emit();
  }

  /// The engine reports a song finished a moment after its last position
  /// report. If it was playing right up to then, the short remaining tail
  /// (at most the position tolerance) was heard too.
  void _creditTail(_LiveSession live) {
    final playing =
        live.status == ListeningSessionStatus.active ||
        live.status == ListeningSessionStatus.buffering;
    final gap = live.durationMs - live.positionMs;
    if (!playing || live.durationMs <= 0 || gap <= 0) return;
    if (gap > policy.positionTolerance.inMilliseconds) return;
    final speed = _player.speed;
    live.coverage.add(live.positionMs, live.durationMs);
    live.contentMs += gap;
    _addElapsed(live, (gap / speed).round(), speed);
    live.positionMs = live.durationMs;
    live.lastObservation = null;
  }

  void _onLifecycle(PlaybackLifecycleEvent event) {
    final live = _live;
    if (live == null || live.finalized) return;
    switch (event.type) {
      case PlaybackLifecycleType.seeked:
        live.seekAnnounced = true;
        _event(
          live,
          ListeningEventType.seekPerformed,
          metadata: {
            'fromMs': live.positionMs,
            'toMs': event.position.inMilliseconds,
          },
        );
      case PlaybackLifecycleType.speedChanged:
        _event(
          live,
          ListeningEventType.speedChanged,
          metadata: {'speed': event.speed},
        );
      case PlaybackLifecycleType.trackCompleted:
        if (event.trackId != null && event.trackId != live.track.id) return;
        if (live.endEventSeen) {
          live.flags.add(IntegrityFlag.duplicateCompletionEvent);
          return;
        }
        live.endEventSeen = true;
        if (_playedToEnd(live) && live.positionMs < 3000) {
          // The engine reported the loop after the position had already
          // gone back to the start (repeat one): a new session.
          live.reachedEnd = true;
          _event(live, ListeningEventType.trackCompleted);
          _restart(live, live.positionMs);
          return;
        }
        _creditTail(live);
        // The song reached its end; coverage decides whether it counts as
        // completed or skipped.
        live.reachedEnd = true;
        _event(live, ListeningEventType.trackCompleted);
      case PlaybackLifecycleType.interrupted:
        live.flags.add(IntegrityFlag.interrupted);
        if (live.status == ListeningSessionStatus.active) {
          _observe(_player.positionState.position);
          live.lastObservation = null;
        }
        live.status = ListeningSessionStatus.interrupted;
        _event(live, ListeningEventType.playbackInterrupted);
        _checkpoint(live);
        _emit();
      case PlaybackLifecycleType.outputChanged:
        _event(live, ListeningEventType.outputChanged);
      case PlaybackLifecycleType.stopped:
        _end(SessionEnd.stopped);
      case PlaybackLifecycleType.started ||
          PlaybackLifecycleType.paused ||
          PlaybackLifecycleType.resumed ||
          PlaybackLifecycleType.trackChanged ||
          PlaybackLifecycleType.queueCompleted:
        // Covered by the status and queue streams.
        break;
    }
  }

  void _onError(PlaybackError error) {
    final live = _live;
    if (live == null || live.finalized) return;
    _event(
      live,
      ListeningEventType.playbackError,
      metadata: {'message': error.message},
    );
  }

  // ----------------------------------------------------------- observation

  bool _atEnd(_LiveSession live, int positionMs) =>
      _validation.isAtEnd(positionMs, live.durationMs);

  /// One look at where the song is. Only credits time and content while the
  /// session is active, through [PlaybackValidationService].
  void _observe(Duration position, {bool allowReplay = true}) {
    final live = _live;
    if (live == null || live.finalized) return;
    final media = position.inMilliseconds;
    final now = _mono.nowMs;
    final current = PlaybackObservation(mediaMs: media, monoMs: now);
    final previous = live.lastObservation;
    if (live.status != ListeningSessionStatus.active || previous == null) {
      live.positionMs = media;
      if (live.status == ListeningSessionStatus.active) {
        live.lastObservation = current;
      }
      return;
    }

    final speed = _player.speed;
    final step = _validation.assess(previous, current, speed: speed);

    // A jump back to the start after playing to the end is the song starting
    // again (repeat one): that's a new listening session.
    if (allowReplay &&
        step.kind == ProgressKind.jumpedBack &&
        _playedToEnd(live) &&
        media < 3000) {
      _addElapsed(live, step.elapsedCreditMs, speed);
      // Move the baseline on, so ending the session adds nothing twice.
      live.lastObservation = current;
      _restart(live, media);
      return;
    }

    _addElapsed(live, step.elapsedCreditMs, speed);
    final from = step.playedFromMs;
    final to = step.playedToMs;
    if (from != null && to != null) {
      final end = live.durationMs > 0 ? math.min(to, live.durationMs) : to;
      if (end > from) {
        live.coverage.add(from, end);
        live.contentMs += end - from;
      }
      if (_atEnd(live, to)) live.reachedEnd = true;
      if (to > live.furthestPlayedMs) live.furthestPlayedMs = to;
    }
    final flag = step.flag;
    if (flag != null) {
      final announcedSeek =
          flag == IntegrityFlag.positionDiscontinuity && live.seekAnnounced;
      if (!announcedSeek) live.flags.add(flag);
    }
    if (step.kind == ProgressKind.jumpedForward ||
        step.kind == ProgressKind.jumpedBack) {
      live.seekAnnounced = false;
    }
    live.positionMs = media;
    live.lastObservation = current;

    if (live.elapsedMs - live.lastCheckpointElapsed >=
        policy.checkpointInterval.inMilliseconds) {
      _checkpoint(live);
    }
    _emit();
  }

  /// Whether verified playback got to (or very near) the end of the song.
  bool _playedToEnd(_LiveSession live) =>
      live.reachedEnd ||
      (live.durationMs > 0 &&
          live.furthestPlayedMs >=
              live.durationMs - policy.positionTolerance.inMilliseconds);

  /// The song started again after reaching its end: close this session and
  /// open a new one for the same track, already playing from [mediaMs].
  void _restart(_LiveSession live, int mediaMs) {
    _end(SessionEnd.replayed);
    final replay = _begin(live.track, replay: true);
    if (replay.status != ListeningSessionStatus.active) {
      replay.status = ListeningSessionStatus.active;
      _event(replay, ListeningEventType.playbackStarted);
      _countPlay(replay);
      _persist(replay);
    }
    replay.lastObservation = PlaybackObservation(
      mediaMs: mediaMs,
      monoMs: _mono.nowMs,
    );
    replay.positionMs = mediaMs;
    _emit();
  }

  void _addElapsed(_LiveSession live, int ms, double speed) {
    if (ms <= 0) return;
    live.elapsedMs += ms;
    live.speedWeighted += ms * speed;
    live.speedMin = math.min(live.speedMin, speed);
    live.speedMax = math.max(live.speedMax, speed);
  }

  // --------------------------------------------------------- session edges

  _LiveSession _begin(Track track, {required bool replay}) {
    final live = _LiveSession(
      id: _uuid.v4(),
      track: track,
      startedAt: _nowUtc(),
      durationMs: track.duration.inMilliseconds,
      recordable: _historyEnabled,
      monoAtStart: _mono.nowMs,
      wallAtStart: _wall().millisecondsSinceEpoch,
    );
    if (live.durationMs <= 0) live.flags.add(IntegrityFlag.invalidDuration);
    _live = live;
    _event(live, ListeningEventType.sessionCreated);
    _event(
      live,
      replay
          ? ListeningEventType.trackReplayed
          : ListeningEventType.trackChanged,
    );
    if (_player.status.isActuallyPlaying) {
      live.status = ListeningSessionStatus.active;
      _event(live, ListeningEventType.playbackStarted);
      _countPlay(live);
      _persist(live);
    }
    _emit();
    return live;
  }

  void _countPlay(_LiveSession live) {
    if (live.countedPlay) return;
    live.countedPlay = true;
    final id = live.track.id;
    unawaited(
      _tracks
          .markPlayed(id, _wall())
          .catchError((Object e) => debugPrint('Could not record play: $e')),
    );
  }

  /// Ends the current session. Safe to call more than once.
  void _end(SessionEnd end) {
    final live = _live;
    if (live == null) return;
    if (live.finalized) {
      live.flags.add(IntegrityFlag.repeatedFinalization);
      return;
    }
    if (live.status == ListeningSessionStatus.active) {
      try {
        // A last look; never treated as a restart of the song.
        _observe(_player.positionState.position, allowReplay: false);
      } catch (_) {
        // The engine is already gone (app closing).
      }
    }
    live.finalized = true;
    _live = null;

    final snapshot = _snapshot(live);
    final outcome = _validation.outcome(snapshot, end);
    final finished = snapshot.copyWith(
      status: outcome.status,
      completionReason: outcome.reason,
      endedAt: _nowUtc(),
      integrityFlags: _validation.validate(snapshot),
    );
    _event(
      live,
      ListeningEventType.sessionFinalized,
      metadata: {'status': outcome.status.name, 'reason': outcome.reason.code},
    );

    final tooShort =
        finished.elapsed < policy.minimumRecordedPlayback &&
        finished.uniqueContentPlayed < policy.minimumRecordedPlayback;
    if (!tooShort) _lastFinished = finished;

    if (live.recordable && !tooShort) {
      final events = List.of(live.pendingEvents);
      live.pendingEvents.clear();
      _enqueue(() async {
        final stored = await _sessions.finalize(finished);
        if (stored) await _sessions.addEvents(events);
      });
    } else if (live.persisted) {
      // A brief skip: nothing worth keeping.
      _enqueue(() => _sessions.deleteSession(live.id));
    }
    _emit();
  }

  void _persist(_LiveSession live) {
    if (live.persisted || !live.recordable) return;
    live.persisted = true;
    _checkpoint(live, force: true);
  }

  void _checkpoint(_LiveSession live, {bool force = false}) {
    if (!live.recordable || (!live.persisted && !force)) return;
    live.lastCheckpointElapsed = live.elapsedMs;
    _checkClock(live);
    final snapshot = _snapshot(live);
    _event(live, ListeningEventType.positionCheckpoint);
    final events = List.of(live.pendingEvents);
    live.pendingEvents.clear();
    _enqueue(() async {
      await _sessions.saveCheckpoint(snapshot);
      await _sessions.addEvents(events);
    });
  }

  /// Notes wall-clock jumps (manual time changes, time zone or sync).
  void _checkClock(_LiveSession live) {
    final mono = _mono.nowMs;
    final wall = _wall().millisecondsSinceEpoch;
    final lastMono = live.lastClockCheckMono ?? live.monoAtStart;
    final lastWall = live.lastClockCheckWall ?? live.wallAtStart;
    if (_validation.clockAdjusted(
      wallDeltaMs: wall - lastWall,
      monoDeltaMs: mono - lastMono,
    )) {
      live.flags.add(IntegrityFlag.clockAdjusted);
    }
    live.lastClockCheckMono = mono;
    live.lastClockCheckWall = wall;
  }

  ListeningSession _snapshot(_LiveSession live) {
    final now = _nowUtc();
    final duration = live.durationMs;
    final unique = live.coverage.coveredWithin(duration);
    final average = live.elapsedMs > 0
        ? live.speedWeighted / live.elapsedMs
        : _player.speed;
    return ListeningSession(
      id: live.id,
      trackId: live.track.id,
      trackTitle: live.track.title,
      trackArtist: live.track.artist,
      trackAlbum: live.track.album,
      startedAt: live.startedAt,
      elapsed: Duration(milliseconds: live.elapsedMs),
      mediaDuration: Duration(milliseconds: math.max(0, duration)),
      mediaContentPlayed: Duration(milliseconds: live.contentMs),
      uniqueContentPlayed: Duration(milliseconds: unique),
      status: live.status,
      speed: SpeedSummary(
        min: live.speedMin.isFinite ? live.speedMin : _player.speed,
        max: live.speedMax > 0 ? live.speedMax : _player.speed,
        weightedAverage: average,
      ),
      intervals: live.coverage.intervals,
      integrityFlags: {...live.flags},
      position: Duration(milliseconds: live.positionMs),
      reachedEnd: live.reachedEnd,
      createdAt: live.startedAt,
      updatedAt: now,
      policyVersion: policy.version,
    );
  }

  void _event(
    _LiveSession live,
    ListeningEventType type, {
    Map<String, Object?>? metadata,
  }) {
    if (!live.recordable) return;
    live.pendingEvents.add(
      ListeningEvent(
        id: _uuid.v4(),
        sessionId: live.id,
        type: type,
        at: _nowUtc(),
        elapsedInSession: Duration(milliseconds: live.elapsedMs),
        mediaPosition: Duration(milliseconds: live.positionMs),
        speed: _player.speed,
        processingState: live.status.name,
        metadata: metadata,
      ),
    );
    // Bounded memory even if a session is never persisted.
    if (live.pendingEvents.length > 200) live.pendingEvents.removeAt(0);
  }

  Future<void> _enqueue(Future<void> Function() write) {
    final next = _writes.then((_) => write()).catchError((Object e) {
      debugPrint('Could not save listening activity: $e');
    });
    _writes = next;
    return next;
  }

  void _emit() {
    if (_state.isClosed) return;
    final live = _live;
    final next = ListeningActivityState(
      current: live == null ? null : _snapshot(live),
      lastFinished: _lastFinished,
      historyEnabled: _historyEnabled,
      completionThreshold: policy.completionThreshold,
    );
    _state.add(next);
  }
}
