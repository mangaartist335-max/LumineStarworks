// This app install's identity for the cloud: a random id made once and kept
// locally, plus a plain description. No hardware identifiers are read.

import 'package:flutter/foundation.dart';
import 'package:moneybeats/repositories/settings_repository.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:uuid/uuid.dart';

class DeviceIdentityStore {
  DeviceIdentityStore(this._settings, {Uuid? uuid, String? platform})
    : _uuid = uuid ?? const Uuid(),
      _platformOverride = platform;

  static const _key = 'cloud.device_id';

  final SettingsRepository _settings;
  final Uuid _uuid;
  final String? _platformOverride;

  Future<DeviceIdentity> current() async {
    var id = await _settings.getString(_key);
    if (id == null) {
      id = _uuid.v4();
      await _settings.setString(_key, id);
    }
    final platform = _platformOverride ?? platformCode;
    return DeviceIdentity(
      deviceId: id,
      deviceName: nameFor(platform),
      platform: platform,
    );
  }

  /// Forgets this install's id (after it was removed from an account), so
  /// signing in again registers it as a new device.
  Future<void> reset() => _settings.remove(_key);

  static String get platformCode {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.windows => 'windows',
      TargetPlatform.macOS => 'macos',
      _ => 'linux',
    };
  }

  static String nameFor(String platform) => switch (platform) {
    'android' => 'Android phone',
    'ios' => 'iPhone or iPad',
    'windows' => 'Windows PC',
    'macos' => 'Mac',
    'web' => 'Web browser',
    _ => 'Linux computer',
  };
}
