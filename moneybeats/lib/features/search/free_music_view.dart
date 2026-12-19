// Free music in Search: albums from the Internet Archive that artists shared
// under Creative Commons or in the public domain, ready to download into
// the library.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/core/utilities/formatters.dart';
import 'package:moneybeats/features/library/library_providers.dart';
import 'package:moneybeats/features/library/playlist_dialogs.dart';
import 'package:moneybeats/features/search/free_music_providers.dart';
import 'package:moneybeats/models/track.dart';
import 'package:moneybeats/services/free_music/internet_archive.dart';
import 'package:moneybeats/widgets/artwork.dart';
import 'package:moneybeats/widgets/common.dart';

/// Ideas to try when the free music search is empty.
const freeMusicSuggestions = [
  'lofi',
  'jazz',
  'piano',
  'electronic',
  'hip hop',
  'ambient',
  'rock',
  'classical',
];

/// The free music part of Search, as slivers: an introduction while the box
/// is empty, then matching albums.
class FreeMusicResults extends ConsumerWidget {
  const FreeMusicResults({
    super.key,
    required this.query,
    required this.onSuggestion,
  });

  /// The search sent to the Internet Archive (already debounced).
  final String query;
  final ValueChanged<String> onSuggestion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (query.trim().isEmpty) {
      return SliverToBoxAdapter(
        child: _FreeMusicIntro(onSuggestion: onSuggestion),
      );
    }
    final results = ref.watch(freeMusicResultsProvider(query.trim()));
    return results.when(
      loading: () => const SliverFillRemaining(
        hasScrollBody: false,
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          icon: Icons.cloud_off_rounded,
          title: 'Free music is taking a break',
          message: error is FreeMusicException
              ? error.message
              : "Couldn't reach the Internet Archive. Try again in a moment.",
          actionLabel: 'Try again',
          actionIcon: Icons.refresh_rounded,
          onAction: () =>
              ref.invalidate(freeMusicResultsProvider(query.trim())),
        ),
      ),
      data: (albums) => albums.isEmpty
          ? SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'No free music for "$query"',
                message:
                    'Try a genre, a mood or an artist, like "lofi" or '
                    '"piano".',
              ),
            )
          : SliverMainAxisGroup(
              slivers: [
                const SliverToBoxAdapter(
                  child: SectionHeader(title: 'Free albums'),
                ),
                SliverList.builder(
                  itemCount: albums.length,
                  itemBuilder: (context, i) {
                    final album = albums[i];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.gutter,
                      ),
                      leading: FreeMusicCover(album: album, size: 52),
                      title: Text(
                        album.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        [
                          album.creator ?? 'Various artists',
                          if (album.year != null) '${album.year}',
                          album.license.name,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.textMuted,
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => FreeMusicAlbumScreen(album: album),
                        ),
                      ),
                    );
                  },
                ),
                const SliverToBoxAdapter(child: _Credit()),
              ],
            ),
    );
  }
}

class _FreeMusicIntro extends StatelessWidget {
  const _FreeMusicIntro({required this.onSuggestion});

  final ValueChanged<String> onSuggestion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.lg,
        AppSpacing.gutter,
        AppSpacing.xxl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadius.md),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF2563EB), Color(0xFF16406E)],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.library_add_rounded, size: 32),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Find free music to keep',
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Search thousands of albums on the Internet Archive that '
                  'artists have shared for free, under Creative Commons or '
                  'in the public domain. Download the songs you like and '
                  "they're yours to play, offline too.",
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Try one of these', style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final idea in freeMusicSuggestions)
                ActionChip(
                  label: Text(idea),
                  onPressed: () => onSuggestion(idea),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Credit extends StatelessWidget {
  const _Credit();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.gutter,
      AppSpacing.lg,
      AppSpacing.gutter,
      AppSpacing.xxl,
    ),
    child: Text(
      'Free music from the Internet Archive (archive.org), shared by its '
      'artists under Creative Commons or in the public domain.',
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: AppColors.textMuted),
    ),
  );
}

