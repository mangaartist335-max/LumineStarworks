// The app's real Supabase code and sync engine against a LOCAL Supabase
// stack: two accounts, two devices, real email confirmation (Mailpit),
// Row Level Security, versions, deletions, revocation and account deletion.
//
// Skipped unless MB_SUPABASE_URL, MB_PUBLISHABLE_KEY and MB_MAILPIT_URL are
// set (tool/cloud_app_test.sh sets them from `supabase status`). Refuses to
// run against anything but localhost.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moneybeats/core/config/cloud_config.dart';
import 'package:moneybeats/models/audio_effects.dart';
import 'package:moneybeats/models/commercial.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/models/rewards.dart';
import 'package:moneybeats/repositories/account_data_repository.dart';
import 'package:moneybeats/repositories/audio_preset_repository.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/repositories/playlist_repository.dart';
import 'package:moneybeats/services/cloud/account_scope.dart';
import 'package:moneybeats/services/cloud/cloud_backend.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/cloud/device_identity_store.dart';
import 'package:moneybeats/services/cloud/supabase_cloud.dart';
import 'package:moneybeats/services/commercial/campaign_services.dart';
import 'package:moneybeats/services/sync/cloud_sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, AuthFlowType, SupabaseClient;

import '../helpers/test_env.dart';

final _env = Platform.environment;
final _url = _env['MB_SUPABASE_URL'] ?? '';
final _key = _env['MB_PUBLISHABLE_KEY'] ?? '';
final _mailpit = _env['MB_MAILPIT_URL'] ?? '';
final _serviceKey = _env['MB_SERVICE_KEY'] ?? '';
final _skip = _url.isEmpty || _key.isEmpty || _mailpit.isEmpty
    ? 'Set MB_SUPABASE_URL, MB_PUBLISHABLE_KEY and MB_MAILPIT_URL (local stack only)'
    : (Uri.parse(_url).host != '127.0.0.1' &&
          Uri.parse(_url).host != 'localhost')
    ? 'Only runs against a local stack'
    : false;

const _password = 'Listen2Music!';

/// One app install: its own database, Supabase client and sync engine.
class _Device {
  _Device._(this.env, this.client, this.cloud, this.scope, this.platform);

  final TestEnv env;
  final SupabaseClient client;
  final CloudBackend cloud;
  final AccountScope scope;
  final String platform;
  late final sessions = ListeningSessionRepository(env.database, scope: scope);
  late final presets = AudioPresetRepository(
    env.database,
    env.settings,
    scope: scope,
  );
  late final playlists = PlaylistRepository(env.database, scope: scope);
  late final data = AccountDataRepository(env.database);
  late final devices = DeviceIdentityStore(env.settings, platform: platform);
  var revoked = 0;
  var expired = 0;
  late final sync =
      CloudSyncService(
          cloud: cloud,
          data: data,
          settings: env.settings,
          devices: devices,
          debounce: const Duration(days: 1),
          periodic: const Duration(days: 1),
        )
        ..onDeviceRevoked = (() => revoked++)
        ..onSessionExpired = (() => expired++);

  static Future<_Device> create(String platform) async {
    // Each device needs its own database file (in-memory databases are
    // shared within one process).
    final folder = await Directory.systemTemp.createTemp('mb_device_');
    final env = await TestEnv.create(
      databasePath: '${folder.path}/$platform.db',
    );
    final client = SupabaseClient(
      _url,
      _key,
      authOptions: const AuthClientOptions(
        authFlowType: AuthFlowType.implicit,
        autoRefreshToken: false,
      ),
    );
    final config = CloudConfig.resolve(
      environment: 'development',
      url: _url,
      publishableKey: _key,
    );
    return _Device._(
      env,
      client,
      supabaseCloudBackend(client, config),
      AccountScope(),
      platform,
    );
  }

  Future<String> signIn(String email) async {
    final user = await cloud.auth.signIn(email: email, password: _password);
    scope.signIn(user.id);
    return user.id;
  }

  Future<void> dispose() async {
    await sync.dispose();
    await client.dispose();
    await env.dispose();
  }
}

