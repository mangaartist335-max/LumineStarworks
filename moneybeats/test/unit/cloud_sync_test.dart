// The offline-first sync engine against an in-memory cloud that follows the
// server's rules: guest data, ownership, batching, idempotency, offline
// retries, conflicts, deletions, revoked devices and money isolation.

import 'package:flutter_test/flutter_test.dart';
import 'package:moneybeats/models/audio_effects.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/repositories/account_data_repository.dart';
import 'package:moneybeats/repositories/audio_preset_repository.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/repositories/playlist_repository.dart';
import 'package:moneybeats/services/cloud/account_scope.dart';
import 'package:moneybeats/services/cloud/device_identity_store.dart';
import 'package:moneybeats/services/rewards/future_rewards.dart';
import 'package:moneybeats/models/rewards.dart';
import 'package:moneybeats/services/sync/cloud_sync_service.dart';
import 'package:moneybeats/services/sync/sync_journal.dart';

import '../helpers/fake_cloud.dart';
import '../helpers/test_env.dart';

void main() {
  late TestEnv env;
  late FakeCloud cloud;
  late AccountScope scope;
  late ListeningSessionRepository sessions;
  late AudioPresetRepository presets;
  late PlaylistRepository playlists;
  late AccountDataRepository data;
  late DeviceIdentityStore devices;
  late CloudSyncService sync;
  var revokedCalls = 0;

  setUp(() async {
    env = await TestEnv.create();
    cloud = FakeCloud();
    scope = AccountScope();
    sessions = ListeningSessionRepository(env.database, scope: scope);
    presets = AudioPresetRepository(env.database, env.settings, scope: scope);
    playlists = PlaylistRepository(env.database, scope: scope);
    data = AccountDataRepository(env.database);
    devices = DeviceIdentityStore(env.settings, platform: 'linux');
    revokedCalls = 0;
    sync = CloudSyncService(
      cloud: cloud.backend,
      data: data,
      settings: env.settings,
      devices: devices,
      debounce: const Duration(days: 1),
      periodic: const Duration(days: 1),
    )..onDeviceRevoked = () => revokedCalls++;
  });

  tearDown(() async {
    await sync.dispose();
    await env.dispose();
  });

  var counter = 0;
  Future<String> listen({DateTime? at, double completion = 100}) async {
    final id = 'session-${counter++}';
    final start =
        at ??
        DateTime.utc(2026, 11, 28, 10).add(Duration(minutes: counter * 4));
    final duration = const Duration(minutes: 3);
    final played = Duration(
      milliseconds: (duration.inMilliseconds * completion / 100).round(),
    );
    await sessions.finalize(
      ListeningSession(
        id: id,
        trackId: null,
        trackTitle: 'Song $counter',
        startedAt: start,
        endedAt: start.add(played),
        status: completion >= 90
            ? ListeningSessionStatus.completed
            : ListeningSessionStatus.skipped,
        createdAt: start,
        updatedAt: start.add(played),
        policyVersion: 1,
        elapsed: played,
        mediaDuration: duration,
        mediaContentPlayed: played,
        uniqueContentPlayed: played,
      ),
    );
    return id;
  }

  group('guest data and ownership', () {
    test(
      'guest listening is never uploaded unless the person links it',
      () async {
        await listen();
        await listen();
        final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
        scope.signIn(ana);
        await sync.start(ana);
        await sync.syncNow();
        expect(
          cloud.listening.stored,
          isEmpty,
          reason: 'guest history stays local',
        );
        expect((await data.guestRecordCounts()).sessions, 2);

        await data.linkGuestRecords(ana);
        await sync.syncNow();
        expect(cloud.listening.stored, hasLength(2));
        expect(
          cloud.listening.stored.values.every(
            (a) => a.assessmentStatus == 'flagged',
          ),
          isTrue,
          reason: 'linked guest history is uploaded as guest_linked',
        );
      },
    );

    test('records of one account are never synced into another', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      final ben = cloud.auth.addAccount('ben@example.test', 'Listen2Music!');

      scope.signIn(ana);
      await listen();
      await presets.create('Ana sound', AudioEffectSettings.original);
      scope.signOut();

      scope.signIn(ben);
      await sync.start(ben);
      await sync.syncNow();
      expect(cloud.listening.stored, isEmpty);
      expect(cloud.presets.records, isEmpty);
      expect(
        (await data.guestRecordCounts()).isEmpty,
        isTrue,
        reason:
            'another account\'s records aren\'t offered as guest data either',
      );
    });
  });

  group('listening uploads', () {
    test('sessions upload in batches of 50, once', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      scope.signIn(ana);
      for (var i = 0; i < 120; i++) {
        await listen();
      }
      await sync.start(ana);
      final status = await sync.syncNow();
      expect(cloud.listening.batches, [50, 50, 20]);
      expect(status.phase, SyncPhase.idle);
      expect(status.pending, 0);
      expect(await data.syncedListeningCount(ana), 120);

      await sync.syncNow();
      expect(cloud.listening.batches, [
        50,
        50,
        20,
      ], reason: 'nothing is sent twice');
    });

    test(
      'a lost acknowledgement is safe: the retry comes back as duplicate',
      () async {
        final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
        scope.signIn(ana);
        final id = await listen();
        final device = await devices.current();
        // The server received it, but the app never heard back.
        await cloud.listening.submit(
          device.deviceId,
          await data.pendingListening(ana),
        );
        await sync.start(ana);
        await sync.syncNow();
        expect(cloud.listening.stored, hasLength(1));
        final rows = await env.database.db.query(
          'listening_sessions',
          where: 'session_id = ?',
          whereArgs: [id],
        );
        expect(rows.single['cloud_status'], 'duplicate');
      },
    );

    test(
      'offline: work waits, backs off, and goes through when back online',
      () async {
        final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
        scope.signIn(ana);
        await listen();
        await listen();
        cloud.state.offline = true;
        await sync.start(ana);
        final offline = await sync.syncNow();
        expect(offline.phase, SyncPhase.offline);
        expect(offline.pending, 2);
        expect(offline.summary, contains('2 changes waiting'));

        expect(sync.backoff(1).inSeconds, inInclusiveRange(5, 6));
        expect(sync.backoff(2).inSeconds, inInclusiveRange(10, 12));
        expect(
          sync.backoff(20),
          lessThanOrEqualTo(const Duration(minutes: 36)),
        );

        cloud.state.offline = false;
        final online = await sync.syncNow();
        expect(online.phase, SyncPhase.idle);
        expect(online.summary, 'All records synchronized');
        expect(cloud.listening.stored, hasLength(2));
      },
    );

    test('nothing uploads while listening sync is off', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      scope.signIn(ana);
      await listen();
      await env.settings.setBool(CloudSettingsKeys.listeningSyncEnabled, false);
      await sync.start(ana);
      await sync.syncNow();
      expect(cloud.listening.stored, isEmpty);

      await env.settings.setBool(CloudSettingsKeys.syncEnabled, false);
      expect((await sync.syncNow()).phase, SyncPhase.disabled);
    });

    test('a server that has sync switched off is respected', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      scope.signIn(ana);
      await listen();
      cloud.listening.syncDisabled = true;
      await sync.start(ana);
      expect((await sync.syncNow()).phase, SyncPhase.disabled);
    });

    test(
      'cleared cloud history is never uploaded again by an old device',
      () async {
        final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
        scope.signIn(ana);
        await listen(at: DateTime.utc(2026, 11, 20));
        await cloud.listening.clearHistory();
        await sync.start(ana);
        await sync.syncNow();
        expect(cloud.listening.stored, isEmpty);
        expect(
          await data.pendingListeningCount(ana),
          0,
          reason: 'marked as cleared, not retried',
        );
      },
    );
  });

  group('presets and playlists', () {
    test('edits sync with versions', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      scope.signIn(ana);
      final preset = await presets.create(
        'Late Night',
        AudioEffectSettings.original,
      );
      await sync.start(ana);
      await sync.syncNow();
      expect(cloud.presets.records[preset.id]!.version, 1);

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await presets.rename(preset.id, 'Late Night 2');
      await sync.syncNow();
      expect(cloud.presets.records[preset.id]!.name, 'Late Night 2');
      expect(cloud.presets.records[preset.id]!.version, 2);
    });

    test('a conflict keeps the newest change', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      scope.signIn(ana);
      final preset = await presets.create('Mine', AudioEffectSettings.original);
      await sync.start(ana);
      await sync.syncNow();

      // Another device saved later than this device's offline edit.
      await presets.rename(preset.id, 'Edited here (older)');
      cloud.state.now = DateTime.now().toUtc().add(const Duration(hours: 1));
      cloud.presets.putFromElsewhere(preset.id, 'Edited elsewhere (newer)', {
        'settings': {},
      });
      final status = await sync.syncNow();
      expect(status.conflictsResolved, 1);
      expect(
        (await presets.getById(preset.id))!.name,
        'Edited elsewhere (newer)',
      );

      // Now this device's edit is the newer one.
      cloud.state.now = DateTime.now().toUtc().subtract(
        const Duration(hours: 2),
      );
      cloud.presets.putFromElsewhere(preset.id, 'Old edit elsewhere', {
        'settings': {},
      });
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await presets.rename(preset.id, 'Newest edit here');
      await sync.syncNow();
      expect(cloud.presets.records[preset.id]!.name, 'Newest edit here');
    });

    test(
      'deletions sync both ways and can\'t be undone by an old device',
      () async {
        final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
        scope.signIn(ana);
        final keep = await presets.create('Keep', AudioEffectSettings.original);
        final drop = await presets.create('Drop', AudioEffectSettings.original);
        await sync.start(ana);
        await sync.syncNow();

        await presets.delete(drop.id);
        await sync.syncNow();
        expect(cloud.presets.records.containsKey(drop.id), isFalse);
        expect(cloud.presets.tombstones.containsKey(drop.id), isTrue);

        cloud.presets.deleteFromElsewhere(keep.id);
        await sync.syncNow();
        expect(
          await presets.getById(keep.id),
          isNull,
          reason: 'deleted on another device',
        );

        // An offline device still editing the deleted preset can't revive it.
        final old = await presets.create(
          'Revived?',
          AudioEffectSettings.original,
        );
        cloud.presets.deleteFromElsewhere(old.id);
        await sync.syncNow();
        expect(cloud.presets.records.containsKey(old.id), isFalse);
        expect(await presets.getById(old.id), isNull);
      },
    );

    test(
      'a new device gets synced playlists, with missing songs marked',
      () async {
        final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
        scope.signIn(ana);
        cloud.playlists.putFromElsewhere('list-1', 'Road Trip', {
          'tracks': [
            {
              'fingerprint': 'a' * 64,
              'title': 'Not on this phone',
              'artist': 'Someone',
            },
          ],
        });
        await sync.start(ana);
        await sync.syncNow();
        final all = await playlists.getAll();
        expect(all.single.name, 'Road Trip');
        expect(all.single.trackIds, isEmpty);
        final missing = await data.unavailableTracks('list-1');
        expect(missing.single.title, 'Not on this phone');

        // Editing here keeps the missing song in the cloud copy.
        await playlists.rename('list-1', 'Road Trip 2026');
        await sync.syncNow();
        final tracks =
            cloud.playlists.records['list-1']!.data['tracks'] as List;
        expect(tracks.single['title'], 'Not on this phone');
        expect(SyncRecordType.fromCode('playlist'), SyncRecordType.playlist);
      },
    );
  });

  group('devices', () {
    test('a removed device stops syncing and forgets its id', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      scope.signIn(ana);
      final before = (await devices.current()).deviceId;
      cloud.devices.revoked.add(before);
      await listen();
      await sync.start(ana);
      final status = await sync.syncNow();
      expect(status.phase, SyncPhase.error);
      expect(revokedCalls, 1);
      expect(cloud.listening.stored, isEmpty);
      expect((await devices.current()).deviceId, isNot(before));
    });

    test('signing in again reconnects a removed device as a new one', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      scope.signIn(ana);
      final old = (await devices.current()).deviceId;
      cloud.devices.revoked.add(old);
      await sync.start(ana, freshSignIn: true);
      final status = await sync.syncNow();
      expect(status.phase, SyncPhase.idle);
      expect(revokedCalls, 0);
      expect((await devices.current()).deviceId, isNot(old));
      expect(
        cloud.devices.registered.keys,
        contains((await devices.current()).deviceId),
      );
    });

    test('the device registers once per run', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      scope.signIn(ana);
      await sync.start(ana);
      await sync.syncNow();
      await sync.syncNow();
      expect(cloud.devices.registrations, 1);
      expect(cloud.devices.registered.values.single.platform, 'linux');
    });
  });

  group('money stays isolated', () {
    test('editing local listening records can\'t create a balance', () async {
      final ana = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      scope.signIn(ana);
      await listen();
      // Someone edits the local database to look like hours of listening.
      await env.database.db.rawUpdate(
        'UPDATE listening_sessions SET elapsed_playback_ms = 999999999, '
        "completion_percentage = 100, session_status = 'completed'",
      );
      await sync.start(ana);
      await sync.syncNow();

      final wallet = await const ZeroWalletRepository().balances();
      expect(wallet.available.minorUnits, 0);
      expect(wallet.pending.minorUnits, 0);
      expect(wallet.lifetimePaid.minorUnits, 0);
      expect(const RewardProgramConfig().rewardsActive, isFalse);
      expect(await const InactiveCampaignService().activeCampaigns(), isEmpty);
      await expectLater(
        const DisabledRewardAuthorization().authorize('sub-1', campaignId: 'c'),
        throwsA(isA<RewardsUnavailable>()),
      );
      expect(const DisabledPayoutService().available, isFalse);
      await expectLater(
        const DisabledPayoutService().requestPayout(const Money(500)),
        throwsA(isA<RewardsUnavailable>()),
      );
      final tables = await env.database.db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name LIKE '%wallet%' OR name LIKE '%balance%' OR name LIKE '%payout%'",
      );
      expect(tables, isEmpty, reason: 'no local table can hold money');
    });

    test('the reward target is integer cents and stays configurable', () {
      const config = RewardProgramConfig();
      expect(config.targetMin.minorUnits, 500);
      expect(config.targetMax.minorUnits, 1000);
      expect(config.fundingVerified, isFalse);
    });
  });
}
