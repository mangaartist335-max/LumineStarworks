// The app's side of the Commercial Revenue Engine (Phase 5).
//
//   CampaignService               funded campaigns and categories
//   CampaignEligibilityService    a friendly pre-check before joining
//   CampaignParticipationService  join, withdraw, pick the listen, submit
//   CommercialRevenueService      one place for the Earn screen
//
// Funding, pricing, reservations and decisions all live on the server
// (database functions and Edge Functions); nothing on this device can create
// money or decide a completion. Accepted completions are reward
// commitments: records only, not withdrawable in this version.

import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:moneybeats/models/commercial.dart';
import 'package:moneybeats/models/rewards.dart';
import 'package:moneybeats/models/track.dart';
import 'package:moneybeats/repositories/account_data_repository.dart';
import 'package:moneybeats/services/cloud/cloud_backend.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/cloud/device_identity_store.dart';
import 'package:moneybeats/services/import_service.dart';

class CampaignService {
  CampaignService(this._cloud);

  final CloudBackend? _cloud;

  bool get available => _cloud != null;

  /// Open, funded campaigns. Empty when accounts aren't set up or nobody is
  /// signed in (campaigns need an account).
  Future<List<CampaignOffer>> offers() async {
    final cloud = _cloud;
    if (cloud == null || cloud.auth.currentUser == null) return const [];
    return cloud.commercial.availableCampaigns();
  }

  static List<CampaignOffer> filter(
    List<CampaignOffer> offers,
    EarnCategory category,
  ) => offers.where((o) => o.inCategory(category)).toList();
}

/// Why someone can't join yet (shown before asking the server, which
/// checks everything again).
enum EligibilityIssue {
  accountsUnavailable(
    "Earning opportunities aren't available in this version.",
  ),
  signInRequired('Sign in to take part in funded campaigns.'),
  emailNotConfirmed('Confirm your email address to take part.'),
  full('All places are taken right now.'),
  alreadyTookPart("You've already taken part in this campaign."),
  ended('This campaign has ended.');

  const EligibilityIssue(this.message);
  final String message;
}

class CampaignEligibilityService {
  const CampaignEligibilityService();

  List<EligibilityIssue> check(
    CampaignOffer offer, {
    required bool cloudAvailable,
    required bool signedIn,
    required bool emailConfirmed,
    DateTime? now,
  }) {
    if (!cloudAvailable) return const [EligibilityIssue.accountsUnavailable];
    final issues = <EligibilityIssue>[];
    if (!signedIn) issues.add(EligibilityIssue.signInRequired);
    if (signedIn && !emailConfirmed) {
      issues.add(EligibilityIssue.emailNotConfirmed);
    }
    final mine = offer.myParticipation;
    if (mine != null && !mine.status.isOpen) {
      issues.add(EligibilityIssue.alreadyTookPart);
    } else if (mine == null && offer.slotsRemaining <= 0) {
      issues.add(EligibilityIssue.full);
    }
    final end = offer.endsAt;
    if (end != null && end.isBefore(now ?? DateTime.now())) {
      issues.add(EligibilityIssue.ended);
    }
    return issues;
  }
}

/// A listen the listener can submit.
typedef CampaignListen = ({
  ListeningUpload upload,
  String title,
  String? artist,
});

