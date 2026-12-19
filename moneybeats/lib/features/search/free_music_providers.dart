import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/services/free_music/internet_archive.dart';
import 'package:moneybeats/services/import_service.dart';

/// Where Search looks: the person's own library, or free music online.
enum SearchSource { library, freeMusic }

class SearchSourceNotifier extends Notifier<SearchSource> {
  @override
  SearchSource build() => SearchSource.library;

  void set(SearchSource source) => state = source;
}

final searchSourceProvider =
    NotifierProvider<SearchSourceNotifier, SearchSource>(
      SearchSourceNotifier.new,
    );

final internetArchiveClientProvider = Provider<InternetArchiveClient>((ref) {
  final client = InternetArchiveClient();
  ref.onDispose(client.close);
  return client;
});

/// Free albums matching a search (sent once the person stops typing).
final freeMusicResultsProvider = FutureProvider.autoDispose
    .family<List<FreeMusicAlbum>, String>(
      (ref, query) => ref.watch(internetArchiveClientProvider).search(query),
    );

/// A free album's tracks and license.
final freeMusicAlbumProvider = FutureProvider.autoDispose
    .family<FreeMusicAlbumDetails, String>(
      (ref, identifier) =>
          ref.watch(internetArchiveClientProvider).album(identifier),
    );

/// How a free track's download is going.
@immutable
sealed class FreeMusicDownload {
  const FreeMusicDownload();
}

class FreeMusicDownloading extends FreeMusicDownload {
  const FreeMusicDownloading();
}

/// The song is in the library (just added, or it was already there).
class FreeMusicInLibrary extends FreeMusicDownload {
  const FreeMusicInLibrary(this.trackId, {this.alreadyHad = false});
  final String trackId;
  final bool alreadyHad;
}

class FreeMusicFailed extends FreeMusicDownload {
  const FreeMusicFailed(this.message);
  final String message;
}

/// Downloads free tracks and imports them into the library, one at a time.
class FreeMusicDownloads extends Notifier<Map<String, FreeMusicDownload>> {
  @override
  Map<String, FreeMusicDownload> build() => const {};

  FreeMusicDownload? statusOf(FreeMusicTrack track) => state[track.key];

  /// Album covers, fetched once per album and shared by its songs.
  final _covers = <String, Future<ImportArtwork?>>{};

  Future<ImportArtwork?> _coverFor(FreeMusicAlbumDetails details) =>
      _covers[details.album.identifier] ??= ref
          .read(internetArchiveClientProvider)
          .downloadCover(details)
          .then((bytes) => bytes == null ? null : ImportArtwork(bytes))
          .catchError((Object _) => null);

  void _set(String key, FreeMusicDownload status) {
    if (ref.mounted) state = {...state, key: status};
  }

  /// Downloads [track] and adds it to the library. Returns its status.
  Future<FreeMusicDownload> download(
    FreeMusicAlbumDetails details,
    FreeMusicTrack track,
  ) async {
    final current = state[track.key];
    if (current is FreeMusicDownloading || current is FreeMusicInLibrary) {
      return current!;
    }
    _set(track.key, const FreeMusicDownloading());
    FreeMusicDownload result;
    try {
      final cover = _coverFor(details);
      final bytes = await ref
          .read(internetArchiveClientProvider)
          .download(track, server: details.server, dir: details.dir);
      final importer = ref.read(musicImportServiceProvider);
      final artwork = await cover;
      final imported = await importer.importOne(
        BytesImportSource(track.importName, bytes),
        fallbackArtwork: artwork,
      );
      if (imported != null) {
        result = FreeMusicInLibrary(imported.id);
      } else {
        // Already in the library: find it by its content.
        final hash = sha1.convert(bytes).toString();
        final tracks = await ref.read(trackRepositoryProvider).getAll();
        final existing = tracks.where((t) => t.contentHash == hash).firstOrNull;
        result = existing == null
            ? const FreeMusicFailed("Couldn't add that song. Try again.")
            : FreeMusicInLibrary(existing.id, alreadyHad: true);
        // Songs added before covers were saved get the album's cover now.
        if (existing != null && artwork != null) {
          await importer.addArtworkIfMissing(existing.id, artwork);
        }
      }
    } on FreeMusicException catch (e) {
      result = FreeMusicFailed(e.message);
    } on ImportRejected catch (e) {
      result = FreeMusicFailed(e.message);
    } catch (e) {
      debugPrint('Free music import failed: $e');
      result = const FreeMusicFailed("Couldn't add that song. Try again.");
    }
    _set(track.key, result);
    return result;
  }

  /// Downloads every track on the album that isn't in the library yet.
  /// Returns the ids of all of the album's songs now in the library.
  Future<List<String>> downloadAll(FreeMusicAlbumDetails details) async {
    final ids = <String>[];
    for (final track in details.tracks) {
      if (!ref.mounted) break;
      final status = await download(details, track);
      if (status is FreeMusicInLibrary) ids.add(status.trackId);
    }
    return ids;
  }
}

final freeMusicDownloadsProvider =
    NotifierProvider<FreeMusicDownloads, Map<String, FreeMusicDownload>>(
      FreeMusicDownloads.new,
    );
