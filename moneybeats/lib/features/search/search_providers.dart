import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moneybeats/features/library/library_providers.dart';
import 'package:moneybeats/models/collections.dart';
import 'package:moneybeats/models/library_query.dart';
import 'package:moneybeats/models/track.dart';

/// The text in the search box.
class SearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void set(String query) => state = query;
}

final searchQueryProvider = NotifierProvider<SearchQueryNotifier, String>(
  SearchQueryNotifier.new,
);

class SearchResults {
  const SearchResults({
    this.tracks = const [],
    this.albums = const [],
    this.artists = const [],
    this.genres = const [],
    this.years,
    this.yearTrackCount = 0,
  });
  final List<Track> tracks;
  final List<Album> albums;
  final List<Artist> artists;
  final List<Genre> genres;

  /// The year or decade the search asks for, when it has songs from it.
  final YearSpan? years;
  final int yearTrackCount;

  bool get isEmpty =>
      tracks.isEmpty &&
      albums.isEmpty &&
      artists.isEmpty &&
      genres.isEmpty &&
      years == null;
}

final searchResultsProvider = Provider<SearchResults>((ref) {
  final query = ref.watch(searchQueryProvider);
  if (query.trim().isEmpty) return const SearchResults();
  final span = LibraryQuery.yearSpanOf(query);
  final inYears = span == null
      ? const <Track>[]
      : ref.watch(tracksInYearsProvider(span));
  return SearchResults(
    tracks: LibraryQuery.search(ref.watch(libraryTracksProvider), query),
    albums: LibraryQuery.searchAlbums(ref.watch(albumsProvider), query),
    artists: LibraryQuery.searchArtists(ref.watch(artistsProvider), query),
    genres: LibraryQuery.searchGenres(ref.watch(genresProvider), query),
    years: inYears.isEmpty ? null : span,
    yearTrackCount: inYears.length,
  );
});
