// Packs a playlist into one ZIP file the listener can keep: every song as
// an MP3, in playlist order, plus an .m3u playlist that other music players
// can open.

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:moneybeats/models/track.dart';

/// Saves a finished file where the listener chooses (a download in the
/// browser, a save dialog on desktop and phones).
abstract class FileSaver {
  /// Returns false when the listener cancelled.
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  });
}

class PlatformFileSaver implements FileSaver {
  const PlatformFileSaver();

  @override
  Future<bool> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final saved = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType,
      dialogTitle: 'Save playlist',
    );
    // In the browser the file goes straight to Downloads, and the picker
    // reports nothing back, so a finished call means it's saved.
    return kIsWeb || saved != null;
  }
}

/// Something stopped the download, with a message for people.
class PlaylistDownloadException implements Exception {
  const PlaylistDownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Builds playlist ZIPs.
class PlaylistDownloader {
  PlaylistDownloader({required this.readBytes});

  /// Reads a song's file from app storage.
  final Future<Uint8List> Function(String path) readBytes;

  /// Biggest playlist that fits in one ZIP file (ZIP's own limit is 4 GB).
  static const maxBytes = 2000 * 1024 * 1024;

  /// The file name the ZIP is saved under.
  static String zipName(String playlistName) =>
      '${safeName(playlistName, fallback: 'Playlist')}.zip';

  /// Packs [tracks] in order. [onProgress] hears how many songs are done.
  Future<Uint8List> buildZip(
    String playlistName,
    List<Track> tracks, {
    void Function(int done, int total)? onProgress,
  }) async {
    if (tracks.isEmpty) {
      throw const PlaylistDownloadException('This playlist has no songs yet.');
    }
    final zip = ZipWriter();
    final m3u = StringBuffer('#EXTM3U\n');
    final width = '${tracks.length}'.length < 2 ? 2 : '${tracks.length}'.length;
    var total = 0;
    final used = <String>{};
    for (var i = 0; i < tracks.length; i++) {
      final track = tracks[i];
      final Uint8List bytes;
      try {
        bytes = await readBytes(track.filePath);
      } catch (_) {
        throw PlaylistDownloadException(
          "Couldn't read \"${track.title}\". Try again in a moment.",
        );
      }
      total += bytes.length;
      if (total > maxBytes) {
        throw const PlaylistDownloadException(
          'This playlist is too big to download in one go. Try a smaller one.',
        );
      }
      final number = '${i + 1}'.padLeft(width, '0');
      final label = safeName(
        [
          track.artist,
          track.title,
        ].nonNulls.where((s) => s.isNotEmpty).join(' - '),
        fallback: 'Song',
      );
      var name = '$number - $label.mp3';
      // Keep names unique even if two songs share a title.
      for (var n = 2; !used.add(name.toLowerCase()); n++) {
        name = '$number - $label ($n).mp3';
      }
      zip.add(name, bytes);
      final artist = track.artist ?? 'Unknown artist';
      m3u
        ..writeln(
          '#EXTINF:${track.duration.inSeconds},$artist - ${track.title}',
        )
        ..writeln(name);
      onProgress?.call(i + 1, tracks.length);
      // Let the screen update between songs.
      await Future<void>.delayed(Duration.zero);
    }
    zip.add(
      '${safeName(playlistName, fallback: 'Playlist')}.m3u',
      Uint8List.fromList(utf8.encode(m3u.toString())),
    );
    return zip.finish();
  }

  /// A file-name-safe version of [text].
  static String safeName(String text, {required String fallback}) {
    final cleaned = text
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(RegExp(r'^\.+|\.+$'), '')
        .trim();
    if (cleaned.isEmpty) return fallback;
    return cleaned.length > 120 ? cleaned.substring(0, 120).trim() : cleaned;
  }
}

/// A small ZIP writer. Songs are stored as they are: MP3s are already
/// compressed, so this keeps it quick.
class ZipWriter {
  final _entries = <({List<int> name, int crc, int size, int offset})>[];
  final _out = BytesBuilder(copy: false);

  void add(String name, Uint8List bytes) {
    final nameBytes = utf8.encode(name);
    final crc = crc32(bytes);
    final offset = _out.length;
    _out
      ..add(_u32(0x04034b50))
      ..add(_u16(20)) // version needed
      ..add(_u16(0x0800)) // UTF-8 names
      ..add(_u16(0)) // stored
      ..add(_u16(0)) // time
      ..add(_u16(0x21)) // date: 1980-01-01
      ..add(_u32(crc))
      ..add(_u32(bytes.length))
      ..add(_u32(bytes.length))
      ..add(_u16(nameBytes.length))
      ..add(_u16(0))
      ..add(nameBytes)
      ..add(bytes);
    _entries.add((
      name: nameBytes,
      crc: crc,
      size: bytes.length,
      offset: offset,
    ));
  }

  Uint8List finish() {
    final start = _out.length;
    for (final e in _entries) {
      _out
        ..add(_u32(0x02014b50))
        ..add(_u16(20)) // made by
        ..add(_u16(20)) // version needed
        ..add(_u16(0x0800))
        ..add(_u16(0))
        ..add(_u16(0))
        ..add(_u16(0x21))
        ..add(_u32(e.crc))
        ..add(_u32(e.size))
        ..add(_u32(e.size))
        ..add(_u16(e.name.length))
        ..add(_u16(0)) // extra
        ..add(_u16(0)) // comment
        ..add(_u16(0)) // disk
        ..add(_u16(0)) // internal attributes
        ..add(_u32(0)) // external attributes
        ..add(_u32(e.offset))
        ..add(e.name);
    }
    final size = _out.length - start;
    _out
      ..add(_u32(0x06054b50))
      ..add(_u16(0))
      ..add(_u16(0))
      ..add(_u16(_entries.length))
      ..add(_u16(_entries.length))
      ..add(_u32(size))
      ..add(_u32(start))
      ..add(_u16(0));
    return _out.takeBytes();
  }

  static List<int> _u16(int v) => [v & 0xFF, (v >> 8) & 0xFF];
  static List<int> _u32(int v) => [
    v & 0xFF,
    (v >> 8) & 0xFF,
    (v >> 16) & 0xFF,
    (v >> 24) & 0xFF,
  ];

  static final _table = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    return c;
  });

  static int crc32(Uint8List bytes) {
    var crc = 0xFFFFFFFF;
    for (final b in bytes) {
      crc = _table[(crc ^ b) & 0xFF] ^ (crc >> 8);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}
