import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/models/collections.dart';
import 'package:moneybeats/models/track.dart';
import 'package:moneybeats/services/playlist_download.dart';

/// A button that saves a playlist's songs as one ZIP file.
class PlaylistDownloadButton extends ConsumerWidget {
  const PlaylistDownloadButton({
    super.key,
    required this.name,
    required this.tracks,
    this.fileName,
    this.color = AppColors.textSecondary,
  });

  final String name;
  final List<Track> tracks;

  /// The ZIP's name, when it should differ from [name] (albums add the artist).
  final String? fileName;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'Download "$name"',
    onPressed: tracks.isEmpty
        ? null
        : () => downloadPlaylist(
            context,
            ref,
            name: name,
            tracks: tracks,
            fileName: fileName,
          ),
    icon: Icon(Icons.download_rounded, color: tracks.isEmpty ? null : color),
  );
}

/// Packs [tracks] into a ZIP with a progress dialog, then saves it.
Future<void> downloadPlaylist(
  BuildContext context,
  WidgetRef ref, {
  required String name,
  required List<Track> tracks,
  String? fileName,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final progress = ValueNotifier<int>(0);
  final downloader = ref.read(playlistDownloaderProvider);
  final saver = ref.read(fileSaverProvider);
  final songs = List<Track>.of(tracks);

  final dialog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text('Getting "$name" ready'),
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (context, done, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(
                value: songs.isEmpty ? null : done / songs.length,
              ),
              const SizedBox(height: 12),
              Text('Packing song $done of ${songs.length}…'),
            ],
          ),
        ),
      ),
    ),
  );

  String message;
  try {
    final bytes = await downloader.buildZip(
      fileName ?? name,
      songs,
      onProgress: (done, _) => progress.value = done,
    );
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    await dialog;
    final saved = await saver.save(
      fileName: PlaylistDownloader.zipName(fileName ?? name),
      bytes: bytes,
      mimeType: 'application/zip',
    );
    message = saved
        ? 'Saved "$name" with ${songs.length == 1 ? '1 song' : '${songs.length} songs'}'
        : '';
  } on PlaylistDownloadException catch (e) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    await dialog;
    message = e.message;
  } catch (e) {
    debugPrint('Playlist download failed: $e');
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    await dialog;
    message = "Couldn't save the download. Try again.";
  } finally {
    progress.dispose();
  }
  if (message.isNotEmpty) {
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }
}

/// "Artist - Album", the usual way album downloads are named.
String albumDownloadName(Album album) {
  final artist = album.artist.trim();
  return artist.isEmpty ? album.title : '$artist - ${album.title}';
}

/// Long-press menu for an album cover, with a download option.
Future<void> showAlbumActions(
  BuildContext context,
  WidgetRef ref,
  Album album,
) async {
  final download = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              album.title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(album.artist),
          ),
          ListTile(
            leading: const Icon(Icons.download_rounded),
            title: const Text('Download album'),
            subtitle: Text(
              album.tracks.length == 1
                  ? '1 song as a ZIP'
                  : '${album.tracks.length} songs as a ZIP',
            ),
            onTap: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (download == true && context.mounted) {
    await downloadPlaylist(
      context,
      ref,
      name: album.title,
      tracks: album.tracks,
      fileName: albumDownloadName(album),
    );
  }
}
