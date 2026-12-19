import 'package:flutter/foundation.dart';
import 'package:moneybeats/models/track.dart';

/// An album, derived from the tracks in the library.
@immutable
class Album {
  const Album({
    required this.key,
    required this.title,
    required this.artist,
    required this.tracks,
  });

  final String key;
  final String title;
  final String artist;

  /// Sorted by track number, then title.
  final List<Track> tracks;

  String? get artworkPath => tracks
      .firstWhere((t) => t.hasArtwork, orElse: () => tracks.first)
      .artworkPath;

  int? get year => tracks.map((t) => t.year).whereType<int>().firstOrNull;

  Duration get totalDuration =>
      tracks.fold(Duration.zero, (sum, t) => sum + t.duration);
}

/// An artist, derived from the tracks in the library.
@immutable
class Artist {
  const Artist({
    required this.name,
    required this.tracks,
    required this.albumCount,
  });

  final String name;
  final List<Track> tracks;
  final int albumCount;

  String? get artworkPath =>
      tracks.where((t) => t.hasArtwork).map((t) => t.artworkPath).firstOrNull;
}

/// A genre, derived from the genre tags of the songs in the library.
@immutable
class Genre {
  const Genre({required this.name, required this.tracks});

  final String name;
  final List<Track> tracks;

  String? get artworkPath =>
      tracks.where((t) => t.hasArtwork).map((t) => t.artworkPath).firstOrNull;
}

/// A single year or a whole decade of release years, such as 1999 or the 90s.
@immutable
class YearSpan {
  const YearSpan(this.from, this.to);

  /// The decade [start] (a year ending in 0) through the nine years after it.
  const YearSpan.decade(int start) : from = start, to = start + 9;

  const YearSpan.single(int year) : from = year, to = year;

  final int from;
  final int to;

  bool get isDecade => to != from;

  bool contains(int? year) => year != null && year >= from && year <= to;

  /// "1999", or "The 90s" / "The 2010s" for a decade.
  String get label {
    if (!isDecade) return '$from';
    final short = from >= 1930 && from < 2000 ? '${from % 100}' : '$from';
    return 'The ${short}s';
  }

  @override
  bool operator ==(Object other) =>
      other is YearSpan && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}
