// Where MoneyBeats keeps its imported songs, artwork and caches.
//
// Phones and desktops use real files in the app's private folder. The web
// build keeps the same paths as keys in the browser's own storage
// (IndexedDB), so every service above this works the same everywhere.

import 'dart:typed_data';

export 'platform_storage_io.dart'
    if (dart.library.js_interop) 'platform_storage_web.dart';

/// Byte storage for app-managed media, addressed by path.
abstract class MediaStore {
  /// True when paths are real files that other code (background isolates,
  /// native plugins) can open directly.
  bool get usesRealFiles;

  /// Makes sure a folder exists (a no-op where folders aren't real).
  Future<void> ensureDirectory(String path);

  Future<bool> exists(String path);

  Future<Uint8List> readBytes(String path);

  /// The first [length] bytes (or fewer, for short files).
  Future<Uint8List> readHead(String path, int length);

  Future<void> writeBytes(String path, List<int> bytes, {String? mimeType});

  /// Writes [data] to [path] and returns the number of bytes written.
  Future<int> writeStream(
    String path,
    Stream<List<int>> data, {
    String? mimeType,
  });

  /// Text content, or null when there is none.
  Future<String?> readString(String path);

  Future<void> writeString(String path, String text);

  Future<void> rename(String from, String to);

  /// Deletes [path] if it exists. Never throws.
  Future<void> delete(String path);

  /// A URI the audio engine can play [path] from.
  Future<Uri> playableUri(String path);
}
