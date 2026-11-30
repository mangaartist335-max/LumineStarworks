import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/constants/layout.dart';
import 'package:moneybeats/core/navigation.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/core/theme/app_colors.dart';
import 'package:moneybeats/features/account/account_controller.dart';
import 'package:moneybeats/features/earn/earn_providers.dart';
import 'package:moneybeats/features/earn/earn_widgets.dart';
import 'package:moneybeats/models/audio_effects.dart';
import 'package:moneybeats/models/commercial.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/commercial/campaign_services.dart';

/// One campaign: what it is, what you agree to, joining, doing the activity
/// and submitting it.
class CampaignScreen extends ConsumerStatefulWidget {
  const CampaignScreen({super.key, required this.campaignId});

  final String campaignId;

  @override
  ConsumerState<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState extends ConsumerState<CampaignScreen> {
  final _country = TextEditingController(text: _defaultCountry());
  final _texts = <String, TextEditingController>{};
  final _answers = <String, Object?>{};
  bool _ageConfirmed = false;
  bool _consented = false;
  bool _busy = false;
  String? _error;
  SubmissionOutcome? _outcome;
  CampaignParticipation? _joined;
  List<CampaignListen>? _listens;
  CampaignListen? _chosen;
  String? _trackFingerprint;
  String? _addedTrackTitle;

  static String _defaultCountry() {
    final locale = WidgetsBinding.instance.platformDispatcher.locale;
    final code = locale.countryCode;
    return code != null && code.length == 2 ? code.toUpperCase() : '';
  }

  @override
  void dispose() {
    _country.dispose();
    for (final c in _texts.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() body) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await body();
    } on CampaignFailure catch (e) {
      _error = e.message;
    } on CloudFailure catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'Something went wrong. Please try again in a moment.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadListens(
    CampaignOffer offer,
    CampaignParticipation p,
  ) async {
    final service = ref.read(campaignParticipationServiceProvider);
    if (service == null || !offer.requiresListening) return;
    final list = await service.candidateListens(
      p,
      requiredFingerprint: offer.type == CampaignType.artistDiscovery
          ? _trackFingerprint
          : null,
    );
    if (!mounted) return;
    setState(() {
      _listens = list;
      _chosen = list.isEmpty ? null : list.first;
    });
  }

  void _applyVariant(EvaluationVariant variant) {
    final effects = ref.read(audioEffectsServiceProvider);
    final s = variant.settings;
    effects
      ..setBassBoost(((s['bass'] as num?) ?? 0).toDouble())
      ..setEqGainAtFrequency(8000, ((s['treble'] as num?) ?? 0).toDouble());
    final reverb = ((s['reverb'] as num?) ?? 0).toDouble();
    if (reverb > 0) {
      effects
        ..setReverbType(ReverbType.concertHall)
        ..setReverbMix((reverb / 100).clamp(0, 1));
    } else {
      effects.setReverbMix(0);
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Version ${variant.label} is on. Play one of your songs.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offers = ref.watch(earnOffersProvider);
    final account = ref.watch(accountControllerProvider);
    final offer = offers.value
        ?.where((o) => o.id == widget.campaignId)
        .firstOrNull;

    if (offer == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: offers.isLoading
              ? const CircularProgressIndicator()
              : const Padding(
                  padding: EdgeInsets.all(AppSpacing.xl),
                  child: EarnMessage(
                    icon: Icons.event_busy_rounded,
                    title: "This campaign isn't open now",
                    message: 'It may have filled up or ended. New ones appear on the Earn screen.',
                  ),
                ),
        ),
      );
    }

    final participation = _joined ?? offer.myParticipation;
    final issues = ref
        .read(campaignEligibilityServiceProvider)
        .check(
          offer,
          cloudAvailable: ref.watch(cloudBackendProvider) != null,
          signedIn: account.isSignedIn,
          emailConfirmed: account.user?.emailConfirmed ?? false,
        );

