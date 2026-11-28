import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/features/library/library_providers.dart';
import 'package:moneybeats/models/track.dart';
import 'package:moneybeats/services/playback_session_keeper.dart';

/// Connects the long-lived services once the app starts:
///
/// * restores the last playback session after the library loads,
/// * keeps queued tracks in sync with library edits (favourites, lengths),
/// * stores exact durations discovered by the audio engine,
/// * starts listening activity tracking and saves the session as you listen.
class PlaybackCoordinator {
  PlaybackCoordinator(this._ref);

  final Ref _ref;
  PlaybackSessionKeeper? _keeper;
  StreamSubscription<Object?>? _durationSub;
  bool _restored = false;

  void start() {
    final player = _ref.read(audioPlayerServiceProvider);

    // Listening activity is tracked by its own long-lived service, attached
    // to the same audio engine. Reading it starts it.
    _ref.read(listeningActivityServiceProvider);

    final keeper = _keeper = PlaybackSessionKeeper(
      player: player,
      settings: _ref.read(settingsRepositoryProvider),
    );

    _durationSub = player.resolvedDurationStream.listen((resolved) {
      unawaited(
        _ref
            .read(trackRepositoryProvider)
            .updateDuration(resolved.trackId, resolved.duration)
            .catchError(
              (Object e) => debugPrint('Could not store duration: $e'),
            ),
      );
    });

    _ref.listen<AsyncValue<List<Track>>>(libraryProvider, (previous, next) {
      final tracks = next.value;
      if (tracks == null) return;
      player.updateTracks(tracks);
      if (!_restored) {
        _restored = true;
        unawaited(keeper.restore(tracks).whenComplete(keeper.start));
      }
    }, fireImmediately: true);
  }

  Future<void> dispose() async {
    _keeper?.stopTimers();
    await _durationSub?.cancel();
    // The session is already saved on every queue change, on pause and every
    // few seconds while playing, so nothing needs writing here.
    await _keeper?.dispose();
  }
}

final playbackCoordinatorProvider = Provider<PlaybackCoordinator>((ref) {
  final coordinator = PlaybackCoordinator(ref)..start();
  ref.onDispose(coordinator.dispose);
  return coordinator;
});
