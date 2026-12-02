// Where the MoneyBeats cloud lives, per build. Values come from
// --dart-define (or --dart-define-from-file=config/env/<name>.json), so no
// credentials are written into the source code.
//
// Only the *publishable* (public) key may ever be built into the app. A
// secret / service-role key is refused outright, even if someone passes
// one by mistake.

import 'dart:convert';

import 'package:flutter/foundation.dart';

enum CloudEnvironment { development, staging, production }

@immutable
class CloudConfig {
  const CloudConfig({
    required this.environment,
    this.url = '',
    this.publishableKey = '',
    this.authRedirectUrl = '',
    this.problem,
  });

  /// From the build's --dart-define values.
  factory CloudConfig.fromEnvironment() => CloudConfig.resolve(
    environment: const String.fromEnvironment(
      'MONEYBEATS_ENV',
      defaultValue: 'development',
    ),
    url: const String.fromEnvironment('SUPABASE_URL'),
    publishableKey: const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    authRedirectUrl: const String.fromEnvironment(
      'MONEYBEATS_AUTH_REDIRECT_URL',
    ),
  );

  /// Validates raw values. Anything unsafe leaves the cloud switched off
  /// (with the reason in [problem]) and the app works as before, offline.
  factory CloudConfig.resolve({
    required String environment,
    required String url,
    required String publishableKey,
    String authRedirectUrl = '',
  }) {
    final env = CloudEnvironment.values.firstWhere(
      (e) => e.name == environment.trim().toLowerCase(),
      orElse: () => CloudEnvironment.development,
    );
    final cleanUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    final key = publishableKey.trim();

    CloudConfig off(String? problem) =>
        CloudConfig(environment: env, problem: problem);

    if (cleanUrl.isEmpty && key.isEmpty) return off(null);
    if (cleanUrl.isEmpty || key.isEmpty) {
      return off('Both SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY are needed.');
    }
    final uri = Uri.tryParse(cleanUrl);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return off('SUPABASE_URL is not a valid address.');
    }
    final local =
        uri.host == 'localhost' ||
        uri.host == '127.0.0.1' ||
        uri.host == '10.0.2.2';
    if (uri.scheme != 'https' &&
        !(local && env == CloudEnvironment.development)) {
      return off('The cloud address must use HTTPS outside local development.');
    }
    if (isPrivilegedKey(key)) {
      return off(
        'A secret key was supplied. Only the publishable key may be built into '
        'the app.',
      );
    }
    return CloudConfig(
      environment: env,
      url: cleanUrl,
      publishableKey: key,
      authRedirectUrl: authRedirectUrl.trim(),
    );
  }

  final CloudEnvironment environment;
  final String url;
  final String publishableKey;

  /// Where email links (confirmation, password reset) send people back to.
  /// Empty: the app's own link on phones and desktop, the page itself on
  /// the web.
  final String authRedirectUrl;

  /// Why the cloud is switched off, when it was configured but unsafe.
  final String? problem;

  bool get isConfigured => url.isNotEmpty && publishableKey.isNotEmpty;

  /// The link the apps register for email confirmation and password reset.
  static const appCallback = 'moneybeats://auth-callback';

  /// True for keys that must never ship in an app: new-style secret keys,
  /// and legacy JWT keys whose role isn't `anon`.
  static bool isPrivilegedKey(String key) {
    if (key.startsWith('sb_secret_')) return true;
    final parts = key.split('.');
    if (parts.length != 3) return false;
    try {
      final payload = utf8.decode(
        base64Url.decode(base64Url.normalize(parts[1])),
      );
      final role = (jsonDecode(payload) as Map)['role'];
      return role != 'anon';
    } catch (_) {
      // Not a readable token: refuse it rather than guess.
      return true;
    }
  }
}
