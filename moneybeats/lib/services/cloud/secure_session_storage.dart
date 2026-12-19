// Keeps the sign-in session in the platform's secure storage (Android
// Keystore, Apple Keychain, Windows Credential Manager, the Linux secret
// service; encrypted browser storage on the web) instead of plain
// preferences.
//
// If a desktop has no secret service running, nothing is written in plain
// text: the session simply lives in memory, and the person signs in again
// next time.

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The few calls this file needs, so tests can swap the storage.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class PlatformSecretStore implements SecretStore {
  const PlatformSecretStore([
    this._storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(),
      lOptions: LinuxOptions(),
      webOptions: WebOptions(
        dbName: 'MoneyBeatsSecure',
        publicKey: 'MoneyBeatsSecure',
      ),
    ),
  ]);

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Falls back to memory when the platform store isn't available.
class _ResilientStore implements SecretStore {
  _ResilientStore(this._inner);

  final SecretStore _inner;
  final _memory = <String, String>{};
  bool _platformWorks = true;

  @override
  Future<String?> read(String key) async {
    if (_platformWorks) {
      try {
        return await _inner.read(key);
      } catch (e) {
        _degrade(e);
      }
    }
    return _memory[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (_platformWorks) {
      try {
        await _inner.write(key, value);
        return;
      } catch (e) {
        _degrade(e);
      }
    }
    _memory[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _memory.remove(key);
    if (_platformWorks) {
      try {
        await _inner.delete(key);
      } catch (e) {
        _degrade(e);
      }
    }
  }

  void _degrade(Object error) {
    _platformWorks = false;
    debugPrint(
      'Secure storage is unavailable here, so the sign-in only lasts until '
      'the app closes (${error.runtimeType}).',
    );
  }
}

/// The session store handed to Supabase Auth.
class SecureSessionStorage extends LocalStorage {
  SecureSessionStorage([SecretStore? store])
    : _store = _ResilientStore(store ?? const PlatformSecretStore());

  static const _sessionKey = 'moneybeats.auth.session';

  final SecretStore _store;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async =>
      (await _store.read(_sessionKey)) != null;

  @override
  Future<String?> accessToken() => _store.read(_sessionKey);

  @override
  Future<void> persistSession(String persistSessionString) =>
      _store.write(_sessionKey, persistSessionString);

  @override
  Future<void> removePersistedSession() => _store.delete(_sessionKey);
}

/// The PKCE verifier (used while an email link is open) in the same store.
class SecurePkceStorage extends GotrueAsyncStorage {
  SecurePkceStorage([SecretStore? store])
    : _store = _ResilientStore(store ?? const PlatformSecretStore());

  final SecretStore _store;

  @override
  Future<String?> getItem({required String key}) => _store.read('pkce.$key');

  @override
  Future<void> setItem({required String key, required String value}) =>
      _store.write('pkce.$key', value);

  @override
  Future<void> removeItem({required String key}) => _store.delete('pkce.$key');
}
