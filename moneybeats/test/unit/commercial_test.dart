// Phase 5 on the device: reading funded campaigns, filters, the friendly
// eligibility pre-check, choosing which listen to submit, submissions, and
// the Phase 6 wallet interfaces staying inactive.

import 'package:flutter_test/flutter_test.dart';
import 'package:moneybeats/models/commercial.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/models/rewards.dart';
import 'package:moneybeats/repositories/account_data_repository.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/services/cloud/account_scope.dart';
import 'package:moneybeats/services/cloud/device_identity_store.dart';
import 'package:moneybeats/services/commercial/campaign_services.dart';
import 'package:moneybeats/services/rewards/future_rewards.dart';

import '../helpers/fake_cloud.dart';
import '../helpers/test_env.dart';

Map<String, dynamic> _serverOffer() => {
  'campaign_id': 'c-1',
  'campaign_type': 'audio_evaluation',
  'categories': ['audio_research', 'personal_music'],
  'campaign_name': 'Headphone comparison',
  'campaign_description': 'Compare two sound settings on your own songs.',
  'sponsor_name': 'Nora Audio',
  'sponsor_type': 'audio_manufacturer',
  'reward_per_completion_minor': 750,
  'currency': 'USD',
  'requires_listening': true,
  'required_completion_pct': 80,
  'min_listen_seconds': 45,
  'speed_min': 1.0,
  'speed_max': 1.0,
  'replay_policy': 'single_attempt',
  'estimated_minutes': 8,
  'slots_remaining': 12,
  'maximum_participants': 40,
  'minimum_age': 21,
  'available_countries': ['US', 'CA'],
  'starts_at': '2026-11-01T00:00:00Z',
  'ends_at': '2026-12-20T00:00:00Z',
  'track': null,
  'has_audio': false,
  'evaluation': {
    'variants': [
      {
        'label': 'A',
        'name': 'Studio default',
        'settings': {'bass': 0},
      },
      {
        'label': 'B',
        'name': 'Warm bass',
        'settings': {'bass': 4},
      },
    ],
  },
  'feedback_questions': [
    {
      'id': 'preferred_version',
      'kind': 'single_choice',
      'prompt': 'Which version sounded better to you?',
      'options': ['Version A', 'Version B', 'No difference'],
      'required': true,
    },
    {'id': 'why', 'kind': 'text', 'prompt': 'Why?', 'required': false},
  ],
  'consent': {
    'data_collected': [
      'eligibility_confirmation',
      'listening_summary',
      'feedback_answers',
    ],
    'purpose': 'Choosing the default sound for new headphones.',
    'recipients': 'Combined, anonymous results go to the sponsor.',
    'retention_days': 180,
  },
  'consent_hash': 'a' * 64,
  'is_sandbox': true,
  'my_participation': {
    'participation_id': 'p-1',
    'participation_status': 'in_progress',
    'reservation_expires_at': '2026-11-29T14:00:00Z',
    'attempts': 1,
    'decision_reason_codes': ['listening_too_short'],
  },
};

