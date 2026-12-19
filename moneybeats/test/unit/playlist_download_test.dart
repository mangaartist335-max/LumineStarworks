import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moneybeats/services/import_service.dart';
import 'package:moneybeats/services/playlist_download.dart';

import '../helpers/fakes.dart';
import '../helpers/test_env.dart';

/// Reads a ZIP back through its central directory, the way unzip tools do.
Map<String, Uint8List> readZip(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  final end = zip.length - 22;
  expect(data.getUint32(end, Endian.little), 0x06054b50);
  final count = data.getUint16(end + 10, Endian.little);
  var at = data.getUint32(end + 16, Endian.little);
  final files = <String, Uint8List>{};
  for (var i = 0; i < count; i++) {
    expect(data.getUint32(at, Endian.little), 0x02014b50);
    final crc = data.getUint32(at + 16, Endian.little);
    final size = data.getUint32(at + 20, Endian.little);
    final nameLength = data.getUint16(at + 28, Endian.little);
    final offset = data.getUint32(at + 42, Endian.little);
    final name = utf8.decode(zip.sublist(at + 46, at + 46 + nameLength));
    expect(data.getUint32(offset, Endian.little), 0x04034b50);
    final localName = data.getUint16(offset + 26, Endian.little);
    final start = offset + 30 + localName;
    final bytes = zip.sublist(start, start + size);
    expect(ZipWriter.crc32(bytes), crc, reason: name);
    files[name] = bytes;
    at += 46 + nameLength;
  }
  return files;
}

void main() {
  late TestEnv env;

  setUp(() async => env = await TestEnv.create());
  tearDown(() async => env.dispose());

  test('crc32 matches the standard check value', () {
    expect(
      ZipWriter.crc32(Uint8List.fromList(utf8.encode('123456789'))),
      0xCBF43926,
    );
  });

  test(
    'a playlist becomes a ZIP of its songs in order, plus an .m3u',
    () async {
      final first = (await env.importer.importOne(
        FileImportSource(File(fixturePath('tagged_with_art.mp3'))),
      ))!;
      final second = (await env.importer.importOne(
        FileImportSource(File(fixturePath('tone_440.mp3'))),
      ))!;
      final downloader = PlaylistDownloader(
        readBytes: env.storage.files.readBytes,
      );
      final progress = <int>[];
      final zip = await downloader.buildZip(
        'Road Trip: Summer/Mix',
        [second, first],
        onProgress: (done, total) {
          expect(total, 2);
          progress.add(done);
        },
      );
      expect(progress, [1, 2]);

      final files = readZip(zip);
      final names = files.keys.toList();
      expect(names, hasLength(3));
      expect(names[0], startsWith('01 - '));
      expect(names[0], endsWith('.mp3'));
      expect(names[1], startsWith('02 - '));
      expect(names[1], contains(first.title));
      expect(names[2], 'Road Trip Summer Mix.m3u');

      expect(
        files[names[0]],
        await env.storage.files.readBytes(second.filePath),
      );
      expect(
        files[names[1]],
        await env.storage.files.readBytes(first.filePath),
      );

      final m3u = utf8.decode(files[names[2]]!);
      expect(m3u, startsWith('#EXTM3U\n'));
      expect(m3u, contains('#EXTINF:'));
      expect(m3u.indexOf(names[0]), lessThan(m3u.indexOf(names[1])));
    },
  );

  test('two songs with the same name both make it in', () async {
    final track = (await env.importer.importOne(
      FileImportSource(File(fixturePath('tone_440.mp3'))),
    ))!;
    final zip = await PlaylistDownloader(readBytes: env.storage.files.readBytes)
        .buildZip('Twice', [track, track]);
    final names = readZip(zip).keys.toList();
    expect(names, hasLength(3));
    expect(names[0], isNot(names[1]));
  });

  test('an empty playlist explains itself', () async {
    final downloader = PlaylistDownloader(
      readBytes: env.storage.files.readBytes,
    );
    expect(
      () => downloader.buildZip('Empty', const []),
      throwsA(
        isA<PlaylistDownloadException>().having(
          (e) => e.message,
          'message',
          'This playlist has no songs yet.',
        ),
      ),
    );
  });

  test('a song that can\'t be read gives a friendly message', () async {
    final downloader = PlaylistDownloader(
      readBytes: (_) async => throw const FileSystemException('gone'),
    );
    expect(
      () => downloader.buildZip('Mix', [makeTrack('a', title: 'Lost Song')]),
      throwsA(
        isA<PlaylistDownloadException>().having(
          (e) => e.message,
          'message',
          contains('Lost Song'),
        ),
      ),
    );
  });

  test('file names are made safe for every computer', () {
    expect(PlaylistDownloader.zipName('My: Mix?'), 'My Mix.zip');
    expect(PlaylistDownloader.zipName('...'), 'Playlist.zip');
    expect(PlaylistDownloader.safeName('a/b\\c', fallback: 'x'), 'a b c');
  });
}