/// An album's cover from archive.org, with the usual gradient while it loads
/// or when there isn't one.
class FreeMusicCover extends StatelessWidget {
  const FreeMusicCover({super.key, required this.album, required this.size});

  final FreeMusicAlbum album;
  final double size;

  @override
  Widget build(BuildContext context) {
    final placeholder = ArtworkImage(
      path: null,
      seed: album.title,
      size: size,
      radius: AppRadius.sm,
      icon: Icons.album_rounded,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: SizedBox.square(
        dimension: size,
        child: Image.network(
          album.coverUrl.toString(),
          width: size,
          height: size,
          fit: BoxFit.cover,
          // archive.org covers aren't shared for scripts to read, so on the
          // web they're shown as plain images.
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
          loadingBuilder: (context, child, progress) =>
              progress == null ? child : placeholder,
          errorBuilder: (context, error, stack) => placeholder,
        ),
      ),
    );
  }
}

/// A free album's songs, each one a tap away from the library.
class FreeMusicAlbumScreen extends ConsumerWidget {
  const FreeMusicAlbumScreen({super.key, required this.album});

  /// The album as it appeared in the search results.
  final FreeMusicAlbum album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(freeMusicAlbumProvider(album.identifier));
    return Scaffold(
      appBar: AppBar(
        leading: Navigator.of(context).canPop() ? const BackButton() : null,
        title: const Text('Free music'),
      ),
      body: details.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => EmptyState(
          icon: Icons.cloud_off_rounded,
          title: "Couldn't open this album",
          message: error is FreeMusicException
              ? error.message
              : 'Try again in a moment.',
          actionLabel: 'Try again',
          actionIcon: Icons.refresh_rounded,
          onAction: () =>
              ref.invalidate(freeMusicAlbumProvider(album.identifier)),
        ),
        data: (details) => _AlbumBody(details: details),
      ),
    );
  }
}

class _AlbumBody extends ConsumerStatefulWidget {
  const _AlbumBody({required this.details});

  final FreeMusicAlbumDetails details;

  @override
  ConsumerState<_AlbumBody> createState() => _AlbumBodyState();
}

class _AlbumBodyState extends ConsumerState<_AlbumBody> {
  bool _downloadingAll = false;

  FreeMusicAlbumDetails get details => widget.details;

  /// The status of [track], forgetting songs removed from the library since.
  FreeMusicDownload? _status(
    Map<String, FreeMusicDownload> downloads,
    Map<String, Track> library,
    FreeMusicTrack track,
  ) {
    final status = downloads[track.key];
    if (status is FreeMusicInLibrary && !library.containsKey(status.trackId)) {
      return null;
    }
    return status;
  }