void main() {
  test('campaigns are read exactly as the server describes them', () {
    final offer = CampaignOffer.fromJson(_serverOffer());
    expect(offer.type, CampaignType.audioEvaluation);
    expect(offer.reward, const Money(750));
    expect(offer.reward.format(), r'$7.50');
    expect(offer.minListen, const Duration(seconds: 45));
    expect(offer.retriesAllowed, isFalse);
    expect(offer.minimumAge, 21);
    expect(offer.availableIn('ca'), isTrue);
    expect(offer.availableIn('FR'), isFalse);
    expect(offer.variants.map((v) => v.name), ['Studio default', 'Warm bass']);
    expect(offer.variants[1].settings['bass'], 4);
    expect(offer.questions.first.kind, FeedbackKind.singleChoice);
    expect(offer.questions.last.required, isFalse);
    expect(offer.consent.retentionDays, 180);
    expect(offer.isSandbox, isTrue);
    final mine = offer.myParticipation!;
    expect(mine.status, ParticipationStatus.inProgress);
    expect(mine.status.isOpen, isTrue);
    expect(mine.reward, const Money(750));
    expect(mine.isSandbox, isTrue);
    expect(
      describeCampaignReason(mine.reasonCodes.single),
      contains('shorter than required'),
    );
  });

  test('category filters follow the server categories', () {
    final evaluation = CampaignOffer.fromJson(_serverOffer());
    final artist = CampaignOffer.fromJson({
      ..._serverOffer(),
      'campaign_id': 'c-2',
      'campaign_type': 'artist_discovery',
      'categories': ['artist_discovery'],
      'my_participation': null,
    });
    final all = [evaluation, artist];
    expect(CampaignService.filter(all, EarnCategory.all), hasLength(2));
    expect(CampaignService.filter(all, EarnCategory.artistDiscovery), [artist]);
    expect(CampaignService.filter(all, EarnCategory.personalMusic), [
      evaluation,
    ]);
    expect(
      CampaignService.filter(all, EarnCategory.sponsoredSessions),
      isEmpty,
    );
  });

  test('the eligibility pre-check explains what is missing', () {
    const svc = CampaignEligibilityService();
    final open = CampaignOffer.fromJson({
      ..._serverOffer(),
      'my_participation': null,
    });
    expect(
      svc.check(
        open,
        cloudAvailable: false,
        signedIn: false,
        emailConfirmed: false,
      ),
      [EligibilityIssue.accountsUnavailable],
    );
    expect(
      svc.check(
        open,
        cloudAvailable: true,
        signedIn: false,
        emailConfirmed: false,
      ),
      [EligibilityIssue.signInRequired],
    );
    expect(
      svc.check(
        open,
        cloudAvailable: true,
        signedIn: true,
        emailConfirmed: false,
      ),
      [EligibilityIssue.emailNotConfirmed],
    );
    final full = CampaignOffer.fromJson({
      ..._serverOffer(),
      'slots_remaining': 0,
      'my_participation': null,
    });
    expect(
      svc.check(
        full,
        cloudAvailable: true,
        signedIn: true,
        emailConfirmed: true,
      ),
      [EligibilityIssue.full],
    );
    final done = CampaignOffer.fromJson({
      ..._serverOffer(),
      'my_participation': {
        'participation_id': 'p',
        'participation_status': 'approved',
      },
    });
    expect(
      svc.check(
        done,
        cloudAvailable: true,
        signedIn: true,
        emailConfirmed: true,
        now: DateTime.utc(2026, 11, 29),
      ),
      [EligibilityIssue.alreadyTookPart],
    );
    expect(
      svc.check(
        open,
        cloudAvailable: true,
        signedIn: true,
        emailConfirmed: true,
        now: DateTime.utc(2027),
      ),
      [EligibilityIssue.ended],
    );
  });

  test('commitments are summarised with sandbox money kept apart, never withdrawable', () {
    final list = [
      CampaignParticipation.fromJson({
        'participation_id': 'a',
        'participation_status': 'approved',
        'reserved_reward_minor': 1000,
        'is_sandbox': false,
        'commitment': {
          'amount_minor': 1000,
          'currency': 'USD',
          'status': 'committed',
        },
      }),
      CampaignParticipation.fromJson({
        'participation_id': 'b',
        'participation_status': 'approved',
        'reserved_reward_minor': 500,
        'is_sandbox': true,
        'commitment': {
          'amount_minor': 500,
          'currency': 'USD',
          'status': 'committed',
        },
      }),
      CampaignParticipation.fromJson({
        'participation_id': 'c',
        'participation_status': 'rejected',
        'reserved_reward_minor': 500,
      }),
    ];
    final summary = CommercialRevenueService.summarize(list);
    expect(summary.committed, const Money(1000));
    expect(summary.sandbox, const Money(500));
    expect(summary.count, 2);
    expect(list.first.commitment!.withdrawable, isFalse);
  });

  test('failures read as friendly sentences', () {
    expect(
      CampaignFailure.fromCode('not_eligible', 'country').message,
      contains('country'),
    );
    expect(
      CampaignFailure.fromCode('not_eligible', 'age').message,
      contains('age'),
    );
    expect(
      CampaignFailure.fromCode('campaign_full').message,
      contains('places'),
    );
    expect(
      CampaignFailure.fromCode('something_new').message,
      contains('try again'),
    );
    expect(
      CampaignConsent.describe('listening_summary'),
      contains('Never the music file'),
    );
  });

  test('Phase 6 wallet interfaces stay inactive', () async {
    expect(
      (await const ZeroWalletBalanceService().balances()).available,
      const Money.zero(),
    );
    expect(await const EmptyRewardLedger().entries(), isEmpty);
    expect(const DisabledRewardSettlement().active, isFalse);
    expect(
      () => const DisabledRewardSettlement().settle('x'),
      throwsA(isA<RewardsUnavailable>()),
    );
    expect(const RewardProgramConfig().rewardsActive, isFalse);
    expect(const PartnerIntegrationService().active, isFalse);
  });

  group('joining and submitting', () {
    late TestEnv env;
    late FakeCloud cloud;
    late ListeningSessionRepository sessions;
    late CampaignParticipationService service;
    late String userId;

    setUp(() async {
      env = await TestEnv.create();
      cloud = FakeCloud();
      userId = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      await cloud.auth.signIn(
        email: 'ana@example.test',
        password: 'Listen2Music!',
      );
      sessions = ListeningSessionRepository(
        env.database,
        scope: AccountScope(userId),
      );
      service = CampaignParticipationService(
        cloud: cloud.backend,
        data: AccountDataRepository(env.database),
        devices: DeviceIdentityStore(env.settings, platform: 'linux'),
        import: env.importer,
      );
      cloud.commercial.addOffer(
        id: 'camp',
        questions: [
          {
            'id': 'enjoyment',
            'kind': 'scale',
            'prompt': 'Enjoyed it?',
            'scale_max': 5,
          },
        ],
      );
    });

    tearDown(() => env.dispose());

    Future<void> listen(
      String id,
      DateTime start, {
      double completion = 100,
    }) async {
      const duration = Duration(minutes: 3);
      final played = Duration(
        milliseconds: (duration.inMilliseconds * completion / 100).round(),
      );
      await sessions.finalize(
        ListeningSession(
          id: id,
          trackId: null,
          trackTitle: 'Song $id',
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
          uniqueContentPlayed: played,
        ),
      );
    }

    test('only listens since joining count, completed ones first', () async {
      final offer =
          (await cloud.backend.commercial.availableCampaigns()).single;
      final p = await service.join(
        offer,
        countryCode: 'us',
        ageConfirmed: true,
      );
      final joined = p.joinedAt!;
      await listen('before', joined.subtract(const Duration(hours: 1)));
      await listen(
        'skipped',
        joined.add(const Duration(minutes: 5)),
        completion: 30,
      );
      await listen('after', joined.add(const Duration(minutes: 1)));
      final listens = await service.candidateListens(p);
      expect(listens.map((l) => l.upload.localSessionId), ['after', 'skipped']);
      expect(listens.first.upload.origin, 'signed_in');
    });

    test(
      'a qualifying listen is accepted and recorded as a commitment',
      () async {
        final offer =
            (await cloud.backend.commercial.availableCampaigns()).single;
        final p = await service.join(
          offer,
          countryCode: 'US',
          ageConfirmed: true,
        );
        await listen('good', p.joinedAt!.add(const Duration(minutes: 1)));
        final listen1 = (await service.candidateListens(p)).first;

        await expectLater(
          service.submit(offer, p, listen: listen1),
          throwsA(
            isA<CampaignFailure>().having(
              (f) => f.code,
              'code',
              'feedback_missing',
            ),
          ),
        );
        await expectLater(
          service.submit(offer, p, feedback: {'enjoyment': 4}),
          throwsA(
            isA<CampaignFailure>().having((f) => f.code, 'code', 'no_listen'),
          ),
        );
        final outcome = await service.submit(
          offer,
          p,
          listen: listen1,
          feedback: {'enjoyment': 4},
        );
        expect(outcome.accepted, isTrue);
        expect(outcome.reward, const Money(500));
        final sent = cloud.commercial.submissions.last;
        expect(
          sent['device'],
          isNotNull,
          reason: 'the listen is tied to this device',
        );
        expect((sent['session']! as Map)['local_session_id'], 'good');
        expect(
          (sent['session']! as Map).containsKey('track_title'),
          isFalse,
          reason: 'no song names are sent',
        );
        final mine = await service.mine();
        expect(mine.single.commitment!.amount, const Money(500));
        expect(mine.single.commitment!.withdrawable, isFalse);
      },
    );

    test(
      'a short listen gets its reasons back, and places can be given back',
      () async {
        final offer =
            (await cloud.backend.commercial.availableCampaigns()).single;
        final p = await service.join(
          offer,
          countryCode: 'US',
          ageConfirmed: true,
        );
        await listen(
          'short',
          p.joinedAt!.add(const Duration(minutes: 1)),
          completion: 20,
        );
        final outcome = await service.submit(
          offer,
          p,
          listen: (await service.candidateListens(p)).first,
          feedback: {'enjoyment': 2},
        );
        expect(outcome.accepted, isFalse);
        expect(outcome.reasonCodes, contains('listening_too_short'));
        expect(outcome.attemptsLeft, 2);
        expect(outcome.participationStatus, ParticipationStatus.inProgress);

        expect(cloud.commercial.offers.single['slots_remaining'], 2);
        await service.withdraw(p.id);
        expect(cloud.commercial.offers.single['slots_remaining'], 3);
      },
    );

    test(
      'joining needs the current consent and the age confirmation',
      () async {
        final offer =
            (await cloud.backend.commercial.availableCampaigns()).single;
        await expectLater(
          service.join(offer, countryCode: 'US', ageConfirmed: false),
          throwsA(
            isA<CampaignFailure>().having(
              (f) => f.code,
              'code',
              'not_eligible',
            ),
          ),
        );
        cloud.commercial.offers.single['consent_hash'] = 'changed';
        await expectLater(
          service.join(offer, countryCode: 'US', ageConfirmed: true),
          throwsA(
            isA<CampaignFailure>().having(
              (f) => f.code,
              'code',
              'consent_outdated',
            ),
          ),
        );
      },
    );
  });
}
