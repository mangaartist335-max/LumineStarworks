import 'package:collection/collection.dart';
import 'package:moneybeats/models/collections.dart';
import 'package:moneybeats/models/track.dart';

/// How the song list can be ordered.
enum TrackSort {
  recentlyAdded('Recently added'),
  title('Title'),
  artist('Artist'),
  album('Album'),
  duration('Duration');

  const TrackSort(this.label);
  final String label;
}

/// Pure functions for searching, sorting and grouping the library.
///
/// They work on in-memory lists, which comfortably handles personal libraries
/// of several thousand songs and keeps this logic easy to test.
abstract final class LibraryQuery {
  static int _compareText(String a, String b) =>
      compareAsciiLowerCaseNatural(a, b);

  static List<Track> sort(Iterable<Track> tracks, TrackSort sort) {
    final list = tracks.toList();
    switch (sort) {
      case TrackSort.recentlyAdded:
        list.sort((a, b) {
          final byDate = b.dateAdded.compareTo(a.dateAdded);
          return byDate != 0 ? byDate : _compareText(a.title, b.title);
        });
      case TrackSort.title:
        list.sort((a, b) => _compareText(a.title, b.title));
      case TrackSort.artist:
        list.sort((a, b) {
          final byArtist = _compareText(a.displayArtist, b.displayArtist);
          if (byArtist != 0) return byArtist;
          final byAlbum = _compareText(a.displayAlbum, b.displayAlbum);
          return byAlbum != 0 ? byAlbum : _compareTrackOrder(a, b);
        });
      case TrackSort.album:
        list.sort((a, b) {
          final byAlbum = _compareText(a.displayAlbum, b.displayAlbum);
          return byAlbum != 0 ? byAlbum : _compareTrackOrder(a, b);
        });
      case TrackSort.duration:
        list.sort((a, b) {
          final byLength = a.duration.compareTo(b.duration);
          return byLength != 0 ? byLength : _compareText(a.title, b.title);
        });
    }
    return list;
  }

  static int _compareTrackOrder(Track a, Track b) {
    final an = a.trackNumber ?? 1 << 20;
    final bn = b.trackNumber ?? 1 << 20;
    if (an != bn) return an.compareTo(bn);
    return _compareText(a.title, b.title);
  }

  /// Splits a search into normalised words. "90's" and "’90s" both become
  /// "90s", so a decade can be typed either way.
  static List<String> _terms(String query) => normalize(
    query.replaceAllMapped(RegExp(r"(\d)['’]s\b"), (m) => '${m[1]}s'),
  ).split(' ').where((t) => t.isNotEmpty).toList();

  /// Reads a year ("1999") or a decade ("90s", "1990s", "2010s") from one
  /// search word, or returns null when the word is neither.
  static YearSpan? parseYearSpan(String term) {
    final decade = RegExp(r'^(\d{2}|\d{3}0)s$').firstMatch(term);
    if (decade != null) {
      final digits = decade[1]!;
      if (digits.length == 4) return YearSpan.decade(int.parse(digits));
      final n = int.parse(digits);
      if (n % 10 != 0) return null;
      // "30s" to "90s" mean the 1900s; "00s", "10s" and "20s" mean the 2000s.
      return YearSpan.decade(n >= 30 ? 1900 + n : 2000 + n);
    }
    if (RegExp(r'^(1[0-9]|20|21)\d{2}$').hasMatch(term)) {
      return YearSpan.single(int.parse(term));
    }
    return null;
  }

  /// Case- and accent-insensitive search over title, artist, album, genre and
  /// year. Every word of the query has to match somewhere, and a decade such
  /// as "90s" matches every song released in it.
  static List<Track> search(Iterable<Track> tracks, String query) {
    var terms = _terms(query);
    if (terms.isEmpty) return const [];
    final decades = {
      for (final t in terms)
        if (parseYearSpan(t) case final span? when span.isDecade) t: span,
    };
    // "the 90s" reads naturally, so let the "the" go along with a decade.
    if (decades.isNotEmpty && terms.length > 1) {
      terms = terms.where((t) => t != 'the').toList();
    }
    final matches = <({Track track, int score})>[];
    for (final track in tracks) {
      final title = normalize(track.title);
      final haystack =
          '$title ${normalize(track.displayArtist)} '
          '${normalize(track.displayAlbum)} ${normalize(track.albumArtist ?? '')} '
          '${normalize(track.genre ?? '')} ${track.year ?? ''}';
      final matchesAll = terms.every(
        (t) =>
            haystack.contains(t) || (decades[t]?.contains(track.year) ?? false),
      );
      if (!matchesAll) continue;
      // Rank: title prefix > title contains > elsewhere.
      final joined = terms.join(' ');
      final score = title.startsWith(joined)
          ? 0
          : title.contains(joined)
          ? 1
          : 2;
      matches.add((track: track, score: score));
    }
    matches.sort((a, b) {
      final byScore = a.score.compareTo(b.score);
      return byScore != 0
          ? byScore
          : _compareText(a.track.title, b.track.title);
    });
    return [for (final m in matches) m.track];
  }

  /// Groups tracks by genre tag, sorted by genre name. Tags that differ only
  /// in capitals or accents ("Hip-Hop", "hip hop") count as one genre.
  static List<Genre> genres(Iterable<Track> tracks) {
    final groups = groupBy(
      tracks.where((t) => (t.genre ?? '').trim().isNotEmpty),
      (Track t) => normalize(t.genre!),
    );
    final genres = [
      for (final entry in groups.entries)
        if (entry.key.isNotEmpty)
          Genre(
            name: _preferredSpelling([
              for (final t in entry.value) t.genre!.trim(),
            ]),
            tracks: sort(entry.value, TrackSort.artist),
          ),
    ];
    genres.sort((a, b) => _compareText(a.name, b.name));
    return genres;
  }

