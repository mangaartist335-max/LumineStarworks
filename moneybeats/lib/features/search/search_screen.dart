import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/navigation.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/core/utilities/formatters.dart';
import 'package:moneybeats/features/library/collection_screen.dart';
import 'package:moneybeats/features/library/library_providers.dart';
import 'package:moneybeats/features/library/library_screen.dart';
import 'package:moneybeats/features/search/free_music_providers.dart';
import 'package:moneybeats/features/search/free_music_view.dart';
import 'package:moneybeats/features/search/search_providers.dart';
import 'package:moneybeats/widgets/artwork.dart';
import 'package:moneybeats/widgets/common.dart';
import 'package:moneybeats/widgets/pressable.dart';
import 'package:moneybeats/widgets/track_tile.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late final _controller = TextEditingController(
    text: ref.read(searchQueryProvider),
  );

  /// The free music search, sent once typing pauses.
  late String _freeQuery = ref.read(searchQueryProvider).trim();
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    ref.read(searchQueryProvider.notifier).set(text);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () {
      if (mounted) setState(() => _freeQuery = text.trim());
    });
  }

  void _searchNow(String text) {
    _debounce?.cancel();
    setState(() => _freeQuery = text.trim());
  }

  void _setText(String text) {
    _controller.text = text;
    _controller.selection = TextSelection.collapsed(offset: text.length);
    ref.read(searchQueryProvider.notifier).set(text);
    _searchNow(text);
  }

  void _setSource(SearchSource source) {
    ref.read(searchSourceProvider.notifier).set(source);
    _searchNow(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(searchQueryProvider);
    final source = ref.watch(searchSourceProvider);
    final free = source == SearchSource.freeMusic;
    final results = ref.watch(searchResultsProvider);
    final hasLibrary = ref.watch(libraryTracksProvider).isNotEmpty;
    final audio = ref.read(audioPlayerServiceProvider);
    final theme = Theme.of(context);

    void open(CollectionRef c) => AppNav.openCollection(context, ref, c);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  AppSpacing.lg,
                  AppSpacing.gutter,
                  AppSpacing.md,
                ),
                child: Row(
                  children: [
                    // Opened as a page (phones): offer a way back.
                    if (Navigator.of(context).canPop()) ...[
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                    ],
                    Text('Search', style: theme.textTheme.headlineSmall),
                  ],
                ),
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _SearchFieldHeader(
                child: Container(
                  color: AppColors.background,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    AppSpacing.xs,
                    AppSpacing.gutter,
                    AppSpacing.sm,
                  ),
                  child: TextField(
                    controller: _controller,
                    onChanged: _onChanged,
                    onSubmitted: _searchNow,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      hintText: free
                          ? 'Search free music to download'
                          : 'Songs, artists, albums, genres or years',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => _setText(''),
                            ),
                    ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.gutter,
                  0,
                  AppSpacing.gutter,
                  AppSpacing.xs,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<SearchSource>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: SearchSource.library,
                        icon: Icon(Icons.library_music_rounded),
                        label: Text('Your library'),
                      ),
                      ButtonSegment(
                        value: SearchSource.freeMusic,
                        icon: Icon(Icons.public_rounded),
                        label: Text('Free music'),
                      ),
                    ],
                    selected: {source},
                    onSelectionChanged: (s) => _setSource(s.first),
                  ),
                ),
              ),
            ),
            if (free)
              FreeMusicResults(query: _freeQuery, onSuggestion: _setText)
            else if (query.trim().isEmpty)
              ..._browse(context, open, hasLibrary)
            else if (results.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No matches for "$query"',
                  message:
                      'Check the spelling, or try an artist, album, genre or '
                      'year. You can also look for it in free music.',
                  actionLabel: 'Search free music',
                  actionIcon: Icons.public_rounded,
                  onAction: () => _setSource(SearchSource.freeMusic),
                ),
              )
            else ...[
              if (results.years case final span?) ...[
                SliverToBoxAdapter(
                  child: SectionHeader(
                    title: span.isDecade ? 'Decade' : 'Year',
                  ),
                ),
                SliverToBoxAdapter(
                  child: _CollectionRow(
                    icon: Icons.calendar_month_rounded,
                    seed: 'years-${span.from}-${span.to}',
                    title: span.isDecade
                        ? 'Songs from ${span.label.toLowerCase()}'
                        : 'Songs from ${span.label}',
                    subtitle: formatSongCount(results.yearTrackCount),
                    onTap: () => open(CollectionRef.years(span)),
                  ),
                ),
              ],
              if (results.genres.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SectionHeader(title: 'Genres')),
                SliverList.builder(
                  itemCount: results.genres.length,
                  itemBuilder: (context, i) {
                    final genre = results.genres[i];
                    return _CollectionRow(
                      icon: Icons.category_rounded,
                      seed: 'genre-${genre.name}',
                      artworkPath: genre.artworkPath,
                      title: genre.name,
                      subtitle:
                          'Genre · ${formatSongCount(genre.tracks.length)}',
                      onTap: () => open(CollectionRef.genre(genre.name)),
                    );
                  },
                ),
              ],
              if (results.tracks.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SectionHeader(title: 'Songs')),
                SliverList.builder(
                  itemCount: results.tracks.length.clamp(0, 50),
                  itemBuilder: (context, i) => TrackTile(
                    track: results.tracks[i],
                    onTap: () => audio.playTracks(
                      results.tracks,
                      startIndex: i,
                      sourceLabel: 'Search · $query',
                    ),
                  ),
                ),
              ],
              if (results.artists.isNotEmpty) ...[
                const SliverToBoxAdapter(
                  child: SectionHeader(title: 'Artists'),
                ),
                SliverList.builder(
                  itemCount: results.artists.length,
                  itemBuilder: (context, i) {
                    final artist = results.artists[i];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.gutter,
                      ),
                      leading: ArtworkImage(
                        path: artist.artworkPath,
                        seed: artist.name,
                        size: 48,
                        radius: 24,
                        icon: Icons.person_rounded,
                      ),
                      title: Text(
                        artist.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        'Artist · ${formatSongCount(artist.tracks.length)}',
                      ),
                      onTap: () => open(CollectionRef.artist(artist.name)),
                    );
                  },
                ),
              ],
              if (results.albums.isNotEmpty) ...[
                const SliverToBoxAdapter(child: SectionHeader(title: 'Albums')),
                SliverList.builder(
                  itemCount: results.albums.length,
                  itemBuilder: (context, i) {
                    final album = results.albums[i];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.gutter,
                      ),
                      leading: ArtworkImage(
                        path: album.artworkPath,
                        seed: album.title,
                        size: 48,
                        radius: 6,
                      ),
                      title: Text(
                        album.title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text('Album · ${album.artist}'),
                      onTap: () => open(CollectionRef.album(album.key)),
                    );
                  },
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _browse(
    BuildContext context,
    void Function(CollectionRef) open,
    bool hasLibrary,
  ) {
    final shell = ref.read(shellControllerProvider);
    final genres = ref.watch(genresProvider);
    final decades = ref.watch(decadesProvider);
    void openLibrary(LibraryFilter filter) {
      ref.read(libraryFilterProvider.notifier).set(filter);
      shell.selectTab(AppTab.library);
    }

    final tiles = <(String, IconData, List<Color>, VoidCallback)>[
      (
        'All songs',
        Icons.library_music_rounded,
        const [Color(0xFF3478F6), Color(0xFF1E3A8A)],
        () => open(const CollectionRef.allSongs()),
      ),
      (
        'Liked songs',
        Icons.favorite_rounded,
        const [Color(0xFF4F6BF5), Color(0xFF26246B)],
        () => open(const CollectionRef.likedSongs()),
      ),
      (
        'Albums',
        Icons.album_rounded,
        const [Color(0xFF3FA9E8), Color(0xFF16406E)],
        () => openLibrary(LibraryFilter.albums),
      ),
      (
        'Artists',
        Icons.mic_external_on_rounded,
        const [Color(0xFF6E7BF2), Color(0xFF2B2A5E)],
        () => openLibrary(LibraryFilter.artists),
      ),
      (
        'Recently added',
        Icons.auto_awesome_rounded,
        const [Color(0xFF2FB5D9), Color(0xFF0E4A63)],
        () => open(const CollectionRef.recentlyAdded()),
      ),
      (
        'Recently played',
        Icons.history_rounded,
        const [Color(0xFF7C8AA5), Color(0xFF2D3648)],
        () => open(const CollectionRef.recentlyPlayed()),
      ),
      (
        'Free music',
        Icons.public_rounded,
        const [Color(0xFF22A3C4), Color(0xFF1E3A8A)],
        () => _setSource(SearchSource.freeMusic),
      ),
    ];

    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.gutter,
            AppSpacing.lg,
            AppSpacing.gutter,
            AppSpacing.md,
          ),
          child: Text(
            hasLibrary
                ? 'Browse your library'
                : 'Import music, or find free music to download',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
        sliver: SliverGrid(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 240,
            mainAxisSpacing: AppSpacing.md,
            crossAxisSpacing: AppSpacing.md,
            childAspectRatio: 1.7,
          ),
          delegate: SliverChildListDelegate([
            for (final (label, icon, colors, onTap) in tiles)
              Pressable(
                onTap: onTap,
                semanticLabel: label,
                child: Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: colors,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      Align(
                        alignment: Alignment.bottomRight,
                        child: Transform.rotate(
                          angle: 0.35,
                          child: Icon(
                            icon,
                            size: 44,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ]),
        ),
      ),
      if (genres.isNotEmpty)
        ..._chipSection(context, 'Genres', [
          for (final g in genres)
            (g.name, () => open(CollectionRef.genre(g.name))),
        ]),
      if (decades.isNotEmpty)
        ..._chipSection(context, 'Decades', [
          for (final d in decades)
            (d.label, () => open(CollectionRef.years(d))),
        ]),
      const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
    ];
  }

  List<Widget> _chipSection(
    BuildContext context,
    String title,
    List<(String, VoidCallback)> chips,
  ) => [
    SliverToBoxAdapter(child: SectionHeader(title: title)),
    SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
      sliver: SliverToBoxAdapter(
        child: Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final (label, onTap) in chips)
              ActionChip(label: Text(label), onPressed: onTap),
          ],
        ),
      ),
    ),
  ];
}

/// A tappable row for a genre or a year in the search results.
class _CollectionRow extends StatelessWidget {
  const _CollectionRow({
    required this.icon,
    required this.seed,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.artworkPath,
  });

  final IconData icon;
  final String seed;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? artworkPath;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
    leading: ArtworkImage(
      path: artworkPath,
      seed: seed,
      size: 48,
      radius: 6,
      icon: icon,
    ),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
    subtitle: Text(subtitle),
    onTap: onTap,
  );
}

class _SearchFieldHeader extends SliverPersistentHeaderDelegate {
  _SearchFieldHeader({required this.child});

  final Widget child;

  @override
  double get minExtent => 64;
  @override
  double get maxExtent => 64;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox.expand(child: child);

  @override
  bool shouldRebuild(_SearchFieldHeader oldDelegate) =>
      oldDelegate.child != child;
}
