// The web build's database: SQLite compiled to WebAssembly (sql.js), plugged
// into sqflite through its method protocol. Every repository runs the same
// SQL as on phones and desktops. The database file is kept in IndexedDB and
// saved shortly after each change.

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/foundation.dart';
import 'package:moneybeats/platform/idb_files.dart';
import 'package:sqflite_common/sqlite_api.dart';
// ignore: implementation_imports
import 'package:sqflite_common/src/exception.dart'
    show SqfliteDatabaseException;
// ignore: implementation_imports
import 'package:sqflite_common/src/mixin/factory.dart'
    show buildDatabaseFactory;
import 'package:web/web.dart' as web;

@JS('initSqlJs')
external JSPromise<JSObject> _initSqlJs(JSObject config);

extension type _SqlDb._(JSObject _) implements JSObject {
  external _SqlStatement prepare(String sql);
  external JSAny run(String sql, [JSArray<JSAny?> params]);
  external int getRowsModified();
  external JSUint8Array export();
}

extension type _SqlStatement._(JSObject _) implements JSObject {
  external bool bind(JSArray<JSAny?> params);
  external bool step();
  external JSArray<JSAny?> get();
  external JSArray<JSString> getColumnNames();
  external bool free();
}

/// Builds a sqflite [DatabaseFactory] backed by sql.js and IndexedDB.
Future<DatabaseFactory> openSqlJsDatabaseFactory({
  String assetsPath = 'sqljs/',
}) async {
  final config = JSObject()
    ..setProperty(
      'locateFile'.toJS,
      ((JSString file) => '$assetsPath${file.toDart}'.toJS).toJS,
    );
  final sql = await _initSqlJs(config).toDart;
  final files = await IdbFiles.open();
  final handler = _SqlJsHandler(sql, files);
  return buildDatabaseFactory(tag: 'sqljs', invokeMethod: handler.handle);
}

class _OpenDatabase {
  _OpenDatabase(this.id, this.path, this.db);

  final int id;
  final String path;
  final _SqlDb db;
  bool inTransaction = false;
  bool dirty = false;
  Timer? saveTimer;

  /// PRAGMAs that sql.js forgets when it exports (it reopens the file).
  final pragmas = <String>[];
}

