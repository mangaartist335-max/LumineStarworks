// Phones and desktops: media lives in real files.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:moneybeats/platform/media_store.dart';
import 'package:sqflite_common/sqlite_api.dart';

/// File-backed [MediaStore].
class IoMediaStore implements MediaStore {
  const IoMediaStore();

  @override
  bool get usesRealFiles => true;

  @override
  Future<void> ensureDirectory(String path) async {
    await Directory(path).create(recursive: true);
  }

  @override
  Future<bool> exists(String path) => File(path).exists();

  @override
  Future<Uint8List> readBytes(String path) => File(path).readAsBytes();

  @override
  Future<Uint8List> readHead(String path, int length) async {
    final raf = await File(path).open();
    try {
      return await raf.read(length);
    } finally {
      await raf.close();
    }
  }

  @override
  Future<void> writeBytes(
    String path,
    List<int> bytes, {
    String? mimeType,
  }) async {
    await File(path).writeAsBytes(bytes, flush: true);
  }

  @override
  Future<int> writeStream(
    String path,
    Stream<List<int>> data, {
    String? mimeType,
  }) async {
    final sink = File(path).openWrite();
    var size = 0;
    try {
      await for (final chunk in data) {
        sink.add(chunk);
        size += chunk.length;
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    return size;
  }

  @override
  Future<String?> readString(String path) async {
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> writeString(String path, String text) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(text);
  }

  @override
  Future<void> rename(String from, String to) async {
    await File(from).rename(to);
  }

  @override
  Future<void> delete(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Nothing useful to do; the database row is what matters.
    }
  }

  @override
  Future<Uri> playableUri(String path) async => Uri.file(path);
}

/// The [MediaStore] for this platform.
MediaStore createMediaStore() => const IoMediaStore();

/// An image provider for a stored artwork file.
ImageProvider storedImageProvider(String path) => FileImage(File(path));

/// Reads a stored file (artwork colours and similar small reads).
Future<Uint8List> readStoredBytes(String path) => File(path).readAsBytes();

/// Only the web build needs its own database engine.
Future<DatabaseFactory> openWebDatabaseFactory() =>
    throw UnsupportedError('The web database is only used in browsers.');
