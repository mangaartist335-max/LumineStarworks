// Free music from the Internet Archive (archive.org): searching albums that
// artists shared under Creative Commons or in the public domain, listing
// their MP3s, and downloading one so it can be imported into the library.
//
// Only openly licensed music is offered. Each album's license is checked
// again when it is opened, and anything without a Creative Commons or
// public-domain license is left out.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// An album (an Internet Archive "item") in the search results.
@immutable
class FreeMusicAlbum {
  const FreeMusicAlbum({
    required this.identifier,
    required this.title,
    required this.licenseUrl,
    this.creator,
    this.year,
  });

  final String identifier;
  final String title;
  final String? creator;
  final int? year;
  final String licenseUrl;

  FreeMusicLicense get license => FreeMusicLicense.fromUrl(licenseUrl);

  /// The album's cover, as archive.org serves it.
  Uri get coverUrl => Uri.https('archive.org', '/services/img/$identifier');

  /// The album's page on archive.org, for credit and details.
  String get pageAddress => 'archive.org/details/$identifier';
}

/// A Creative Commons or public-domain license, named the way people say it.
@immutable
class FreeMusicLicense {
  const FreeMusicLicense(this.name, this.url);

  /// Reads a license address such as
  /// `http://creativecommons.org/licenses/by-nc-sa/3.0/` as "CC BY-NC-SA 3.0".
  factory FreeMusicLicense.fromUrl(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('publicdomain/zero')) {
      return FreeMusicLicense('CC0 (public domain)', url);
    }
    if (lower.contains('publicdomain')) {
      return FreeMusicLicense('Public domain', url);
    }
    final match = RegExp(r'licenses/([a-z-]+)/([\d.]+)').firstMatch(lower);
    if (match != null) {
      return FreeMusicLicense('CC ${match[1]!.toUpperCase()} ${match[2]}', url);
    }
    return FreeMusicLicense('Creative Commons', url);
  }

  final String name;
  final String url;

  /// Whether the license lets anyone download and share the music.
  static bool isOpen(String? url) {
    if (url == null) return false;
    final lower = url.toLowerCase();
    return lower.contains('creativecommons.org/licenses/') ||
        lower.contains('creativecommons.org/publicdomain/') ||
        lower.contains('/publicdomain');
  }
}

/// One MP3 on an album.
@immutable
class FreeMusicTrack {
  const FreeMusicTrack({
    required this.albumId,
    required this.fileName,
    required this.title,
    this.artist,
    this.album,
    this.trackNumber,
    this.duration,
    this.sizeBytes,
  });

  final String albumId;

  /// The file's path inside the item, such as `01 - Song.mp3`.
  final String fileName;
  final String title;
  final String? artist;
  final String? album;
  final int? trackNumber;
  final Duration? duration;
  final int? sizeBytes;

  /// A key that is unique across albums.
  String get key => '$albumId/$fileName';

  /// The name the file is imported under (its last path segment).
  String get importName => fileName.split('/').last;
}

/// An album's details: its tracks and license, read from archive.org.
@immutable
class FreeMusicAlbumDetails {
  const FreeMusicAlbumDetails({
    required this.album,
    required this.tracks,
    this.server,
    this.dir,
    this.coverFile,
  });

  final FreeMusicAlbum album;
  final List<FreeMusicTrack> tracks;

  /// The album's cover picture inside the item, when it has one.
  final String? coverFile;

  /// The archive.org file server holding the item, and its folder there.
  final String? server;
  final String? dir;
}

