// A small key-value store on top of the browser's IndexedDB (web only).

import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// One IndexedDB object store, used for songs, artwork, waveforms and the
/// database file. Keys are the same paths the native build uses for files.
class IdbFiles {
  IdbFiles._(this._db);

  static const _databaseName = 'moneybeats';
  static const _storeName = 'files';

  final web.IDBDatabase _db;

  static Future<IdbFiles>? _opening;

  /// Opens (once) the app's IndexedDB database.
  static Future<IdbFiles> open() => _opening ??= _open();

  static Future<IdbFiles> _open() {
    final completer = Completer<IdbFiles>();
    final request = web.window.indexedDB.open(_databaseName, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result! as web.IDBDatabase;
      if (!db.objectStoreNames.contains(_storeName)) {
        db.createObjectStore(_storeName);
      }
    }).toJS;
    request.onsuccess = ((web.Event _) {
      completer.complete(IdbFiles._(request.result! as web.IDBDatabase));
    }).toJS;
    request.onerror = ((web.Event _) {
      _opening = null;
      completer.completeError(
        StateError(
          "This browser's storage isn't available "
          '(${request.error?.message ?? 'unknown reason'}).',
        ),
      );
    }).toJS;
    _askToKeepData();
    return completer.future;
  }

  /// Asks the browser not to clear the library when space runs low.
  static void _askToKeepData() {
    try {
      unawaited(
        web.window.navigator.storage.persist().toDart.then(
          (_) {},
          onError: (Object _) {},
        ),
      );
    } catch (_) {
      // Older browsers: storage is still kept, just not guaranteed.
    }
  }

  web.IDBObjectStore _objects(String mode) =>
      _db.transaction(_storeName.toJS, mode).objectStore(_storeName);

  static Future<JSAny?> _done(web.IDBRequest request) {
    final completer = Completer<JSAny?>();
    request.onsuccess = ((web.Event _) {
      completer.complete(request.result);
    }).toJS;
    request.onerror = ((web.Event _) {
      completer.completeError(
        StateError(request.error?.message ?? 'Browser storage error'),
      );
    }).toJS;
    return completer.future;
  }

  Future<JSAny?> get(String key) => _done(_objects('readonly').get(key.toJS));

  Future<void> put(String key, JSAny value) =>
      _done(_objects('readwrite').put(value, key.toJS));

  Future<void> delete(String key) =>
      _done(_objects('readwrite').delete(key.toJS));

  Future<bool> has(String key) async {
    final count = await _done(_objects('readonly').count(key.toJS));
    return count != null && (count as JSNumber).toDartInt > 0;
  }
}
