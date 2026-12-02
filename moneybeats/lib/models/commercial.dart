// Funded earning opportunities (Phase 5), as the server describes them.
//
// Everything money-related here is decided by the server: which campaigns
// are open and funded, who can join, and whether a completion is accepted.
// An accepted completion becomes a *reward commitment*: a record of what a
// funded campaign owes. In this version commitments can't be withdrawn and
// the Wallet balance stays $0.00.

import 'package:flutter/foundation.dart';
import 'package:moneybeats/models/rewards.dart';

/// The Earn screen's filters. A campaign can appear under several.
enum EarnCategory {
  all('All', null),
  personalMusic('Personal Music', 'personal_music'),
  artistDiscovery('Artist Discovery', 'artist_discovery'),
  audioResearch('Audio Research', 'audio_research'),
  sponsoredSessions('Sponsored Sessions', 'sponsored_sessions'),
  optionalCommercial('Optional Activities', 'optional_commercial');

  const EarnCategory(this.label, this.serverKey);
  final String label;
  final String? serverKey;
}

enum CampaignType {
  sponsoredListening('sponsored_listening', 'Sponsored listening'),
  artistDiscovery('artist_discovery', 'Artist discovery'),
  audioEvaluation('audio_evaluation', 'Audio evaluation'),
  commercialResearch('commercial_research', 'Research'),
  partnerActivity('partner_activity', 'Partner activity');

  const CampaignType(this.code, this.label);
  final String code;
  final String label;

  static CampaignType fromCode(String? code) => values.firstWhere(
    (t) => t.code == code,
    orElse: () => CampaignType.sponsoredListening,
  );
}

enum FeedbackKind { singleChoice, scale, text }

@immutable
class FeedbackQuestion {
  const FeedbackQuestion({
    required this.id,
    required this.kind,
    required this.prompt,
    this.options = const [],
    this.scaleMax = 5,
    this.required = true,
  });

  factory FeedbackQuestion.fromJson(Map<String, dynamic> json) =>
      FeedbackQuestion(
        id: json['id'] as String,
        kind: switch (json['kind']) {
          'single_choice' => FeedbackKind.singleChoice,
          'text' => FeedbackKind.text,
          _ => FeedbackKind.scale,
        },
        prompt: json['prompt'] as String? ?? '',
        options: [for (final o in (json['options'] as List? ?? const [])) '$o'],
        scaleMax: (json['scale_max'] as num?)?.toInt() ?? 5,
        required: json['required'] as bool? ?? true,
      );

  final String id;
  final FeedbackKind kind;
  final String prompt;
  final List<String> options;
  final int scaleMax;
  final bool required;
}

/// What the listener agrees to before joining.
@immutable
class CampaignConsent {
  const CampaignConsent({
    required this.dataCollected,
    required this.purpose,
    required this.recipients,
    required this.retentionDays,
  });

  factory CampaignConsent.fromJson(Map<String, dynamic> json) =>
      CampaignConsent(
        dataCollected: [
          for (final d in (json['data_collected'] as List? ?? const [])) '$d',
        ],
        purpose: json['purpose'] as String? ?? '',
        recipients: json['recipients'] as String? ?? '',
        retentionDays: (json['retention_days'] as num?)?.toInt() ?? 0,
      );

  final List<String> dataCollected;
  final String purpose;
  final String recipients;
  final int retentionDays;

  /// Plain descriptions of each collected item.
  static String describe(String item) => switch (item) {
    'listening_summary' =>
      'A summary of one listening session: when, how long and how much of '
          'the song played. Never the music file or its name.',
    'feedback_answers' => 'Your answers to the questions.',
    'eligibility_confirmation' =>
      'That you confirmed your age and the country you live in.',
    _ => item.replaceAll('_', ' '),
  };
}

@immutable
class EvaluationVariant {
  const EvaluationVariant({
    required this.label,
    required this.name,
    required this.settings,
  });

  final String label;
  final String name;
  final Map<String, dynamic> settings;
}

enum ParticipationStatus {
  reserved('Place reserved'),
  inProgress('In progress'),
  submitted('Being reviewed'),
  approved('Completed'),
  rejected('Not accepted'),
  expired('Expired'),
  withdrawn('Withdrawn'),
  cancelled('Cancelled');