/// Something went wrong talking to archive.org, with a message for people.
class FreeMusicException implements Exception {
  const FreeMusicException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Talks to the Internet Archive's public search, metadata and download
/// services. No account or key is needed.
class InternetArchiveClient {
  InternetArchiveClient({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final http.Client _http;

  /// Songs bigger than this are skipped, to keep downloads reasonable.
  static const maxTrackBytes = 60 * 1024 * 1024;

  /// Covers bigger than this are skipped.
  static const maxCoverBytes = 8 * 1024 * 1024;

  /// Collections that hold music. Spoken-word collections are left out.
  static const _musicCollections =
      'collection:(netlabels OR opensource_audio OR audio_music)';
  static const _notMusic =
      '-collection:(oldtimeradio OR podcasts OR librivoxaudio OR '
      'audio_bookspoetry OR radioprograms OR audio_religion OR '
      'audio_podcast OR audio_tech)';
  static const _openLicense =
      '(licenseurl:*creativecommons* OR licenseurl:*publicdomain*)';

  /// The search query sent to archive.org for what the person typed.
  static String buildQuery(String text) {
    final words = text
        .replaceAll(RegExp(r'[^\p{L}\p{N}\s]+', unicode: true), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w.toLowerCase())
        .toList();
    // Match on the album's title, artist and tags only. Searching every
    // field also finds talk shows that merely mention an artist.
    final all = words.join(' AND ');
    final terms = words.isEmpty
        ? '*'
        : 'title:($all) OR creator:($all) OR subject:($all)';
    return '($terms) AND mediatype:audio AND $_openLicense AND '
        '$_musicCollections AND $_notMusic';
  }

  /// Albums matching [text], most downloaded first.
  Future<List<FreeMusicAlbum>> search(String text, {int rows = 30}) async {
    final uri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': buildQuery(text),
      'fl[]': ['identifier', 'title', 'creator', 'licenseurl', 'year'],
      'sort[]': 'downloads desc',
      'rows': '$rows',
      'page': '1',
      'output': 'json',
    });
    final json = await _getJson(uri);
    final docs =
        ((json['response'] as Map?)?['docs'] as List?) ?? const <Object?>[];
    final albums = <FreeMusicAlbum>[];
    for (final doc in docs.whereType<Map<String, Object?>>()) {
      final id = doc['identifier'] as String?;
      final license = _first(doc['licenseurl']);
      if (id == null || !FreeMusicLicense.isOpen(license)) continue;
      albums.add(
        FreeMusicAlbum(
          identifier: id,
          title: _first(doc['title']) ?? id,
          creator: _first(doc['creator']),
          year: _year(doc['year']),
          licenseUrl: license!,
        ),
      );
    }
    return albums;
  }

  /// An album's MP3s, in track order. Throws [FreeMusicException] when the
  /// album isn't openly licensed or has no MP3s.
  Future<FreeMusicAlbumDetails> album(String identifier) async {
    final json = await _getJson(
      Uri.https('archive.org', '/metadata/$identifier'),
    );
    final meta = json['metadata'] as Map<String, Object?>?;
    if (meta == null) {
      throw const FreeMusicException('That album is no longer available.');
    }
    final license = _first(meta['licenseurl']);
    if (!FreeMusicLicense.isOpen(license)) {
      throw const FreeMusicException(
        "This album isn't shared under an open license, so it can't be "
        'downloaded here.',
      );
    }
    final album = FreeMusicAlbum(
      identifier: identifier,
      title: _first(meta['title']) ?? identifier,
      creator: _first(meta['creator']),
      year: _year(meta['year'] ?? meta['date']),
      licenseUrl: license!,
    );
    final files =
        (json['files'] as List?)?.whereType<Map<String, Object?>>() ??
        const <Map<String, Object?>>[];
    final tracks = pickTracks(identifier, files, albumTitle: album.title);
    if (tracks.isEmpty) {
      throw const FreeMusicException("This album doesn't have any MP3s.");
    }
    final workable = (json['workable_servers'] as List?)?.cast<Object?>();
    final server = json['d1'] as String? ?? json['server'] as String?;
    return FreeMusicAlbumDetails(
      album: album,
      tracks: tracks,
      server: workable == null || workable.contains(server) ? server : null,
      dir: json['dir'] as String?,
      coverFile: pickCover(files),
    );
  }