class _SqlJsHandler {
  _SqlJsHandler(this._sql, this._files) {
    // Save straight away when the tab is hidden or closed.
    void flushAll() {
      for (final db in _databases.values) {
        unawaited(_save(db));
      }
    }

    web.window.addEventListener('pagehide', ((web.Event _) => flushAll()).toJS);
    web.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (web.document.visibilityState == 'hidden') flushAll();
      }).toJS,
    );
  }

  final JSObject _sql;
  final IdbFiles _files;
  final _databases = <int, _OpenDatabase>{};
  final _byPath = <String, _OpenDatabase>{};
  var _lastId = 0;

  static String _key(String path) => 'db:$path';

  Future<dynamic> handle(String method, [Object? arguments]) async {
    final args = arguments is Map ? arguments : const <Object?, Object?>{};
    try {
      switch (method) {
        case 'openDatabase':
          return await _open(args['path']! as String);
        case 'closeDatabase':
          final db = _databases.remove(args['id']);
          if (db != null) {
            _byPath.remove(db.path);
            await _save(db);
          }
          return null;
        case 'execute':
          final db = _db(args);
          _execute(db, args['sql']! as String, args['arguments'] as List?);
          return null;
        case 'insert':
          final db = _db(args);
          return _insert(
            db,
            args['sql']! as String,
            args['arguments'] as List?,
          );
        case 'update':
          final db = _db(args);
          return _update(
            db,
            args['sql']! as String,
            args['arguments'] as List?,
          );
        case 'query':
          final db = _db(args);
          return _query(db, args['sql']! as String, args['arguments'] as List?);
        case 'batch':
          return _batch(_db(args), args);
        case 'getDatabasesPath':
          return '/moneybeats';
        case 'databaseExists':
          return await _files.has(_key(args['path']! as String));
        case 'deleteDatabase':
          final path = args['path']! as String;
          final open = _byPath.remove(path);
          if (open != null) _databases.remove(open.id);
          await _files.delete(_key(path));
          return null;
        case 'options':
        case 'debugMode':
          return null;
        default:
          throw UnsupportedError('$method is not supported in the browser.');
      }
    } on DatabaseException {
      rethrow;
    } on UnsupportedError {
      rethrow;
    } catch (e) {
      throw SqfliteDatabaseException('$e', null);
    }
  }

  _OpenDatabase _db(Map args) {
    final db = _databases[args['id']];
    if (db == null) throw SqfliteDatabaseException('Database is closed', null);
    return db;
  }

  Future<Map<String, Object?>> _open(String path) async {
    final existing = _byPath[path];
    if (existing != null) return {'id': existing.id};
    final stored = await _files.get(_key(path));
    final ctor = _sql.getProperty<JSFunction>('Database'.toJS);
    final _SqlDb db;
    if (stored != null && stored.isA<JSUint8Array>()) {
      db = ctor.callAsConstructor<_SqlDb>(stored);
    } else if (stored != null && stored.isA<web.Blob>()) {
      final buffer = await (stored as web.Blob).arrayBuffer().toDart;
      db = ctor.callAsConstructor<_SqlDb>(buffer.toDart.asUint8List().toJS);
    } else {
      db = ctor.callAsConstructor<_SqlDb>();
    }
    final open = _OpenDatabase(++_lastId, path, db);
    _databases[open.id] = open;
    _byPath[path] = open;
    return {'id': open.id};
  }

  // ------------------------------------------------------------ statements

  static final _begin = RegExp(r'^\s*BEGIN\b', caseSensitive: false);
  static final _end = RegExp(
    r'^\s*(COMMIT|END|ROLLBACK)\b',
    caseSensitive: false,
  );
  static final _pragmaToKeep = RegExp(
    r'^\s*PRAGMA\s+foreign_keys\s*=',
    caseSensitive: false,
  );
  static final _readOnly = RegExp(
    r'^\s*(SELECT|PRAGMA\s+\w+\s*;?\s*$)',
    caseSensitive: false,
  );

  void _run(_OpenDatabase db, String sql, List? args) {
    if (args == null || args.isEmpty) {
      db.db.run(sql);
    } else {
      db.db.run(sql, _jsArgs(args));
    }
  }

  void _execute(_OpenDatabase db, String sql, List? args) {
    _run(db, sql, args);
    if (_begin.hasMatch(sql)) {
      db.inTransaction = true;
      return;
    }
    if (_end.hasMatch(sql)) {
      db.inTransaction = false;
      _changed(db);
      return;
    }
    if (_pragmaToKeep.hasMatch(sql)) db.pragmas.add(sql);
    if (!_readOnly.hasMatch(sql)) _changed(db);
  }

  int? _insert(_OpenDatabase db, String sql, List? args) {
    _run(db, sql, args);
    _changed(db);
    if (db.db.getRowsModified() == 0) return null;
    final rows = _query(db, 'SELECT last_insert_rowid()', null)['rows']!;
    return ((rows as List).first as List).first as int?;
  }

  int _update(_OpenDatabase db, String sql, List? args) {
    _run(db, sql, args);
    _changed(db);
    return db.db.getRowsModified();
  }

  Map<String, Object?> _query(_OpenDatabase db, String sql, List? args) {
    final statement = db.db.prepare(sql);
    try {
      if (args != null && args.isNotEmpty) statement.bind(_jsArgs(args));
      final columns = [
        for (final c in statement.getColumnNames().toDart) c.toDart,
      ];
      final rows = <List<Object?>>[];
      while (statement.step()) {
        rows.add([for (final v in statement.get().toDart) _toDart(v)]);
      }
      return {'columns': columns, 'rows': rows};
    } finally {
      statement.free();
    }
  }

  List<Map<String, Object?>>? _batch(_OpenDatabase db, Map args) {
    final operations = (args['operations'] as List?) ?? const [];
    final noResult = args['noResult'] == true;
    final continueOnError = args['continueOnError'] == true;
    final results = noResult ? null : <Map<String, Object?>>[];
    for (final raw in operations) {
      final op = raw as Map;
      final sql = op['sql']! as String;
      final sqlArgs = op['arguments'] as List?;
      try {
        final Object? result = switch (op['method']) {
          'insert' => _insert(db, sql, sqlArgs),
          'update' => _update(db, sql, sqlArgs),
          'query' => _query(db, sql, sqlArgs),
          _ => () {
            _execute(db, sql, sqlArgs);
            return null;
          }(),
        };
        results?.add({'result': result});
      } catch (e) {
        if (!continueOnError) rethrow;
        results?.add({
          'error': {'message': '$e'},
        });
      }
    }
    return results;
  }

  // ----------------------------------------------------------- persistence

  void _changed(_OpenDatabase db) {
    db.dirty = true;
    if (db.inTransaction) return;
    db.saveTimer?.cancel();
    db.saveTimer = Timer(const Duration(milliseconds: 250), () {
      unawaited(_save(db));
    });
  }

  Future<void> _save(_OpenDatabase db) async {
    if (!db.dirty) return;
    if (db.inTransaction) {
      _changed(db);
      return;
    }
    db.saveTimer?.cancel();
    db.dirty = false;
    try {
      final bytes = db.db.export();
      // Exporting reopens the database file, which resets connection
      // settings such as foreign keys.
      for (final pragma in db.pragmas) {
        db.db.run(pragma);
      }
      await _files.put(_key(db.path), bytes);
    } catch (e) {
      db.dirty = true;
      debugPrint('Could not save the library in this browser: $e');
    }
  }

  // ------------------------------------------------------------- values

  static JSArray<JSAny?> _jsArgs(List args) => [
    for (final a in args)
      switch (a) {
        null => null,
        final bool b => (b ? 1 : 0).toJS,
        final num n => n.toJS,
        final String s => s.toJS,
        final Uint8List bytes => bytes.toJS,
        final List<int> bytes => Uint8List.fromList(bytes).toJS,
        _ => '$a'.toJS,
      },
  ].toJS;

  static Object? _toDart(JSAny? value) {
    if (value == null) return null;
    if (value.isA<JSString>()) return (value as JSString).toDart;
    if (value.isA<JSNumber>()) {
      final d = (value as JSNumber).toDartDouble;
      final isWhole = d == d.truncateToDouble() && d.abs() < 9007199254740992;
      return isWhole ? d.toInt() : d;
    }
    if (value.isA<JSUint8Array>()) return (value as JSUint8Array).toDart;
    return value.dartify();
  }
}