  void _snack(String message, {List<String> trackIds = const []}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        action: trackIds.isEmpty
            ? null
            : SnackBarAction(
                label: 'Add to playlist',
                onPressed: () => showAddToPlaylistSheet(context, ref, trackIds),
              ),
      ),
    );
  }

  Future<void> _download(FreeMusicTrack track) async {
    final status = await ref
        .read(freeMusicDownloadsProvider.notifier)
        .download(details, track);
    switch (status) {
      case FreeMusicInLibrary(:final trackId, :final alreadyHad):
        _snack(
          alreadyHad
              ? '"${track.title}" is already in your library'
              : 'Added "${track.title}" to your library',
          trackIds: [trackId],
        );
      case FreeMusicFailed(:final message):
        _snack(message);
      case FreeMusicDownloading():
        break;
    }
  }

  Future<void> _downloadAll() async {
    setState(() => _downloadingAll = true);
    try {
      final ids = await ref
          .read(freeMusicDownloadsProvider.notifier)
          .downloadAll(details);
      final missed = details.tracks.length - ids.length;
      _snack(
        [
          ids.isEmpty
              ? "Couldn't add these songs"
              : 'Added ${formatSongCount(ids.length)} to your library',
          if (ids.isNotEmpty && missed > 0) "$missed couldn't be downloaded",
        ].join(' · '),
        trackIds: ids,
      );
    } finally {
      if (mounted) setState(() => _downloadingAll = false);
    }
  }

  void _play(String trackId) {
    final track = ref.read(tracksByIdProvider)[trackId];
    if (track == null) return;
    ref.read(audioPlayerServiceProvider).playTracks([
      track,
    ], sourceLabel: 'Free music · ${track.title}');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final album = details.album;
    final downloads = ref.watch(freeMusicDownloadsProvider);
    final library = ref.watch(tracksByIdProvider);
    final statuses = [
      for (final t in details.tracks) _status(downloads, library, t),
    ];
    final inLibrary = statuses.whereType<FreeMusicInLibrary>().length;
    final allIn = inLibrary == details.tracks.length;
    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.desktop;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        AppSpacing.md,
        AppSpacing.gutter,
        AppSpacing.md,
      ),
      child: Flex(
        direction: wide ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: wide
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.center,
        children: [
          FreeMusicCover(album: album, size: wide ? 200 : 180),
          SizedBox(
            width: wide ? AppSpacing.xl : 0,
            height: wide ? 0 : AppSpacing.lg,
          ),
          _maybeExpanded(
            expand: wide,
            child: Column(
              crossAxisAlignment: wide
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'FREE ALBUM',
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 1.4,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  album.title,
                  textAlign: wide ? TextAlign.start : TextAlign.center,
                  style: theme.textTheme.headlineSmall,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  [
                    album.creator ?? 'Various artists',
                    if (album.year != null) '${album.year}',
                    formatSongCount(details.tracks.length),
                  ].join(' · '),
                  textAlign: wide ? TextAlign.start : TextAlign.center,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Shared under ${album.license.name}, so it\'s free to '
                  'download and play. From ${album.pageAddress}',
                  textAlign: wide ? TextAlign.start : TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.md),
                FilledButton.icon(
                  onPressed: allIn || _downloadingAll ? null : _downloadAll,
                  icon: _downloadingAll
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          allIn ? Icons.check_rounded : Icons.download_rounded,
                        ),
                  label: Text(
                    allIn
                        ? 'All in your library'
                        : _downloadingAll
                        ? 'Adding $inLibrary of ${details.tracks.length}…'
                        : inLibrary == 0
                        ? 'Download all'
                        : 'Download the rest',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: header),
        SliverList.builder(
          itemCount: details.tracks.length,
          itemBuilder: (context, i) {
            final track = details.tracks[i];
            final status = statuses[i];
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              leading: SizedBox(
                width: 28,
                child: Text(
                  '${track.trackNumber ?? i + 1}',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                [
                  track.artist ?? album.creator ?? 'Various artists',
                  if (track.duration != null) formatDuration(track.duration),
                  if (status is FreeMusicFailed) status.message,
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: switch (status) {
                FreeMusicInLibrary(:final trackId) => () => _play(trackId),
                FreeMusicDownloading() => null,
                _ => () => _download(track),
              },
              trailing: switch (status) {
                FreeMusicDownloading() => const SizedBox.square(
                  dimension: 40,
                  child: Padding(
                    padding: EdgeInsets.all(10),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                FreeMusicInLibrary(:final trackId) => IconButton(
                  tooltip: 'Add to playlist',
                  icon: const Icon(
                    Icons.playlist_add_rounded,
                    color: AppColors.ice,
                  ),
                  onPressed: () =>
                      showAddToPlaylistSheet(context, ref, [trackId]),
                ),
                _ => IconButton(
                  tooltip: 'Download ${track.title}',
                  icon: Icon(
                    status is FreeMusicFailed
                        ? Icons.refresh_rounded
                        : Icons.download_rounded,
                  ),
                  onPressed: () => _download(track),
                ),
              },
            );
          },
        ),
        const SliverToBoxAdapter(child: _Credit()),
      ],
    );
  }
}

/// Lets the header text take the rest of the row on wide screens; on phones
/// it sits under the cover at its natural size.
Widget _maybeExpanded({required bool expand, required Widget child}) =>
    expand ? Expanded(child: child) : child;