  /// Picks the album's cover: a picture the uploader added, preferring one
  /// named like a cover, then the biggest. archive.org's own tile picture is
  /// the fallback. Waveforms, spectrograms and thumbnails are left out.
  static String? pickCover(Iterable<Map<String, Object?>> files) {
    String? best;
    var bestScore = -1;
    String? tile;
    for (final file in files) {
      final name = file['name'] as String?;
      if (name == null) continue;
      final lower = name.toLowerCase();
      if (!RegExp(r'\.(jpe?g|png|gif)$').hasMatch(lower)) continue;
      final format = (file['format'] as String? ?? '').toLowerCase();
      if (format == 'item tile') {
        tile ??= name;
        continue;
      }
      if (file['source'] != 'original') continue;
      if (format.contains('spectrogram') ||
          format.contains('thumb') ||
          lower.contains('spectrogram') ||
          lower.contains('waveform')) {
        continue;
      }
      final size = int.tryParse('${file['size'] ?? ''}') ?? 0;
      if (size > maxCoverBytes) continue;
      final base = lower.split('/').last;
      final named = RegExp(r'cover|front|folder|album|artwork').hasMatch(base);
      // Named covers win; among the rest the biggest picture wins.
      final score = (named ? maxCoverBytes + 1 : 0) + size;
      if (score > bestScore) {
        bestScore = score;
        best = name;
      }
    }
    return best ?? tile;
  }

  /// Picks one MP3 per recording (archive.org often keeps several encodings
  /// of the same song) and sorts them by track number, then name.
  static List<FreeMusicTrack> pickTracks(
    String identifier,
    Iterable<Map<String, Object?>> files, {
    String? albumTitle,
  }) {
    final best = <String, (int, Map<String, Object?>)>{};
    for (final file in files) {
      final name = file['name'] as String?;
      final format = (file['format'] as String? ?? '').toLowerCase();
      if (name == null || !name.toLowerCase().endsWith('.mp3')) continue;
      final rank = format.contains('vbr')
          ? 0
          : format.contains('320')
          ? 1
          : format.contains('256')
          ? 2
          : format.contains('192')
          ? 3
          : format.contains('128')
          ? 4
          : format.contains('mp3')
          ? 5
          : format.contains('64')
          ? 7
          : 6;
      final size = int.tryParse('${file['size'] ?? ''}');
      if (size != null && size > maxTrackBytes) continue;
      // Encodings made from the same original count as one recording.
      final recording = file['source'] == 'derivative'
          ? (file['original'] as String? ?? name)
          : name;
      final current = best[recording];
      if (current == null || rank < current.$1) best[recording] = (rank, file);
    }
    final tracks = [
      for (final (_, file) in best.values)
        FreeMusicTrack(
          albumId: identifier,
          fileName: file['name']! as String,
          title:
              _first(file['title']) ?? _titleFromName(file['name']! as String),
          artist: _first(file['creator']) ?? _first(file['artist']),
          album: _first(file['album']) ?? albumTitle,
          trackNumber: _trackNumber(file['track']),
          duration: _duration(file['length']),
          sizeBytes: int.tryParse('${file['size'] ?? ''}'),
        ),
    ];
    tracks.sort((a, b) {
      final an = a.trackNumber ?? 1 << 20;
      final bn = b.trackNumber ?? 1 << 20;
      if (an != bn) return an.compareTo(bn);
      return a.fileName.toLowerCase().compareTo(b.fileName.toLowerCase());
    });
    return tracks;
  }

  /// Where a track can be downloaded from: straight from the file server
  /// that holds it when archive.org says so, then the general address.
  static List<Uri> downloadUrls(
    FreeMusicTrack track, {
    String? server,
    String? dir,
  }) => fileUrls(track.albumId, track.fileName, server: server, dir: dir);

  /// Where any file in an item can be downloaded from, best first.
  static List<Uri> fileUrls(
    String identifier,
    String fileName, {
    String? server,
    String? dir,
  }) {
    final segments = fileName.split('/');
    return [
      if (server != null && dir != null)
        Uri(
          scheme: 'https',
          host: server,
          pathSegments: [
            ...dir.split('/').where((s) => s.isNotEmpty),
            ...segments,
          ],
        ),
      Uri(
        scheme: 'https',
        host: 'archive.org',
        pathSegments: ['download', identifier, ...segments],
      ),
    ];
  }

