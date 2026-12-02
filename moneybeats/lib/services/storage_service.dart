// App-managed storage for imported music, artwork and the database.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:moneybeats/core/constants/app_constants.dart';
import 'package:moneybeats/platform/media_store.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// App-managed folders for imported music, extracted artwork and the
/// database. Everything MoneyBeats needs lives under one root, so imported
/// songs survive restarts and do not depend on where the user picked them.
///
/// The bytes themselves go through [files]: real files on phones and
/// desktops, the browser's IndexedDB on the web (same paths, used as keys).
class StorageService {
  StorageService(Directory root, {MediaStore? files})
    : rootPath = root.path,
      files = files ?? createMediaStore();

  /// The web build: paths are keys in the browser's storage.
  StorageService.web({MediaStore? files})
    : rootPath = '/moneybeats',
      files = files ?? createMediaStore();

  final String rootPath;
  final MediaStore files;

  Directory get root => Directory(rootPath);

  String get musicDirPath => p.join(rootPath, AppConstants.musicFolderName);
  String get artworkDirPath => p.join(rootPath, AppConstants.artworkFolderName);

  /// Cached waveform data (safe to delete; regenerated on demand).
  String get waveformDirPath =>
      p.join(rootPath, AppConstants.waveformFolderName);

  Directory get musicDir => Directory(musicDirPath);
  Directory get artworkDir => Directory(artworkDirPath);
  Directory get waveformDir => Directory(waveformDirPath);

  String get databasePath => p.join(rootPath, AppConstants.databaseFileName);

  /// Opens the platform's private application-support folder.
  ///
  /// Windows uses `%LOCALAPPDATA%` rather than the roaming profile so large
  /// music files are not synced across machines.
  static Future<StorageService> open() async {
    if (kIsWeb) return StorageService.web();
    Directory base;
    final localAppData = Platform.isWindows
        ? Platform.environment['LOCALAPPDATA']
        : null;
    if (localAppData != null && localAppData.isNotEmpty) {
      base = Directory(p.join(localAppData, 'MoneyBeats'));
    } else {
      base = await getApplicationSupportDirectory();
    }
    final storage = StorageService(base);
    await storage.ensureCreated();
    return storage;
  }

  Future<void> ensureCreated() async {
    await files.ensureDirectory(musicDirPath);
    await files.ensureDirectory(artworkDirPath);
    await files.ensureDirectory(waveformDirPath);
  }

  String waveformPath(String trackId) =>
      p.join(waveformDirPath, '$trackId.json');

  /// Absolute path for a file name stored in the database.
  String musicPath(String fileName) => p.join(musicDirPath, fileName);

  String artworkPath(String fileName) => p.join(artworkDirPath, fileName);

  /// The file name to store in the database for an absolute path.
  String relativeName(String absolutePath) => p.basename(absolutePath);

  Future<void> deleteQuietly(String? absolutePath) async {
    if (absolutePath == null) return;
    await files.delete(absolutePath);
  }
}