    if (participation != null &&
        participation.status.isOpen &&
        _listens == null &&
        offer.requiresListening) {
      unawaited(_loadListens(offer, participation));
    }

    return Scaffold(
      appBar: AppBar(title: Text(offer.type.label)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          AppSpacing.sm,
          AppSpacing.gutter,
          AppSpacing.xxl,
        ),
        children: [
          Text(offer.name, style: theme.textTheme.headlineSmall),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Sponsored by ${offer.sponsorName}',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Text(
                offer.reward.format(),
                style: theme.textTheme.displaySmall?.copyWith(
                  color: earnGreen,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(child: Text('for an accepted completion')),
            ],
          ),
          if (offer.isSandbox) ...[
            const SizedBox(height: AppSpacing.md),
            const EarnMessage(
              icon: Icons.science_rounded,
              color: AppColors.rewardsGold,
              title: 'Test campaign',
              message:
                  'This campaign uses test money to try things out. It will '
                  'never pay real money.',
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text(
            offer.description,
            style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
          ),
          const SizedBox(height: AppSpacing.xl),
          Text('What to do', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          ..._requirements(offer).map(
            (r) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: AppColors.ice,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(r)),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Who can take part', style: theme.textTheme.titleLarge),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Aged ${offer.minimumAge} or over · '
            '${offer.countries.contains('*') ? 'Any country where MoneyBeats operates' : offer.countries.join(', ')} · '
            '${offer.slotsRemaining} of ${offer.maximumParticipants} places left'
            '${offer.endsAt != null ? ' · until ${MaterialLocalizations.of(context).formatMediumDate(offer.endsAt!)}' : ''}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          if (_error != null) ...[
            EarnMessage(
              icon: Icons.error_outline_rounded,
              color: AppColors.danger,
              title: 'Not quite',
              message: _error!,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (_outcome != null) ...[
            _OutcomeCard(outcome: _outcome!),
            const SizedBox(height: AppSpacing.md),
          ],
          if (participation == null ||
              participation.status == ParticipationStatus.withdrawn ||
              participation.status == ParticipationStatus.expired)
            ..._joinSection(offer, issues)
          else if (participation.status.isOpen)
            ..._activitySection(offer, participation)
          else if (_outcome == null)
            EarnMessage(
              icon: participation.status == ParticipationStatus.approved
                  ? Icons.celebration_rounded
                  : Icons.info_outline_rounded,
              color: participation.status == ParticipationStatus.approved
                  ? earnGreen
                  : AppColors.ice,
              title: participation.status.label,
              message: participation.status == ParticipationStatus.approved
                  ? 'Thank you for taking part! ${participation.reward.format()} is recorded as a reward commitment'
                        '${participation.isSandbox ? ' (test money, not real)' : ''}. It can\'t be withdrawn yet.'
                  : participation.status == ParticipationStatus.submitted
                  ? 'A person will take a quick look at your submission. This page updates when they have.'
                  : participation.reasonCodes.isNotEmpty
                  ? describeCampaignReason(participation.reasonCodes.last)
                  : 'This participation has ended.',
            ),
          const SizedBox(height: AppSpacing.xl),
          const CommitmentNote(),
        ],
      ),
    );
  }

  List<String> _requirements(CampaignOffer offer) => [
    if (offer.type == CampaignType.sponsoredListening) 'Play one of your own songs. Nothing is uploaded; only a short listening summary is shared.',
    if (offer.type == CampaignType.artistDiscovery)
      'Listen to "${offer.trackTitle ?? 'the track'}" by ${offer.trackArtist ?? 'the artist'}, then share your honest thoughts.',
    if (offer.type == CampaignType.audioEvaluation &&
        offer.variants.length == 2)
      'Play one of your songs with ${offer.variants[0].name} (A), then ${offer.variants[1].name} (B), and say which sounded better.',
    if (offer.requiresListening)
      'Listen for at least ${_duration(offer.minListen)} and ${offer.requiredCompletionPct}% of the song, at ${_speed(offer.speedMin)}–${_speed(offer.speedMax)} speed.',
    if (offer.questions.isNotEmpty)
      'Answer ${offer.questions.length == 1 ? 'one question' : '${offer.questions.length} questions'}.',
    'About ${offer.estimatedMinutes} minutes in total.',
    if (offer.retriesAllowed) 'If something goes wrong, you can try again while your place is reserved.',
  ];

  List<Widget> _joinSection(
    CampaignOffer offer,
    List<EligibilityIssue> issues,
  ) {
    final theme = Theme.of(context);
    return [
      Text('Before you join', style: theme.textTheme.titleLarge),
      const SizedBox(height: AppSpacing.sm),
      Text('Why: ${offer.consent.purpose}', style: theme.textTheme.bodyMedium),
      const SizedBox(height: AppSpacing.sm),
      Text("What's shared with MoneyBeats:", style: theme.textTheme.titleSmall),
      for (final item in offer.consent.dataCollected)
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Text(
            '• ${CampaignConsent.describe(item)}',
            style: theme.textTheme.bodyMedium,
          ),
        ),
      const SizedBox(height: AppSpacing.sm),
      Text(offer.consent.recipients, style: theme.textTheme.bodyMedium),
      Text(
        'Kept for ${offer.consent.retentionDays} days.',
        style: theme.textTheme.bodySmall,
      ),
      const SizedBox(height: AppSpacing.sm),
      Text(
        'Completing the activity shows it met the campaign\'s requirements. '
        'Playback information on its own can\'t show whether someone was paying attention, '
        'so some submissions get a quick human look.',
        style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
      ),
      const SizedBox(height: AppSpacing.lg),
      if (issues.isNotEmpty)
        EarnMessage(
          icon: Icons.info_outline_rounded,
          title: issues.first.message,
          message: issues.first == EligibilityIssue.signInRequired
              ? 'Your music keeps working either way.'
              : 'You can still read about the campaign here.',
          actionLabel: issues.first == EligibilityIssue.signInRequired
              ? 'Sign in'
              : null,
          onAction: () => AppNav.openProfile(context, ref),
        )
      else ...[
        TextField(
          controller: _country,
          decoration: const InputDecoration(
            labelText: 'Country you live in',
            helperText: 'Two letters, like US or GB.',
          ),
          maxLength: 2,
          textCapitalization: TextCapitalization.characters,
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _ageConfirmed,
          onChanged: (v) => setState(() => _ageConfirmed = v ?? false),
          title: Text("I'm ${offer.minimumAge} or older"),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _consented,
          onChanged: (v) => setState(() => _consented = v ?? false),
          title: const Text(
            'I agree to share the information above for this campaign',
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        FilledButton.icon(
          onPressed:
              _busy ||
                  !_ageConfirmed ||
                  !_consented ||
                  _country.text.trim().length != 2
              ? null
              : () => _run(() async {
                  final service = ref.read(
                    campaignParticipationServiceProvider,
                  )!;
                  final p = await service.join(
                    offer,
                    countryCode: _country.text,
                    ageConfirmed: _ageConfirmed,
                  );
                  setState(() {
                    _joined = p;
                    _listens = null;
                    _outcome = null;
                  });
                  ref.invalidate(myParticipationsProvider);
                }),
          icon: const Icon(Icons.how_to_reg_rounded),
          label: Text(
            _busy ? 'Reserving your place…' : 'Join and reserve my place',
          ),
        ),
      ],
    ];
  }

  List<Widget> _activitySection(CampaignOffer offer, CampaignParticipation p) {
    final theme = Theme.of(context);
    final expires = p.reservationExpiresAt;
    return [
      Container(
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              "You're in! Your place is reserved.",
              style: theme.textTheme.titleMedium,
            ),
            if (expires != null)
              Text(
                'Finish by ${TimeOfDay.fromDateTime(expires).format(context)}'
                '${p.attempts > 0 ? ' · ${p.attempts} attempt${p.attempts == 1 ? '' : 's'} so far' : ''}.',
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
      if (offer.type == CampaignType.sponsoredListening &&
          offer.requiresListening)
        OutlinedButton.icon(
          onPressed: () =>
              ref.read(shellControllerProvider).selectTab(AppTab.library),
          icon: const Icon(Icons.library_music_rounded),
          label: const Text('Choose a song in your Library'),
        ),
      if (offer.type == CampaignType.artistDiscovery)
        OutlinedButton.icon(
          onPressed: _busy || !offer.hasAudio
              ? null
              : () => _run(() async {
                  final service = ref.read(
                    campaignParticipationServiceProvider,
                  )!;
                  final added = await service.addCampaignTrack(offer, p);
                  _trackFingerprint = added.sha256;
                  _addedTrackTitle = added.track.title;
                  await ref.read(audioPlayerServiceProvider).playTracks([
                    added.track,
                  ], sourceLabel: offer.name);
                  _listens = null;
                }),
          icon: const Icon(Icons.download_rounded),
          label: Text(
            _addedTrackTitle == null
                ? 'Add the track and play it'
                : 'Playing "$_addedTrackTitle"',
          ),
        ),
      if (offer.type == CampaignType.audioEvaluation &&
          offer.variants.length == 2)
        Row(
          children: [
            for (final v in offer.variants)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: v == offer.variants.first ? AppSpacing.sm : 0,
                  ),
                  child: OutlinedButton(
                    onPressed: () => _applyVariant(v),
                    child: Text(
                      'Version ${v.label}: ${v.name}',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
          ],
        ),
      if (offer.requiresListening) ...[
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: Text('Your listen', style: theme.textTheme.titleMedium),
            ),
            TextButton.icon(
              onPressed: () => setState(() => _listens = null),
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Refresh'),
            ),
          ],
        ),
        if (_listens == null)
          const LinearProgressIndicator()
        else if (_listens!.isEmpty)
          Text(
            'No finished listens since you joined yet. Play a song all the way through, then tap Refresh.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
            ),
          )
        else
          RadioGroup<String>(
            groupValue: _chosen?.upload.localSessionId,
            onChanged: (id) => setState(
              () => _chosen = _listens!.firstWhere(
                (l) => l.upload.localSessionId == id,
              ),
            ),
            child: Column(
              children: [
                for (final l in _listens!.take(5))
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: l.upload.localSessionId,
                    title: Text(l.title),
                    subtitle: Text(
                      '${l.upload.completionPercentage.round()}% · ${_duration(Duration(milliseconds: l.upload.uniqueContentMs))}'
                      '${l.artist != null ? ' · ${l.artist}' : ''}',
                    ),
                  ),
              ],
            ),
          ),
      ],
      for (final q in offer.questions) ...[
        const SizedBox(height: AppSpacing.lg),
        Text(
          '${q.prompt}${q.required ? '' : ' (optional)'}',
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        _question(q),
      ],
      const SizedBox(height: AppSpacing.xl),
      FilledButton.icon(
        onPressed: _busy || (offer.requiresListening && _chosen == null)
            ? null
            : () => _run(() async {
                final service = ref.read(campaignParticipationServiceProvider)!;
                final feedback = <String, Object?>{};
                for (final q in offer.questions) {
                  final value = q.kind == FeedbackKind.text
                      ? _texts[q.id]?.text.trim()
                      : _answers[q.id];
                  if (value != null && value != '') feedback[q.id] = value;
                }
                final outcome = await service.submit(
                  offer,
                  p,
                  listen: _chosen,
                  feedback: feedback,
                );
                setState(() {
                  _outcome = outcome;
                  _joined = CampaignParticipation(
                    id: p.id,
                    campaignId: p.campaignId,
                    campaignName: p.campaignName,
                    sponsorName: p.sponsorName,
                    campaignType: p.campaignType,
                    status: outcome.participationStatus,
                    reward: p.reward,
                    isSandbox: p.isSandbox,
                    reservationExpiresAt: p.reservationExpiresAt,
                    attempts: p.attempts + 1,
                    reasonCodes: outcome.reasonCodes,
                    joinedAt: p.joinedAt,
                  );
                  _listens = null;
                });
                ref
                  ..invalidate(myParticipationsProvider)
                  ..invalidate(earnOffersProvider);
              }),
        icon: const Icon(Icons.send_rounded),
        label: Text(_busy ? 'Sending…' : 'Submit'),
      ),
      const SizedBox(height: AppSpacing.sm),
      TextButton(
        onPressed: _busy
            ? null
            : () => _run(() async {
                await ref
                    .read(campaignParticipationServiceProvider)!
                    .withdraw(p.id);
                setState(() {
                  _joined = null;
                  _outcome = null;
                });
                ref
                  ..invalidate(earnOffersProvider)
                  ..invalidate(myParticipationsProvider);
              }),
        child: const Text('Withdraw and give my place back'),
      ),
    ];
  }