  /// Downloads a track's MP3.
  Future<Uint8List> download(
    FreeMusicTrack track, {
    String? server,
    String? dir,
  }) async {
    Object? lastError;
    for (final url in downloadUrls(track, server: server, dir: dir)) {
      try {
        final res = await _http.get(url).timeout(const Duration(minutes: 3));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          if (res.bodyBytes.length > maxTrackBytes) {
            throw const FreeMusicException('That song is too big to download.');
          }
          return res.bodyBytes;
        }
        lastError = 'HTTP ${res.statusCode}';
      } on FreeMusicException {
        rethrow;
      } catch (e) {
        lastError = e;
      }
    }
    debugPrint('Free music download failed: $lastError');
    throw const FreeMusicException(
      "Couldn't download that song. Check your connection and try again.",
    );
  }

  /// Downloads the album's cover picture. Returns `null` when there isn't
  /// one or it can't be fetched: songs are still added without it.
  Future<Uint8List?> downloadCover(FreeMusicAlbumDetails details) async {
    final file = details.coverFile;
    if (file == null) return null;
    final urls = fileUrls(
      details.album.identifier,
      file,
      server: details.server,
      dir: details.dir,
    );
    for (final url in urls) {
      try {
        final res = await _http.get(url).timeout(const Duration(seconds: 45));
        final bytes = res.bodyBytes;
        if (res.statusCode == 200 &&
            bytes.isNotEmpty &&
            bytes.length <= maxCoverBytes &&
            _looksLikeImage(bytes)) {
          return bytes;
        }
      } catch (e) {
        debugPrint('Free music cover download failed: $e');
      }
    }
    return null;
  }

  static bool _looksLikeImage(Uint8List b) =>
      b.length > 4 &&
      ((b[0] == 0xFF && b[1] == 0xD8) ||
          (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) ||
          (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46));

  Future<Map<String, Object?>> _getJson(Uri uri) async {
    final http.Response res;
    try {
      res = await _http.get(uri).timeout(const Duration(seconds: 25));
    } catch (_) {
      throw const FreeMusicException(
        "Couldn't reach the Internet Archive. Check your connection and try "
        'again.',
      );
    }
    if (res.statusCode != 200) {
      throw const FreeMusicException(
        'The Internet Archive is busy right now. Try again in a moment.',
      );
    }
    try {
      return (jsonDecode(utf8.decode(res.bodyBytes)) as Map)
          .cast<String, Object?>();
    } catch (_) {
      throw const FreeMusicException(
        'The Internet Archive sent something unexpected. Try again in a '
        'moment.',
      );
    }
  }

  void close() => _http.close();

  // archive.org fields can be a string or a list of strings.
  static String? _first(Object? value) {
    final text = switch (value) {
      final String s => s,
      final List<Object?> l when l.isNotEmpty => '${l.first}',
      _ => null,
    };
    final trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static int? _year(Object? value) {
    final match = RegExp(r'(1[0-9]|20)\d{2}').firstMatch(_first(value) ?? '');
    return match == null ? null : int.parse(match[0]!);
  }

  static int? _trackNumber(Object? value) {
    // "3", "03" or "3/12".
    final match = RegExp(r'^\s*(\d{1,3})').firstMatch(_first(value) ?? '');
    return match == null ? null : int.parse(match[1]!);
  }

  /// "04:29", "1:02:03" or seconds such as "269.5".
  static Duration? _duration(Object? value) {
    final text = _first(value);
    if (text == null) return null;
    if (text.contains(':')) {
      final parts = text.split(':').map(double.tryParse).toList();
      if (parts.any((p) => p == null)) return null;
      var seconds = 0.0;
      for (final part in parts) {
        seconds = seconds * 60 + part!;
      }
      return Duration(milliseconds: (seconds * 1000).round());
    }
    final seconds = double.tryParse(text);
    return seconds == null
        ? null
        : Duration(milliseconds: (seconds * 1000).round());
  }

  static String _titleFromName(String fileName) {
    var base = fileName.split('/').last;
    base = base.replaceFirst(RegExp(r'\.mp3$', caseSensitive: false), '');
    base = base
        .replaceAll('_', ' ')
        .replaceFirst(RegExp(r'^(\d{1,3}\s*[-.]\s*|0\d\s+)'), '');
    return base.trim().isEmpty ? fileName : base.trim();
  }
}