class CampaignParticipationService {
  CampaignParticipationService({
    required this._cloud,
    required this._data,
    required this._devices,
    required this._import,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  final CloudBackend _cloud;
  final AccountDataRepository _data;
  final DeviceIdentityStore _devices;
  final MusicImportService _import;
  final http.Client _http;

  RemoteCommercialRepository get _repo => _cloud.commercial;

  Future<CampaignParticipation> join(
    CampaignOffer offer, {
    required String countryCode,
    required bool ageConfirmed,
  }) => _repo.join(
    offer,
    countryCode: countryCode.trim().toUpperCase(),
    ageConfirmed: ageConfirmed,
  );

  Future<void> withdraw(String participationId) =>
      _repo.withdraw(participationId);

  Future<List<CampaignParticipation>> mine() => _repo.myParticipations();

  /// Finished listens since joining that could count (for artist discovery,
  /// only listens of the campaign's own track).
  Future<List<CampaignListen>> candidateListens(
    CampaignParticipation participation, {
    String? requiredFingerprint,
  }) async {
    final user = _cloud.auth.currentUser;
    final joined = participation.joinedAt;
    if (user == null || joined == null) return const [];
    return _data.campaignListens(
      user.id,
      since: joined.subtract(const Duration(minutes: 1)),
      fingerprint: requiredFingerprint,
    );
  }

  /// Sends the activity for the server's decision.
  Future<SubmissionOutcome> submit(
    CampaignOffer offer,
    CampaignParticipation participation, {
    CampaignListen? listen,
    Map<String, Object?> feedback = const {},
  }) async {
    if (offer.requiresListening && listen == null) {
      throw CampaignFailure.fromCode('no_listen');
    }
    final device = await _devices.current();
    return _repo.submit(
      participationId: participation.id,
      deviceId: listen == null ? null : device.deviceId,
      session: listen?.upload,
      feedback: feedback,
    );
  }

  /// Downloads an artist discovery track (after joining), checks it's the
  /// exact file the campaign fingerprinted, and adds it to the library so it
  /// plays like any other song. Returns the track and its fingerprint.
  Future<({Track track, String sha256})> addCampaignTrack(
    CampaignOffer offer,
    CampaignParticipation participation,
  ) async {
    final link = await _repo.campaignTrack(participation.id);
    final res = await _http.get(link.url).timeout(const Duration(minutes: 2));
    if (res.statusCode != 200) {
      throw CampaignFailure.fromCode('audio_unavailable');
    }
    final bytes = res.bodyBytes;
    if (sha256.convert(bytes).toString() != link.sha256) {
      throw CampaignFailure.fromCode('audio_unavailable');
    }
    final name =
        '${link.artist ?? offer.trackArtist ?? 'Artist'} - '
        '${link.title ?? offer.trackTitle ?? 'Campaign track'}.mp3';
    final track = await _import.importOne(BytesImportSource(name, bytes));
    if (track == null) throw CampaignFailure.fromCode('audio_unavailable');
    return (track: track, sha256: link.sha256);
  }
}

/// An in-memory file for the importer (downloaded campaign tracks).
class BytesImportSource implements ImportSource {
  BytesImportSource(this.name, this._bytes);

  @override
  final String name;
  final Uint8List _bytes;

  @override
  Stream<List<int>> openRead() => Stream.value(_bytes);
}

/// What the listener has earned so far: reward commitments recorded by
/// funded campaigns. Not a balance; nothing can be withdrawn yet.
class CommitmentSummary {
  const CommitmentSummary({
    this.committed = const Money.zero(),
    this.sandbox = const Money.zero(),
    this.count = 0,
  });

  /// Commitments from real, funded campaigns.
  final Money committed;

  /// Commitments from sandbox (test money) campaigns. Never real money.
  final Money sandbox;
  final int count;
}

class CommercialRevenueService {
  CommercialRevenueService(this._campaigns, this._participation);

  final CampaignService _campaigns;
  final CampaignParticipationService? _participation;

  Future<List<CampaignOffer>> offers() => _campaigns.offers();

  Future<List<CampaignParticipation>> participations() async =>
      _participation == null ? const [] : _participation.mine();

  static CommitmentSummary summarize(List<CampaignParticipation> list) {
    var real = 0;
    var test = 0;
    var count = 0;
    var currency = 'USD';
    for (final p in list) {
      final c = p.commitment;
      if (c == null || !c.committed) continue;
      currency = c.amount.currency;
      count++;
      if (c.isSandbox) {
        test += c.amount.minorUnits;
      } else {
        real += c.amount.minorUnits;
      }
    }
    return CommitmentSummary(
      committed: Money(real, currency: currency),
      sandbox: Money(test, currency: currency),
      count: count,
    );
  }
}

/// Optional activities from approved partners (BitLabs first). Prepared but
/// not active: no partner activity is offered and nothing is credited from
/// a client SDK. Partner callbacks only ever reach the server.
class PartnerIntegrationService {
  const PartnerIntegrationService();

  bool get active => false;

  String get explanation =>
      'Optional partner activities (like surveys from approved partners) '
      "aren't available yet. They'll always be optional and kept separate "
      'from your music.';
}