  const ParticipationStatus(this.label);
  final String label;

  static ParticipationStatus fromCode(String? code) => switch (code) {
    'reserved' => reserved,
    'in_progress' => inProgress,
    'submitted' => submitted,
    'approved' => approved,
    'rejected' => rejected,
    'expired' => expired,
    'withdrawn' => withdrawn,
    _ => cancelled,
  };

  /// The listener can still do the activity and submit it.
  bool get isOpen => this == reserved || this == inProgress;
}

/// A recorded reward a funded campaign owes. Not a balance, not withdrawable.
@immutable
class RewardCommitment {
  const RewardCommitment({
    required this.amount,
    required this.committed,
    required this.isSandbox,
    this.createdAt,
  });

  final Money amount;
  final bool committed;
  final bool isSandbox;
  final DateTime? createdAt;

  /// Always false in this version: there's no wallet ledger or payouts yet.
  bool get withdrawable => false;
}

@immutable
class CampaignParticipation {
  const CampaignParticipation({
    required this.id,
    required this.campaignId,
    required this.status,
    required this.reward,
    required this.isSandbox,
    this.campaignName = '',
    this.sponsorName = '',
    this.campaignType = CampaignType.sponsoredListening,
    this.reservationExpiresAt,
    this.attempts = 0,
    this.reasonCodes = const [],
    this.joinedAt,
    this.decidedAt,
    this.commitment,
  });

  factory CampaignParticipation.fromJson(Map<String, dynamic> json) {
    final currency = json['currency'] as String? ?? 'USD';
    final commitment = json['commitment'];
    return CampaignParticipation(
      id: json['participation_id'] as String,
      campaignId: json['campaign_id'] as String? ?? '',
      campaignName: json['campaign_name'] as String? ?? '',
      sponsorName: json['sponsor_name'] as String? ?? '',
      campaignType: CampaignType.fromCode(json['campaign_type'] as String?),
      status: ParticipationStatus.fromCode(
        json['participation_status'] as String?,
      ),
      reward: Money(
        (json['reserved_reward_minor'] as num?)?.toInt() ?? 0,
        currency: currency,
      ),
      isSandbox: json['is_sandbox'] as bool? ?? false,
      reservationExpiresAt: _date(json['reservation_expires_at']),
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      reasonCodes: [
        for (final c in (json['decision_reason_codes'] as List? ?? const []))
          '$c',
      ],
      joinedAt: _date(json['joined_at']),
      decidedAt: _date(json['decided_at']),
      commitment: commitment is Map
          ? RewardCommitment(
              amount: Money(
                (commitment['amount_minor'] as num?)?.toInt() ?? 0,
                currency: commitment['currency'] as String? ?? currency,
              ),
              committed: commitment['status'] == 'committed',
              isSandbox: json['is_sandbox'] as bool? ?? false,
              createdAt: _date(commitment['created_at']),
            )
          : null,
    );
  }

  final String id;
  final String campaignId;
  final String campaignName;
  final String sponsorName;
  final CampaignType campaignType;
  final ParticipationStatus status;
  final Money reward;
  final bool isSandbox;
  final DateTime? reservationExpiresAt;
  final int attempts;
  final List<String> reasonCodes;
  final DateTime? joinedAt;
  final DateTime? decidedAt;
  final RewardCommitment? commitment;
}

/// A funded campaign that's open right now.
@immutable
class CampaignOffer {
  const CampaignOffer({
    required this.id,
    required this.type,
    required this.name,
    required this.description,
    required this.sponsorName,
    required this.reward,
    required this.slotsRemaining,
    required this.maximumParticipants,
    required this.consent,
    required this.consentHash,
    this.categories = const {},
    this.requiresListening = true,
    this.requiredCompletionPct = 90,
    this.minListen = const Duration(seconds: 60),
    this.speedMin = 0.75,
    this.speedMax = 1.25,
    this.retriesAllowed = true,
    this.estimatedMinutes = 5,
    this.minimumAge = 18,
    this.countries = const ['*'],
    this.endsAt,
    this.trackTitle,
    this.trackArtist,
    this.hasAudio = false,
    this.variants = const [],
    this.questions = const [],
    this.isSandbox = false,
    this.myParticipation,
  });

