// In-memory stand-ins for dart:io files, so the tag reader can parse songs
// that live in the browser's storage instead of on disk.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// A read-only "file" holding [bytes]. Only what the tag reader needs is
/// implemented; anything else throws.
class MemoryFile implements File {
  MemoryFile(this.bytes, this.path);

  final Uint8List bytes;

  @override
  final String path;

  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) {
    if (mode != FileMode.read) {
      throw UnsupportedError('MemoryFile is read-only');
    }
    return MemoryRandomAccessFile(bytes, path);
  }

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async =>
      openSync(mode: mode);

  @override
  int lengthSync() => bytes.length;

  @override
  Future<int> length() async => bytes.length;

  @override
  Uint8List readAsBytesSync() => bytes;

  @override
  Future<Uint8List> readAsBytes() async => bytes;

  @override
  bool existsSync() => true;

  @override
  Future<bool> exists() async => true;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('MemoryFile does not support this operation');
}

/// Random access over an in-memory buffer.
class MemoryRandomAccessFile implements RandomAccessFile {
  MemoryRandomAccessFile(this._bytes, this.path);

  final Uint8List _bytes;
  int _position = 0;

  @override
  final String path;

  @override
  Uint8List readSync(int count) {
    final end = math.min<int>(
      _bytes.length,
      _position + math.max<int>(0, count),
    );
    final start = math.min<int>(_position, end);
    final chunk = Uint8List.sublistView(_bytes, start, end);
    _position = end;
    return Uint8List.fromList(chunk);
  }

  @override
  Future<Uint8List> read(int count) async => readSync(count);

  @override
  int readByteSync() {
    if (_position >= _bytes.length) return -1;
    return _bytes[_position++];
  }

  @override
  Future<int> readByte() async => readByteSync();

  @override
  int readIntoSync(List<int> buffer, [int start = 0, int? end]) {
    final stop = end ?? buffer.length;
    final available = math.max<int>(0, _bytes.length - _position);
    final count = math.min<int>(stop - start, available);
    for (var i = 0; i < count; i++) {
      buffer[start + i] = _bytes[_position + i];
    }
    _position += count;
    return count;
  }

  @override
  Future<int> readInto(List<int> buffer, [int start = 0, int? end]) async =>
      readIntoSync(buffer, start, end);

  @override
  void setPositionSync(int position) {
    _position = position.clamp(0, _bytes.length);
  }

  @override
  Future<RandomAccessFile> setPosition(int position) async {
    setPositionSync(position);
    return this;
  }

  @override
  int positionSync() => _position;

  @override
  Future<int> position() async => _position;

  @override
  int lengthSync() => _bytes.length;

  @override
  Future<int> length() async => _bytes.length;

  @override
  void closeSync() {}

  @override
  Future<void> close() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    'MemoryRandomAccessFile does not support this operation',
  );
}