Future<void> _confirm(String email) async {
  for (var i = 0; i < 40; i++) {
    final search = jsonDecode(
      (await http.get(
        Uri.parse(
          '$_mailpit/api/v1/search?query=${Uri.encodeQueryComponent('to:$email')}',
        ),
      )).body,
    ) as Map<String, dynamic>;
    final messages = (search['messages'] as List).cast<Map<String, dynamic>>();
    final message = messages
        .where((m) => '${m['Subject']}'.toLowerCase().contains('confirm'))
        .firstOrNull;
    if (message != null) {
      final full = jsonDecode(
        (await http.get(Uri.parse('$_mailpit/api/v1/message/${message['ID']}')))
            .body,
      ) as Map<String, dynamic>;
      final link = RegExp(r'(https?://\S+/auth/v1/verify\S+)')
          .firstMatch('${full['Text']}')!
          .group(1)!;
      final request = http.Request(
        'GET',
        Uri.parse(link.replaceAll('&amp;', '&')),
      )..followRedirects = false;
      await (await http.Client().send(request)).stream.drain<void>();
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  fail('No confirmation email for $email');
}

void main() {
  final run = DateTime.now().millisecondsSinceEpoch.toRadixString(36);
  final anaEmail = 'ana.app.$run@example.test';
  final benEmail = 'ben.app.$run@example.test';
  late _Device anaPhone;
  late _Device anaLaptop;
  late _Device benPhone;
  late String ana;

  setUpAll(() async {
    if (_skip != false) return;
    anaPhone = await _Device.create('android');
    anaLaptop = await _Device.create('linux');
    benPhone = await _Device.create('ios');
  });

  tearDownAll(() async {
    if (_skip != false) return;
    await anaPhone.dispose();
    await anaLaptop.dispose();
    await benPhone.dispose();
  });

  test('registration, email confirmation and sign-in', () async {
    final outcome = await anaPhone.cloud.auth.signUp(
      email: anaEmail,
      password: _password,
      username: 'ana_$run',
      displayName: 'Ana',
    );
    expect(outcome, SignUpOutcome.confirmationSent);
    await expectLater(
      anaPhone.cloud.auth.signIn(email: anaEmail, password: _password),
      throwsA(
        isA<CloudFailure>().having(
          (f) => f.code,
          'code',
          CloudFailureCode.emailNotConfirmed,
        ),
      ),
    );
    await _confirm(anaEmail);
    ana = await anaPhone.signIn(anaEmail);
    await expectLater(
      anaPhone.cloud.auth.signIn(email: anaEmail, password: 'WrongPass99'),
      throwsA(
        isA<CloudFailure>().having(
          (f) => f.code,
          'code',
          CloudFailureCode.invalidCredentials,
        ),
      ),
    );
    ana = await anaPhone.signIn(anaEmail);

    await benPhone.cloud.auth.signUp(
      email: benEmail,
      password: _password,
      username: 'ben_$run',
      displayName: 'Ben',
    );
    await _confirm(benEmail);
    await benPhone.signIn(benEmail);
  }, skip: _skip);

  test('profile, username rules, preferences and picture', () async {
    final profile = await anaPhone.cloud.profiles.fetchProfile();
    expect(profile.username, 'ana_$run');
    final updated = await anaPhone.cloud.profiles.updateProfile(
      displayName: 'Ana B.',
      username: 'ana_b_$run',
    );
    expect(updated.displayName, 'Ana B.');

    await expectLater(
      benPhone.cloud.profiles.updateProfile(username: 'ana_b_$run'),
      throwsA(
        isA<CloudFailure>().having(
          (f) => f.code,
          'code',
          CloudFailureCode.usernameTaken,
        ),
      ),
    );
    await expectLater(
      benPhone.cloud.profiles.updateProfile(username: 'Not Valid!'),
      throwsA(
        isA<CloudFailure>().having(
          (f) => f.code,
          'code',
          CloudFailureCode.invalidInput,
        ),
      ),
    );

    final prefs = await anaPhone.cloud.profiles.fetchPreferences();
    final saved = await anaPhone.cloud.profiles.updatePreferences(
      prefs,
      listeningHistoryEnabled: true,
    );
    expect(saved.version, prefs.version + 1);
    await expectLater(
      anaPhone.cloud.profiles.updatePreferences(prefs, cloudSyncEnabled: false),
      throwsA(
        isA<CloudFailure>().having(
          (f) => f.code,
          'code',
          CloudFailureCode.conflict,
        ),
      ),
    );

    // A 1x1 PNG.
    final png = Uint8List.fromList(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      ),
    );
    final withPicture = await anaPhone.cloud.profiles.uploadAvatar(png, 'png');
    expect(withPicture.avatarPath, startsWith('$ana/'));
    final link = await anaPhone.cloud.profiles.avatarUrl(
      withPicture.avatarPath!,
    );
    expect((await http.get(Uri.parse(link!))).statusCode, 200);
    final without = await anaPhone.cloud.profiles.removeAvatar();
    expect(without.avatarPath, isNull);
  }, skip: _skip);

  test(
    'two devices sync presets, playlists and listening; others see nothing',
    () async {
      final phone = anaPhone;
      final start = DateTime.now().toUtc().subtract(
        const Duration(minutes: 30),
      );
      for (var i = 0; i < 3; i++) {
        final at = start.add(Duration(minutes: i * 4));
        await phone.sessions.finalize(
          ListeningSession(
            id: 'phone-$run-$i',
            trackId: null,
            trackTitle: 'Song $i',
            startedAt: at,
            endedAt: at.add(const Duration(minutes: 3)),
            status: ListeningSessionStatus.completed,
            createdAt: at,
            updatedAt: at.add(const Duration(minutes: 3)),
            policyVersion: 1,
            elapsed: const Duration(minutes: 3),
            mediaDuration: const Duration(minutes: 3),
            mediaContentPlayed: const Duration(minutes: 3),
            uniqueContentPlayed: const Duration(minutes: 3),
          ),
        );
      }
      final preset = await phone.presets.create(
        'Phone sound',
        AudioEffectSettings.original,
      );
      await phone.playlists.create('Road Trip');

      await phone.sync.start(ana);
      final status = await phone.sync.syncNow();
      expect(status.phase, SyncPhase.idle, reason: status.message);
      expect(status.pending, 0);
      expect(await phone.data.syncedListeningCount(ana), 3);

      // The laptop signs in and gets the presets and playlists.
      await anaLaptop.signIn(anaEmail);
      await anaLaptop.sync.start(ana);
      expect((await anaLaptop.sync.syncNow()).phase, SyncPhase.idle);
      expect(
        (await anaLaptop.presets.getCustom()).map((p) => p.name),
        contains('Phone sound'),
      );
      expect(
        (await anaLaptop.playlists.getAll()).map((p) => p.name),
        contains('Road Trip'),
      );

      // Edits and deletions travel back.
      await anaLaptop.presets.rename(preset.id, 'Laptop sound');
      await anaLaptop.sync.syncNow();
      await phone.sync.syncNow();
      expect((await phone.presets.getById(preset.id))!.name, 'Laptop sound');
      await phone.presets.delete(preset.id);
      await phone.sync.syncNow();
      await anaLaptop.sync.syncNow();
      expect(await anaLaptop.presets.getById(preset.id), isNull);

      // Both of Ana's devices are listed; Ben sees none of it.
      final devices = await phone.cloud.devices.list();
      expect(devices.map((d) => d.platform).toSet(), {'android', 'linux'});
      await benPhone.sync.start(benPhone.scope.userId!);
      await benPhone.sync.syncNow();
      expect(await benPhone.presets.getCustom(), isEmpty);
      expect(await benPhone.playlists.getAll(), isEmpty);
      expect(await benPhone.cloud.devices.list(), hasLength(1));
      final export = await benPhone.cloud.account.exportData();
      expect(jsonEncode(export), isNot(contains(ana)));
    },
    skip: _skip,
  );

  test('privacy: consent, clearing history and export', () async {
    await anaPhone.cloud.account.grantConsent(ConsentType.research, '2026-11');
    expect(
      await anaPhone.cloud.account.activeConsents(),
      contains(ConsentType.research),
    );
    await anaPhone.cloud.account.revokeConsent(ConsentType.research);
    expect(await anaPhone.cloud.account.activeConsents(), isEmpty);

    final before = await anaPhone.cloud.account.exportData();
    expect((before['listening_records'] as List), hasLength(3));
    expect(await anaPhone.cloud.listening.clearHistory(), 3);
    final after = await anaPhone.cloud.account.exportData();
    expect((after['listening_records'] as List), isEmpty);
  }, skip: _skip);

  test('removing a device stops it syncing', () async {
    final laptopId = (await anaLaptop.devices.current()).deviceId;
    await anaPhone.cloud.devices.revoke(laptopId);
    // The laptop finds out the next time it talks to the sync service.
    final at = DateTime.now().toUtc().subtract(const Duration(minutes: 5));
    await anaLaptop.sessions.finalize(
      ListeningSession(
        id: 'laptop-$run',
        trackId: null,
        trackTitle: 'Laptop song',
        startedAt: at,
        endedAt: at.add(const Duration(minutes: 3)),
        status: ListeningSessionStatus.completed,
        createdAt: at,
        updatedAt: at.add(const Duration(minutes: 3)),
        policyVersion: 1,
        elapsed: const Duration(minutes: 3),
        mediaDuration: const Duration(minutes: 3),
        mediaContentPlayed: const Duration(minutes: 3),
        uniqueContentPlayed: const Duration(minutes: 3),
      ),
    );
    final status = await anaLaptop.sync.syncNow();
    expect(status.phase, SyncPhase.error);
    // Its server session is gone, so the server refuses it outright and the
    // app signs it out.
    expect(anaLaptop.revoked + anaLaptop.expired, 1);
    expect(await anaLaptop.data.syncedListeningCount(ana), 0);
    // Its server session was ended, so it can't refresh its sign-in either.
    await expectLater(
      anaLaptop.cloud.auth.refreshSession(),
      throwsA(isA<CloudFailure>()),
    );
  }, skip: _skip);

  test(
    'funded campaigns: join, listen, submit and see the commitment',
    () async {
      // A sandbox business sets up and funds a test campaign (development
      // database only), using the Data API like MoneyBeats Business does.
      Map<String, String> headers(String? token) => {
        'apikey': token == null ? _serviceKey : _key,
        'Authorization': 'Bearer ${token ?? _serviceKey}',
        'Content-Type': 'application/json',
      };
      Future<dynamic> call(String path, Object body, {String? token}) async {
        final res = await http.post(
          Uri.parse('$_url$path'),
          headers: headers(token),
          body: jsonEncode(body),
        );
        expect(res.statusCode, inInclusiveRange(200, 204), reason: res.body);
        return res.body.isEmpty ? null : jsonDecode(res.body);
      }

      final ownerEmail = 'olive.app.$run@example.test';
      await call('/auth/v1/admin/users', {
        'email': ownerEmail,
        'password': _password,
        'email_confirm': true,
      });
      final owner = (await call('/auth/v1/token?grant_type=password', {
        'email': ownerEmail,
        'password': _password,
      }, token: _key)) as Map<String, dynamic>;
      final ownerToken = owner['access_token'] as String;
      final org = await call('/rest/v1/rpc/business_create_organization', {
        'p_name': 'Olive Test Studio $run',
        'p_type': 'record_label',
        'p_country': 'US',
        'p_sandbox': true,
      }, token: ownerToken);
      await call('/rest/v1/rpc/business_accept_terms', {
        'p_org': org,
        'p_terms_version': 'business-terms-2026-11-draft',
      }, token: ownerToken);
      final campaign = await call('/rest/v1/rpc/business_save_campaign', {
        'p_org': org,
        'p_campaign': null,
        'p_input': {
          'campaign_type': 'sponsored_listening',
          'campaign_name': 'Sandbox listening $run',
          'campaign_description': 'A clearly labelled test campaign.',
          'starts_at': DateTime.now()
              .toUtc()
              .subtract(const Duration(minutes: 5))
              .toIso8601String(),
          'ends_at': DateTime.now()
              .toUtc()
              .add(const Duration(days: 2))
              .toIso8601String(),
          'maximum_participants': 2,
          'reward_per_completion_minor': 500,
          'min_listen_seconds': 60,
          'feedback_questions': [
            {
              'id': 'enjoyment',
              'kind': 'scale',
              'prompt': 'Enjoyed it?',
              'scale_max': 5,
            },
          ],
          'consent': {'purpose': 'Testing the campaign flow end to end.'},
        },
      }, token: ownerToken);
      await call('/rest/v1/rpc/dev_approve_sandbox_campaign', {
        'p_campaign': campaign,
      });
      await call('/rest/v1/rpc/business_sandbox_pay', {
        'p_campaign': campaign,
      }, token: ownerToken);
      expect(
        await call('/rest/v1/rpc/business_activate_campaign', {
          'p_campaign': campaign,
        }, token: ownerToken),
        'active',
      );

      // Ben takes part with the app's own code.
      await benPhone.cloud.devices.register(await benPhone.devices.current());
      final participation = CampaignParticipationService(
        cloud: benPhone.cloud,
        data: benPhone.data,
        devices: benPhone.devices,
        import: benPhone.env.importer,
      );
      final offers = await CampaignService(benPhone.cloud).offers();
      final offer = offers.firstWhere((o) => o.id == campaign);
      expect(offer.isSandbox, isTrue);
      expect(offer.reward, const Money(500));
      expect(offer.questions.single.id, 'enjoyment');

      await expectLater(
        participation.join(offer, countryCode: 'US', ageConfirmed: false),
        throwsA(
          isA<CampaignFailure>().having((f) => f.code, 'code', 'not_eligible'),
        ),
      );
      final joined = await participation.join(
        offer,
        countryCode: 'us',
        ageConfirmed: true,
      );
      expect(joined.status, ParticipationStatus.reserved);

      final start = DateTime.now().toUtc().subtract(
        const Duration(seconds: 100),
      );
      await benPhone.sessions.finalize(
        ListeningSession(
          id: 'campaign-$run',
          trackId: null,
          trackTitle: 'My own song',
          startedAt: start,
          endedAt: start.add(const Duration(seconds: 90)),
          status: ListeningSessionStatus.completed,
          createdAt: start,
          updatedAt: start.add(const Duration(seconds: 90)),
          policyVersion: 1,
          elapsed: const Duration(seconds: 90),
          mediaDuration: const Duration(seconds: 90),
          mediaContentPlayed: const Duration(seconds: 90),
          uniqueContentPlayed: const Duration(seconds: 90),
        ),
      );
      final listens = await participation.candidateListens(
        CampaignParticipation(
          id: joined.id,
          campaignId: joined.campaignId,
          status: joined.status,
          reward: joined.reward,
          isSandbox: joined.isSandbox,
          joinedAt: start.subtract(const Duration(seconds: 30)),
        ),
      );
      expect(listens.single.upload.localSessionId, 'campaign-$run');
      await expectLater(
        participation.submit(offer, joined, listen: listens.single),
        throwsA(
          isA<CampaignFailure>().having(
            (f) => f.code,
            'code',
            'feedback_missing',
          ),
        ),
      );
      final outcome = await participation.submit(
        offer,
        joined,
        listen: listens.single,
        feedback: {'enjoyment': 5},
      );
      expect(outcome.accepted, isTrue, reason: outcome.reasonCodes.join(', '));
      expect(outcome.reward, const Money(500));
      expect(outcome.isSandbox, isTrue);

      final mine = (await participation.mine()).firstWhere(
        (p) => p.id == joined.id,
      );
      expect(mine.status, ParticipationStatus.approved);
      expect(mine.commitment!.amount, const Money(500));
      expect(mine.commitment!.withdrawable, isFalse);
      expect(
        CommercialRevenueService.summarize([mine]).committed,
        const Money.zero(),
        reason: 'sandbox commitments are never counted as real money',
      );

      // Ben can't join twice, and the business never sees who took part.
      final again = (await CampaignService(
        benPhone.cloud,
      ).offers()).firstWhere((o) => o.id == campaign);
      expect(again.myParticipation?.status, ParticipationStatus.approved);
      final res = await http.get(
        Uri.parse('$_url/rest/v1/campaign_participations?select=user_id'),
        headers: headers(ownerToken),
      );
      expect(jsonDecode(res.body), isEmpty);
    },
    skip: _skip != false
        ? _skip
        : (_serviceKey.isEmpty
              ? 'Set MB_SERVICE_KEY for the campaign test'
              : false),
  );

  test('account deletion needs the password and removes the account', () async {
    await expectLater(
      anaPhone.cloud.auth.reauthenticate('WrongPass99'),
      throwsA(
        isA<CloudFailure>().having(
          (f) => f.code,
          'code',
          CloudFailureCode.invalidCredentials,
        ),
      ),
    );
    await anaPhone.cloud.auth.reauthenticate(_password);
    await anaPhone.cloud.account.deleteAccount();
    await expectLater(
      anaPhone.cloud.auth.signIn(email: anaEmail, password: _password),
      throwsA(
        isA<CloudFailure>().having(
          (f) => f.code,
          'code',
          CloudFailureCode.invalidCredentials,
        ),
      ),
    );
    // Ben is unaffected.
    expect((await benPhone.cloud.profiles.fetchProfile()).username, 'ben_$run');
    await benPhone.cloud.auth.signOut();
  }, skip: _skip);
}