  Widget _question(FeedbackQuestion q) => switch (q.kind) {
    FeedbackKind.scale => Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (var i = 1; i <= q.scaleMax; i++)
          ChoiceChip(
            label: Text('$i'),
            selected: _answers[q.id] == i,
            onSelected: (_) => setState(() => _answers[q.id] = i),
          ),
      ],
    ),
    FeedbackKind.singleChoice => Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final o in q.options)
          ChoiceChip(
            label: Text(o),
            selected: _answers[q.id] == o,
            onSelected: (_) => setState(() => _answers[q.id] = o),
          ),
      ],
    ),
    FeedbackKind.text => TextField(
      controller: _texts.putIfAbsent(q.id, TextEditingController.new),
      maxLength: 1000,
      maxLines: 3,
      decoration: const InputDecoration(hintText: 'Your answer'),
    ),
  };

  static String _duration(Duration d) => d.inMinutes >= 1
      ? '${d.inMinutes} min ${d.inSeconds % 60 == 0 ? '' : '${d.inSeconds % 60} s'}'
            .trim()
      : '${d.inSeconds} seconds';

  static String _speed(double s) =>
      '${s.toStringAsFixed(s == s.roundToDouble() ? 0 : 2)}×';
}

class _OutcomeCard extends StatelessWidget {
  const _OutcomeCard({required this.outcome});

