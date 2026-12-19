// What the app needs from the cloud, as interfaces. The Supabase versions
// live in supabase_cloud.dart; tests use in-memory fakes. Everything here
// throws [CloudFailure] with a message people can understand.

import 'dart:typed_data';

import 'package:moneybeats/models/commercial.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/sync/sync_journal.dart';

/// Changes to who is signed in.
enum AuthEventKind {
  signedIn,
  signedOut,

  /// The person opened a password-reset link: ask for a new password.
  passwordRecovery,
  userUpdated,
  tokenRefreshed,
}

class AuthEvent {
  const AuthEvent(this.kind, this.user);

  final AuthEventKind kind;
  final CloudUser? user;
}

abstract class AuthRepository {
  /// The signed-in user (restored from secure storage at start-up).
  CloudUser? get currentUser;

  Stream<AuthEvent> get events;

  Future<SignUpOutcome> signUp({
    required String email,
    required String password,
    required String username,
    required String displayName,
  });

  Future<CloudUser> signIn({required String email, required String password});

  Future<void> resendConfirmation(String email);

  Future<void> sendPasswordReset(String email);

  /// Sets a new password for the signed-in user (also used after opening a
  /// reset link).
  Future<void> updatePassword(String newPassword);

  /// Starts an email change (confirmed through links in both inboxes).
  Future<void> updateEmail(String newEmail);

  /// Signs in again with the current email, to prove it's really them right
  /// before something sensitive.
  Future<void> reauthenticate(String password);

  Future<void> refreshSession();

  /// Ends the session on this device (and its refresh token on the server).
  Future<void> signOut();
}

abstract class RemoteProfileRepository {
  Future<CloudProfile> fetchProfile();

  Future<CloudProfile> updateProfile({String? displayName, String? username});

  /// Uploads a new picture (PNG, JPEG or WebP, up to 2 MB) and returns the
  /// updated profile.
  Future<CloudProfile> uploadAvatar(Uint8List bytes, String extension);

  Future<CloudProfile> removeAvatar();

  /// A short-lived link to the (private) picture.
  Future<String?> avatarUrl(String path);

  Future<CloudPreferences> fetchPreferences();

  /// Saves preferences only if nobody changed them since [basedOn] was read.
  Future<CloudPreferences> updatePreferences(
    CloudPreferences basedOn, {
    bool? cloudSyncEnabled,
    bool? listeningHistoryEnabled,
  });
}

abstract class RemoteDeviceRepository {
  /// Registers (or refreshes) this device. Throws [CloudFailureCode.deviceRevoked]
  /// if the person removed it.
  Future<void> register(DeviceIdentity device);

  /// Removes a device: its sync stops and its server session ends.
  Future<void> revoke(String deviceId);

  Future<List<CloudDevice>> list();
}

abstract class RemoteListeningRepository {
  /// Uploads up to 50 finished sessions. Safe to repeat: already-received
  /// sessions come back as "duplicate".
  Future<List<ListeningAck>> submit(
    String deviceId,
    List<ListeningUpload> sessions,
  );

  /// Removes this account's listening history from the cloud. Devices can't
  /// upload anything older again.
  Future<int> clearHistory();
}

/// Presets and playlists: whole records with versions.
abstract class RemoteRecordRepository {
  SyncRecordType get type;

  Future<SaveResult> save(
    String id,
    String name,
    Map<String, dynamic> data,
    int baseVersion,
  );

  /// Returns 'deleted', 'conflict' or 'missing'.
  Future<String> delete(String id, {int? baseVersion});

  /// The cloud copy of one record (null if it doesn't exist).
  Future<RemoteRecord?> fetch(String id);

  Future<RemoteChanges> changesSince(DateTime? since);
}

abstract class RemoteAccountRepository {
  /// Everything the cloud holds for this account, as JSON.
  Future<Map<String, dynamic>> exportData();

  /// Permanently deletes the account. Call [AuthRepository.reauthenticate]
  /// first: the server insists on a recent sign-in.
  Future<void> deleteAccount();

  /// Active optional consents (e.g. research participation).
  Future<Set<String>> activeConsents();

  Future<void> grantConsent(String type, String policyVersion);

  Future<void> revokeConsent(String type);
}

/// Funded campaigns (Phase 5). The server decides everything: what's open,
/// who can join, and whether a completion is accepted. Errors are
/// [CampaignFailure]s (or [CloudFailure]s for connection problems).
abstract class RemoteCommercialRepository {
  /// Open, funded campaigns with a place left (plus ones you're in).
  Future<List<CampaignOffer>> availableCampaigns();

  /// Reserves a funded place. Returns your participation.
  Future<CampaignParticipation> join(
    CampaignOffer offer, {
    required String countryCode,
    required bool ageConfirmed,
  });

  Future<void> withdraw(String participationId);

  Future<List<CampaignParticipation>> myParticipations();

  /// Submits the activity: the listening summary (if the campaign needs one)
  /// and the feedback answers.
  Future<SubmissionOutcome> submit({
    required String participationId,
    String? deviceId,
    ListeningUpload? session,
    Map<String, Object?> feedback = const {},
  });

  /// A short-lived link to an artist discovery track (participants only).
  Future<({Uri url, String sha256, String? title, String? artist})>
  campaignTrack(String participationId);
}

/// Builds without accounts have no campaigns.
class UnavailableCommercialRepository implements RemoteCommercialRepository {
  const UnavailableCommercialRepository();

  static const _failure = CloudFailure(CloudFailureCode.notConfigured);

  @override
  Future<List<CampaignOffer>> availableCampaigns() async => const [];

  @override
  Future<CampaignParticipation> join(
    CampaignOffer offer, {
    required String countryCode,
    required bool ageConfirmed,
  }) => throw _failure;

  @override
  Future<void> withdraw(String participationId) => throw _failure;

  @override
  Future<List<CampaignParticipation>> myParticipations() async => const [];

  @override
  Future<SubmissionOutcome> submit({
    required String participationId,
    String? deviceId,
    ListeningUpload? session,
    Map<String, Object?> feedback = const {},
  }) => throw _failure;

  @override
  Future<({Uri url, String sha256, String? title, String? artist})>
  campaignTrack(String participationId) => throw _failure;
}

/// All of the cloud, in one place for dependency injection.
class CloudBackend {
  const CloudBackend({
    required this.auth,
    required this.profiles,
    required this.devices,
    required this.listening,
    required this.presets,
    required this.playlists,
    required this.account,
    this.commercial = const UnavailableCommercialRepository(),
  });

  final AuthRepository auth;
  final RemoteProfileRepository profiles;
  final RemoteDeviceRepository devices;
  final RemoteListeningRepository listening;
  final RemoteRecordRepository presets;
  final RemoteRecordRepository playlists;
  final RemoteAccountRepository account;
  final RemoteCommercialRepository commercial;

  RemoteRecordRepository records(SyncRecordType type) =>
      type == SyncRecordType.audioPreset ? presets : playlists;
}