  /// The most common way a tag is written, preferring one with capitals
  /// ("Rock" over "rock") when two are used equally often.
  static String _preferredSpelling(List<String> spellings) {
    final counts = <String, int>{};
    for (final s in spellings) {
      counts[s] = (counts[s] ?? 0) + 1;
    }
    bool hasCapitals(String s) => s != s.toLowerCase();
    return counts.entries.reduce((best, next) {
      if (next.value != best.value) {
        return next.value > best.value ? next : best;
      }
      return !hasCapitals(best.key) && hasCapitals(next.key) ? next : best;
    }).key;
  }

  /// The genre whose name matches [name], ignoring capitals and accents.
  static Genre? genreNamed(Iterable<Genre> genres, String name) {
    final key = normalize(name);
    return genres.firstWhereOrNull((g) => normalize(g.name) == key);
  }

  static List<Genre> searchGenres(Iterable<Genre> genres, String query) {
    final terms = _terms(query);
    if (terms.isEmpty) return const [];
    return genres
        .where((genre) => terms.every(normalize(genre.name).contains))
        .toList();
  }

  /// Songs released in [span], oldest first.
  static List<Track> inYears(Iterable<Track> tracks, YearSpan span) {
    final list = tracks.where((t) => span.contains(t.year)).toList();
    list.sort((a, b) {
      final byYear = a.year!.compareTo(b.year!);
      if (byYear != 0) return byYear;
      final byArtist = _compareText(a.displayArtist, b.displayArtist);
      return byArtist != 0 ? byArtist : _compareText(a.title, b.title);
    });
    return list;
  }

  /// The decades the library has songs from, newest first.
  static List<YearSpan> decades(Iterable<Track> tracks) {
    final starts = {
      for (final t in tracks)
        if (t.year != null) t.year! - t.year! % 10,
    }.toList()..sort((a, b) => b.compareTo(a));
    return [for (final start in starts) YearSpan.decade(start)];
  }

  /// The year or decade a search is asking for, when the whole search is one
  /// ("1999", "90s", "the 2010s"); otherwise null.
  static YearSpan? yearSpanOf(String query) {
    final terms = _terms(query).where((t) => t != 'the').toList();
    return terms.length == 1 ? parseYearSpan(terms.single) : null;
  }

  static List<Album> searchAlbums(Iterable<Album> albums, String query) {
    final terms = _terms(query);
    if (terms.isEmpty) return const [];
    return albums.where((album) {
      final haystack = '${normalize(album.title)} ${normalize(album.artist)}';
      return terms.every(haystack.contains);
    }).toList();
  }

  static List<Artist> searchArtists(Iterable<Artist> artists, String query) {
    final terms = _terms(query);
    if (terms.isEmpty) return const [];
    return artists
        .where((artist) => terms.every(normalize(artist.name).contains))
        .toList();
  }

  /// Groups tracks into albums, sorted by album title.
  static List<Album> albums(Iterable<Track> tracks) {
    final groups = groupBy(tracks, (Track t) => t.albumKey);
    final albums = groups.entries.map((entry) {
      final sorted = entry.value.sorted(_compareTrackOrder);
      return Album(
        key: entry.key,
        title: sorted.first.displayAlbum,
        artist: sorted.first.albumGroupArtist,
        tracks: sorted,
      );
    }).toList();
    albums.sort((a, b) => _compareText(a.title, b.title));
    return albums;
  }

  /// Groups tracks by artist, sorted by name.
  static List<Artist> artists(Iterable<Track> tracks) {
    final groups = groupBy(tracks, (Track t) => t.displayArtist.toLowerCase());
    final artists = groups.values.map((group) {
      final sorted = group.sorted((a, b) {
        final byAlbum = _compareText(a.displayAlbum, b.displayAlbum);
        return byAlbum != 0 ? byAlbum : _compareTrackOrder(a, b);
      });
      return Artist(
        name: sorted.first.displayArtist,
        tracks: sorted,
        albumCount: sorted.map((t) => t.albumKey).toSet().length,
      );
    }).toList();
    artists.sort((a, b) => _compareText(a.name, b.name));
    return artists;
  }

  static List<Track> recentlyPlayed(Iterable<Track> tracks, {int limit = 20}) {
    final played = tracks.where((t) => t.lastPlayedAt != null).toList()
      ..sort((a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!));
    return played.take(limit).toList();
  }

  static List<Track> recentlyAdded(Iterable<Track> tracks, {int limit = 20}) =>
      sort(tracks, TrackSort.recentlyAdded).take(limit).toList();

  static List<Track> favorites(Iterable<Track> tracks) {
    final liked = tracks.where((t) => t.isFavorite).toList()
      ..sort((a, b) {
        final at = a.favoritedAt ?? a.dateAdded;
        final bt = b.favoritedAt ?? b.dateAdded;
        return bt.compareTo(at);
      });
    return liked;
  }

  static final _accents = <String, String>{
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'ç': 'c',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ñ': 'n',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ø': 'o',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ý': 'y',
    'ÿ': 'y',
  };

  /// Lower-cases, strips common accents and collapses punctuation to spaces.
  static String normalize(String input) {
    final buffer = StringBuffer();
    for (final char in input.toLowerCase().split('')) {
      buffer.write(_accents[char] ?? char);
    }
    return buffer
        .toString()
        .replaceAll(RegExp(r"[^\p{L}\p{N}]+", unicode: true), ' ')
        .trim();
  }
}