  final SubmissionOutcome outcome;

  @override
  Widget build(BuildContext context) {
    if (outcome.accepted) {
      return EarnMessage(
        icon: Icons.celebration_rounded,
        color: earnGreen,
        title: 'Completed, thank you!',
        message:
            '${outcome.reward.format()} is recorded as a reward commitment'
            '${outcome.isSandbox ? ' (test money, not real)' : ''}. It can\'t be withdrawn yet.',
      );
    }
    if (outcome.result == 'needs_review') {
      return const EarnMessage(
        icon: Icons.hourglass_top_rounded,
        title: 'Thanks! A person will take a quick look',
        message: 'Your place stays reserved while they do.',
      );
    }
    if (outcome.result == 'reservation_expired') {
      return const EarnMessage(
        icon: Icons.timer_off_rounded,
        title: 'Your reserved place ran out of time',
        message: 'If there are places left, you can join again.',
      );
    }
    return EarnMessage(
      icon: Icons.replay_rounded,
      color: AppColors.rewardsGold,
      title: outcome.attemptsLeft > 0
          ? 'Almost! Have another go'
          : 'This one didn\'t count',
      message: [
        ...outcome.reasonCodes.map(describeCampaignReason),
        if (outcome.attemptsLeft > 0)
          '${outcome.attemptsLeft} more ${outcome.attemptsLeft == 1 ? 'try' : 'tries'} while your place is reserved.',
      ].join(' '),
    );
  }
}
