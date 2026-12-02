// Web: songs, artwork, waveforms and the database live in the browser's
// IndexedDB. Songs are stored as Blobs, which browsers keep on disk, and
// played through object URLs.

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:moneybeats/platform/idb_files.dart';
import 'package:moneybeats/platform/media_store.dart';
import 'package:moneybeats/platform/sqljs_database.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:web/web.dart' as web;

/// IndexedDB-backed [MediaStore].
class WebMediaStore implements MediaStore {
  WebMediaStore._();

  static final instance = WebMediaStore._();

  final _urls = <String, String>{};

  Future<IdbFiles> get _files => IdbFiles.open();

  @override
  bool get usesRealFiles => false;

  Future<web.Blob?> _blob(String path) async {
    final value = await (await _files).get(path);
    if (value == null) return null;
    if (value.isA<web.Blob>()) return value as web.Blob;
    if (value.isA<JSUint8Array>() || value.isA<JSString>()) {
      return web.Blob(<JSAny>[value].toJS);
    }
    return null;
  }

  Future<web.Blob> _requireBlob(String path) async {
    final blob = await _blob(path);
    if (blob == null) throw StateError('Nothing is stored at $path');
    return blob;
  }

  static Future<Uint8List> _bytesOf(web.Blob blob) async {
    final buffer = await blob.arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  }

  void _forgetUrl(String path) {
    final url = _urls.remove(path);
    if (url != null) web.URL.revokeObjectURL(url);
  }

  @override
  Future<void> ensureDirectory(String path) async {}

  @override
  Future<bool> exists(String path) async => (await _files).has(path);

  @override
  Future<Uint8List> readBytes(String path) async =>
      _bytesOf(await _requireBlob(path));

  @override
  Future<Uint8List> readHead(String path, int length) async {
    final blob = await _requireBlob(path);
    return _bytesOf(blob.slice(0, length));
  }

  @override
  Future<void> writeBytes(
    String path,
    List<int> bytes, {
    String? mimeType,
  }) async {
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final blob = web.Blob(
      <JSAny>[data.toJS].toJS,
      web.BlobPropertyBag(type: mimeType ?? ''),
    );
    _forgetUrl(path);
    await (await _files).put(path, blob);
  }

  @override
  Future<int> writeStream(
    String path,
    Stream<List<int>> data, {
    String? mimeType,
  }) async {
    final parts = <JSAny>[];
    var size = 0;
    await for (final chunk in data) {
      final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      parts.add(bytes.toJS);
      size += bytes.length;
    }
    final blob = web.Blob(
      parts.toJS,
      web.BlobPropertyBag(type: mimeType ?? ''),
    );
    _forgetUrl(path);
    await (await _files).put(path, blob);
    return size;
  }

  @override
  Future<String?> readString(String path) async {
    final value = await (await _files).get(path);
    if (value == null) return null;
    if (value.isA<JSString>()) return (value as JSString).toDart;
    final blob = await _blob(path);
    return blob == null ? null : utf8.decode(await _bytesOf(blob));
  }

  @override
  Future<void> writeString(String path, String text) async {
    await (await _files).put(path, text.toJS);
  }

  @override
  Future<void> rename(String from, String to) async {
    final files = await _files;
    final value = await files.get(from);
    if (value == null) throw StateError('Nothing is stored at $from');
    await files.put(to, value);
    await files.delete(from);
    _forgetUrl(from);
    _forgetUrl(to);
  }

  @override
  Future<void> delete(String path) async {
    _forgetUrl(path);
    try {
      await (await _files).delete(path);
    } catch (_) {
      // Already gone or storage unavailable: the database row is what matters.
    }
  }

  @override
  Future<Uri> playableUri(String path) async {
    final cached = _urls[path];
    if (cached != null) return Uri.parse(cached);
    final url = web.URL.createObjectURL(await _requireBlob(path));
    _urls[path] = url;
    return Uri.parse(url);
  }
}

/// Artwork stored in IndexedDB, decoded like any other image.
@immutable
class StoredImage extends ImageProvider<StoredImage> {
  const StoredImage(this.path);

  final String path;

  @override
  Future<StoredImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(StoredImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _load(decode),
      scale: 1,
      debugLabel: path,
    );
  }

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await WebMediaStore.instance.readBytes(path);
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) => other is StoredImage && other.path == path;

  @override
  int get hashCode => path.hashCode;
}

/// The [MediaStore] for this platform.
MediaStore createMediaStore() => WebMediaStore.instance;

/// An image provider for stored artwork.
ImageProvider storedImageProvider(String path) => StoredImage(path);

/// Reads a stored file (artwork colours and similar small reads).
Future<Uint8List> readStoredBytes(String path) =>
    WebMediaStore.instance.readBytes(path);

/// The browser's SQLite (sql.js), saved to IndexedDB.
Future<DatabaseFactory> openWebDatabaseFactory() => openSqlJsDatabaseFactory();