  factory CampaignOffer.fromJson(Map<String, dynamic> json) {
    final currency = json['currency'] as String? ?? 'USD';
    final track = json['track'];
    final evaluation = json['evaluation'];
    final mine = json['my_participation'];
    return CampaignOffer(
      id: json['campaign_id'] as String,
      type: CampaignType.fromCode(json['campaign_type'] as String?),
      categories: {
        for (final c in (json['categories'] as List? ?? const [])) '$c',
      },
      name: json['campaign_name'] as String? ?? '',
      description: json['campaign_description'] as String? ?? '',
      sponsorName: json['sponsor_name'] as String? ?? '',
      reward: Money(
        (json['reward_per_completion_minor'] as num?)?.toInt() ?? 0,
        currency: currency,
      ),
      requiresListening: json['requires_listening'] as bool? ?? true,
      requiredCompletionPct:
          (json['required_completion_pct'] as num?)?.toInt() ?? 90,
      minListen: Duration(
        seconds: (json['min_listen_seconds'] as num?)?.toInt() ?? 60,
      ),
      speedMin: (json['speed_min'] as num?)?.toDouble() ?? 0.75,
      speedMax: (json['speed_max'] as num?)?.toDouble() ?? 1.25,
      retriesAllowed: json['replay_policy'] != 'single_attempt',
      estimatedMinutes: (json['estimated_minutes'] as num?)?.toInt() ?? 5,
      slotsRemaining: (json['slots_remaining'] as num?)?.toInt() ?? 0,
      maximumParticipants: (json['maximum_participants'] as num?)?.toInt() ?? 0,
      minimumAge: (json['minimum_age'] as num?)?.toInt() ?? 18,
      countries: [
        for (final c in (json['available_countries'] as List? ?? const ['*']))
          '$c',
      ],
      endsAt: _date(json['ends_at']),
      trackTitle: track is Map ? track['title'] as String? : null,
      trackArtist: track is Map ? track['artist'] as String? : null,
      hasAudio: json['has_audio'] as bool? ?? false,
      variants: evaluation is Map && evaluation['variants'] is List
          ? [
              for (final v in evaluation['variants'] as List)
                if (v is Map)
                  EvaluationVariant(
                    label: v['label'] as String? ?? '',
                    name: v['name'] as String? ?? '',
                    settings:
                        (v['settings'] as Map?)?.cast<String, dynamic>() ??
                        const {},
                  ),
            ]
          : const [],
      questions: [
        for (final q in (json['feedback_questions'] as List? ?? const []))
          if (q is Map) FeedbackQuestion.fromJson(q.cast<String, dynamic>()),
      ],
      consent: CampaignConsent.fromJson(
        (json['consent'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      consentHash: json['consent_hash'] as String? ?? '',
      isSandbox: json['is_sandbox'] as bool? ?? false,
      myParticipation: mine is Map
          ? CampaignParticipation.fromJson({
              ...mine.cast<String, dynamic>(),
              'campaign_id': json['campaign_id'],
              'campaign_name': json['campaign_name'],
              'sponsor_name': json['sponsor_name'],
              'campaign_type': json['campaign_type'],
              'reserved_reward_minor': json['reward_per_completion_minor'],
              'currency': currency,
              'is_sandbox': json['is_sandbox'],
            })
          : null,
    );
  }

  final String id;
  final CampaignType type;
  final Set<String> categories;
  final String name;
  final String description;
  final String sponsorName;
  final Money reward;
  final bool requiresListening;
  final int requiredCompletionPct;
  final Duration minListen;
  final double speedMin;
  final double speedMax;
  final bool retriesAllowed;
  final int estimatedMinutes;
  final int slotsRemaining;
  final int maximumParticipants;
  final int minimumAge;
  final List<String> countries;
  final DateTime? endsAt;
  final String? trackTitle;
  final String? trackArtist;
  final bool hasAudio;
  final List<EvaluationVariant> variants;
  final List<FeedbackQuestion> questions;
  final CampaignConsent consent;
  final String consentHash;
  final bool isSandbox;
  final CampaignParticipation? myParticipation;

  bool inCategory(EarnCategory category) =>
      category.serverKey == null || categories.contains(category.serverKey);

  bool availableIn(String countryCode) =>
      countries.contains('*') || countries.contains(countryCode.toUpperCase());
}

/// The server's decision on a submission.
@immutable
class SubmissionOutcome {
  const SubmissionOutcome({
    required this.result,
    required this.participationStatus,
    this.reasonCodes = const [],
    this.attemptsLeft = 0,
    this.reward = const Money.zero(),
    this.isSandbox = false,
  });

  factory SubmissionOutcome.fromJson(Map<String, dynamic> json) =>
      SubmissionOutcome(
        result: json['result'] as String? ?? 'rejected',
        participationStatus: ParticipationStatus.fromCode(
          json['participation_status'] as String?,
        ),
        reasonCodes: [
          for (final c in (json['reason_codes'] as List? ?? const [])) '$c',
        ],
        attemptsLeft: (json['attempts_left'] as num?)?.toInt() ?? 0,
        reward: Money(
          (json['reward_minor'] as num?)?.toInt() ?? 0,
          currency: json['currency'] as String? ?? 'USD',
        ),
        isSandbox: json['is_sandbox'] as bool? ?? false,
      );

  /// 'accepted', 'rejected', 'needs_review' or 'reservation_expired'.
  final String result;
  final ParticipationStatus participationStatus;
  final List<String> reasonCodes;
  final int attemptsLeft;
  final Money reward;
  final bool isSandbox;

  bool get accepted => result == 'accepted';
}

/// Plain explanations for the server's reason codes.
String describeCampaignReason(String code) => switch (code) {
  'completion_below_requirement' => "The song didn't play far enough through.",
  'listening_too_short' => 'The listening time was shorter than required.',
  'speed_outside_range' =>
    'The playback speed was outside what this campaign allows.',
  'wrong_track' => "That listen wasn't the campaign's track.",
  'session_before_participation' =>
    'That listen started before you joined the campaign.',
  'session_already_used' => 'That listen was already used for a campaign.',
  'listening_record_rejected' =>
    "The listening record didn't add up, so it couldn't be counted.",
  'listening_record_flagged' =>
    'A person will take a quick look before it counts.',
  'reservation_expired' => 'Your reserved place ran out of time.',
  'requirements_not_met' => "The campaign's requirements weren't met.",
  'withdrawn_by_listener' => 'You withdrew.',
  'campaign_cancelled' => 'The sponsor cancelled the campaign.',
  'rejected_in_review' => "The review team couldn't accept it.",
  _ => code.replaceAll('_', ' '),
};

/// A failure from the campaign server with a friendly message.
class CampaignFailure implements Exception {
  const CampaignFailure(this.code, this.message);

  final String code;
  final String message;

  static CampaignFailure fromCode(String code, [String? detail]) =>
      CampaignFailure(code, switch (code) {
        'campaign_full' =>
          'All places in this campaign are taken right now. New ones may '
              'open if someone withdraws.',
        'consent_outdated' =>
          'The campaign details changed. Please review them again.',
        'not_eligible' =>
          detail == 'country'
              ? "This campaign isn't open in your country."
              : 'Please confirm you meet the age requirement.',
        'already_participated' => "You've already taken part in this one.",
        'own_campaign' => "You can't join your own organisation's campaign.",
        'campaign_unavailable' => "This campaign isn't open right now.",
        'join_limit' => "You've joined this campaign as many times as allowed.",
        'email_not_confirmed' =>
          'Please confirm your email first. We sent you a link when you '
              'signed up.',
        'rate_limited' =>
          "You're doing that a lot. Please wait a little and try again.",
        'feedback_missing' => 'Please answer every required question.',
        'device_not_registered' =>
          "This device isn't connected to your account yet. Open your "
              'profile to reconnect it.',
        'device_revoked' =>
          'This device was removed from your account. Sign in again to '
              'reconnect it.',
        'invalid_state' => "That isn't possible at this stage.",
        'not_found' => "That campaign or place wasn't found.",
        'no_listen' =>
          "We couldn't find a finished listen since you joined. Play a song "
              'all the way through, then try again.',
        'audio_unavailable' => "The campaign's track isn't available.",
        _ => 'Something went wrong. Please try again in a moment.',
      });

  @override
  String toString() => 'CampaignFailure($code)';
}

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;
