// The web build's storage path, exercised on the VM: an in-memory MediaStore
// stands in for the browser's IndexedDB, so the same import, tag-reading,
// waveform and deletion code runs exactly as it does in a browser.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:moneybeats/models/audio_effects.dart';
import 'package:moneybeats/platform/media_store.dart';
import 'package:moneybeats/platform/memory_file.dart';
import 'package:moneybeats/repositories/track_repository.dart';
import 'package:moneybeats/services/import_service.dart';
import 'package:moneybeats/services/storage_service.dart';
import 'package:moneybeats/services/waveform_service.dart';

import '../helpers/fakes.dart';
import '../helpers/test_env.dart';

/// Browser-style storage: bytes under path keys, nothing on disk.
class MemoryMediaStore implements MediaStore {
  final entries = <String, Uint8List>{};

  @override
  bool get usesRealFiles => false;

  @override
  Future<void> ensureDirectory(String path) async {}

  @override
  Future<bool> exists(String path) async => entries.containsKey(path);

  @override
  Future<Uint8List> readBytes(String path) async =>
      entries[path] ?? (throw StateError('missing $path'));

  @override
  Future<Uint8List> readHead(String path, int length) async {
    final bytes = await readBytes(path);
    return Uint8List.sublistView(bytes, 0, length.clamp(0, bytes.length));
  }

  @override
  Future<void> writeBytes(
    String path,
    List<int> bytes, {
    String? mimeType,
  }) async => entries[path] = Uint8List.fromList(bytes);

  @override
  Future<int> writeStream(
    String path,
    Stream<List<int>> data, {
    String? mimeType,
  }) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in data) {
      builder.add(chunk);
    }
    entries[path] = builder.takeBytes();
    return entries[path]!.length;
  }

  @override
  Future<String?> readString(String path) async {
    final bytes = entries[path];
    return bytes == null ? null : utf8.decode(bytes);
  }

  @override
  Future<void> writeString(String path, String text) async =>
      entries[path] = Uint8List.fromList(utf8.encode(text));

  @override
  Future<void> rename(String from, String to) async =>
      entries[to] = entries.remove(from)!;

  @override
  Future<void> delete(String path) async => entries.remove(path);

  @override
  Future<Uri> playableUri(String path) async =>
      Uri.parse('blob:test/${Uri.encodeComponent(path)}');
}

void main() {
  group('MemoryRandomAccessFile', () {
    test('reads, seeks and stops at the end like a real file', () {
      final raf = MemoryFile(
        Uint8List.fromList(List.generate(10, (i) => i)),
        'x.mp3',
      ).openSync();
      expect(raf.lengthSync(), 10);
      expect(raf.readSync(3), [0, 1, 2]);
      expect(raf.positionSync(), 3);
      raf.setPositionSync(8);
      expect(raf.readSync(5), [8, 9], reason: 'short read at the end');
      expect(raf.readSync(1), isEmpty);
      raf.setPositionSync(2);
      final buffer = List<int>.filled(4, -1);
      expect(raf.readIntoSync(buffer, 1, 3), 2);
      expect(buffer, [-1, 2, 3, -1]);
      expect(raf.readByteSync(), 4);
      raf.closeSync();
    });

    test('anything a reader does not need is refused clearly', () {
      final file = MemoryFile(Uint8List(0), 'x.mp3');
      expect(() => file.writeAsStringSync('no'), throwsUnsupportedError);
    });
  });

  group('tags from memory', () {
    for (final name in [
      'tagged_with_art.mp3',
      'tagged_png_art.mp3',
      'Sunny Hills - Morning Walk.mp3',
    ]) {
      test('$name reads the same from memory as from disk', () {
        final path = fixturePath(name);
        final fromDisk = MetadataExtractor.extractSync(
          path,
          originalFileName: name,
        );
        final fromMemory = MetadataExtractor.extractFromBytes(
          File(path).readAsBytesSync(),
          originalFileName: name,
        );
        expect(fromMemory.title, fromDisk.title);
        expect(fromMemory.artist, fromDisk.artist);
        expect(fromMemory.album, fromDisk.album);
        expect(fromMemory.trackNumber, fromDisk.trackNumber);
        expect(fromMemory.year, fromDisk.year);
        expect(fromMemory.duration, fromDisk.duration);
        expect(fromMemory.artworkBytes, fromDisk.artworkBytes);
      });
    }
  });

  group('importing into browser-style storage', () {
    late TestEnv env;
    late MemoryMediaStore store;
    late StorageService storage;
    late TrackRepository tracks;
    late MusicImportService importer;

    setUp(() async {
      env = await TestEnv.create();
      store = MemoryMediaStore();
      storage = StorageService.web(files: store);
      tracks = TrackRepository(env.database, storage);
      importer = MusicImportService(tracks: tracks, storage: storage);
    });
    tearDown(() async => env.dispose());

    ImportSource source(String name, {String? as}) =>
        FileImportSource(File(fixturePath(name)), name: as);

    test('songs, tags and artwork land in storage, not on disk', () async {
      final result = await importer.importAll([
        source('tagged_with_art.mp3'),
        source('Sunny Hills - Morning Walk.mp3'),
        source('tagged_with_art.mp3', as: 'renamed copy.mp3'),
        source('not_really.mp3'),
      ]);
      expect(result.imported, hasLength(2));
      expect(result.duplicates, ['renamed copy.mp3']);
      expect(result.failures.single.fileName, 'not_really.mp3');

      final song = result.imported.firstWhere(
        (t) => t.title == 'Midnight Drive',
      );
      expect(song.artist, 'Neon Coast');
      expect(song.filePath, startsWith('/moneybeats/music/'));
      expect(
        store.entries[song.filePath],
        File(fixturePath('tagged_with_art.mp3')).readAsBytesSync(),
      );
      expect(song.artworkPath, isNotNull);
      expect(store.entries[song.artworkPath], isNotEmpty);
      expect(
        store.entries.keys.where((k) => k.contains('.importing-')),
        isEmpty,
        reason: 'temporary copies are cleaned up, rejected ones too',
      );

      // The library reads back the same paths from the database.
      final stored = await tracks.getAll();
      expect(stored.map((t) => t.filePath), containsAll([song.filePath]));
    });

    test(
      'waveforms are cached in storage and deleting a song cleans up',
      () async {
        final song = (await importer.importOne(source('tone_bursts.mp3')))!;
        final waveforms = WaveformService(
          storage: storage,
          primary: _BytesEnvelope(store),
          buckets: 48,
        );
        final wave = await waveforms.load(song.id, song.filePath);
        expect(wave!.peaks, hasLength(48));
        expect(await store.exists(storage.waveformPath(song.id)), isTrue);

        await tracks.delete(song.id);
        expect(store.entries.keys.where((k) => k.contains(song.id)), isEmpty);
      },
    );
  });
}

/// The web build's envelope extractor reads bytes from storage; this is the
/// same computation fed from the in-memory store.
class _BytesEnvelope implements WaveformExtractor {
  _BytesEnvelope(this.store);
  final MemoryMediaStore store;

  @override
  WaveformSource get source => WaveformSource.frameEnvelope;

  @override
  Future<List<double>?> extract(
    String audioPath, {
    required int buckets,
  }) async => Mp3EnvelopeExtractor.fromBytes(
    await store.readBytes(audioPath),
    buckets: buckets,
  );
}
