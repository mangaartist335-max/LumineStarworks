// The account: signing up and in, email confirmation, password recovery,
// the profile, privacy switches, linking guest data and deleting the
// account. Music never depends on any of this.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/repositories/account_data_repository.dart';
import 'package:moneybeats/services/cloud/cloud_backend.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';
import 'package:moneybeats/services/sync/cloud_sync_service.dart';

enum AccountStatus {
  /// Accounts aren't set up in this build.
  unavailable,
  signedOut,
  signedIn,
}

@immutable
class AccountState {
  const AccountState({
    this.status = AccountStatus.signedOut,
    this.user,
    this.profile,
    this.avatarUrl,
    this.busy = false,
    this.error,
    this.notice,
    this.pendingConfirmationEmail,
    this.recoveringPassword = false,
    this.guestRecords,
    this.cloudSyncEnabled = true,
    this.listeningSyncEnabled = true,
    this.researchConsent = false,
    this.configProblem,
  });

  final AccountStatus status;
  final CloudUser? user;
  final CloudProfile? profile;
  final String? avatarUrl;

  /// A request is in flight (buttons show progress and ignore repeats).
  final bool busy;
  final CloudFailure? error;

  /// A short confirmation to show once ("Password updated").
  final String? notice;

  /// Signed up, waiting for the person to open the email link.
  final String? pendingConfirmationEmail;

  /// Opened a password-reset link: ask for a new password.
  final bool recoveringPassword;

  /// Guest records on this device the person hasn't decided about yet.
  final GuestRecordCounts? guestRecords;

  final bool cloudSyncEnabled;
  final bool listeningSyncEnabled;
  final bool researchConsent;

  /// Why accounts are off, when the build's cloud settings were unsafe.
  final String? configProblem;

  bool get isSignedIn => status == AccountStatus.signedIn;
  bool get isAvailable => status != AccountStatus.unavailable;

  AccountState copyWith({
    AccountStatus? status,
    CloudUser? user,
    CloudProfile? profile,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    bool? busy,
    CloudFailure? error,
    bool clearError = false,
    String? notice,
    bool clearNotice = false,
    String? pendingConfirmationEmail,
    bool clearPendingConfirmation = false,
    bool? recoveringPassword,
    GuestRecordCounts? guestRecords,
    bool clearGuestRecords = false,
    bool? cloudSyncEnabled,
    bool? listeningSyncEnabled,
    bool? researchConsent,
  }) => AccountState(
    status: status ?? this.status,
    user: user ?? this.user,
    profile: profile ?? this.profile,
    avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
    busy: busy ?? this.busy,
    error: clearError ? null : (error ?? this.error),
    notice: clearNotice ? null : (notice ?? this.notice),
    pendingConfirmationEmail: clearPendingConfirmation
        ? null
        : (pendingConfirmationEmail ?? this.pendingConfirmationEmail),
    recoveringPassword: recoveringPassword ?? this.recoveringPassword,
    guestRecords: clearGuestRecords
        ? null
        : (guestRecords ?? this.guestRecords),
    cloudSyncEnabled: cloudSyncEnabled ?? this.cloudSyncEnabled,
    listeningSyncEnabled: listeningSyncEnabled ?? this.listeningSyncEnabled,
    researchConsent: researchConsent ?? this.researchConsent,
    configProblem: configProblem,
  );
}

final accountControllerProvider =
    NotifierProvider<AccountController, AccountState>(AccountController.new);

class AccountController extends Notifier<AccountState> {
  StreamSubscription<AuthEvent>? _events;
  String? _enteringUserId;

  /// The research-participation policy people agree to.
  static const researchPolicyVersion = '2026-11';

  CloudBackend? get _cloud => ref.read(cloudBackendProvider);
  CloudSyncService? get _sync => ref.read(cloudSyncServiceProvider);

  static String _profileCacheKey(String uid) => 'cloud.profile.$uid';
  static String _guestDecisionKey(String uid) => 'cloud.guest_link.$uid';

  @override
  AccountState build() {
    final cloud = ref.watch(cloudBackendProvider);
    if (cloud == null) {
      return AccountState(
        status: AccountStatus.unavailable,
        configProblem: ref.watch(cloudConfigProvider).problem,
      );
    }
    _events = cloud.auth.events.listen(_onAuthEvent);
    ref.onDispose(() => _events?.cancel());

    final sync = ref.watch(cloudSyncServiceProvider);
    sync
      ?..onDeviceRevoked = _onDeviceRevoked
      ..onSessionExpired = _onSessionExpired;

    final restored = cloud.auth.currentUser;
    if (restored != null) {
      // A session restored from secure storage: carry on where we left off.
      scheduleMicrotask(() => _enter(restored));
      return AccountState(status: AccountStatus.signedIn, user: restored);
    }
    return const AccountState();
  }

  // ------------------------------------------------------------ helpers

  /// Runs [body] with progress and friendly errors. Ignores the call if
  /// another request is still running (no double sign-ups or deletions).
  Future<bool> _run(
    Future<void> Function(CloudBackend cloud) body, {
    String? success,
  }) async {
    final cloud = _cloud;
    if (cloud == null) {
      state = state.copyWith(
        error: const CloudFailure(CloudFailureCode.notConfigured),
      );
      return false;
    }
    if (state.busy) return false;
    state = state.copyWith(busy: true, clearError: true, clearNotice: true);
    try {
      await body(cloud);
      state = state.copyWith(busy: false, notice: success);
      return true;
    } on CloudFailure catch (failure) {
      state = state.copyWith(busy: false, error: failure);
      return false;
    } catch (_) {
      state = state.copyWith(
        busy: false,
        error: const CloudFailure(CloudFailureCode.unknown),
      );
      return false;
    }
  }

  void clearError() => state = state.copyWith(clearError: true);
  void dismissNotice() => state = state.copyWith(clearNotice: true);

  // ------------------------------------------------------- auth events

  void _onAuthEvent(AuthEvent event) {
    switch (event.kind) {
      case AuthEventKind.signedIn:
        final user = event.user;
        if (user != null && state.user?.id != user.id) {
          unawaited(_enter(user, freshSignIn: true));
        }
      case AuthEventKind.passwordRecovery:
        state = state.copyWith(recoveringPassword: true);
        final user = event.user;
        if (user != null && state.user?.id != user.id) {
          unawaited(_enter(user, freshSignIn: true));
        }
      case AuthEventKind.userUpdated:
        if (event.user != null) state = state.copyWith(user: event.user);
      case AuthEventKind.signedOut:
        if (state.isSignedIn) unawaited(_leave());
      case AuthEventKind.tokenRefreshed:
        break;
    }
  }

  Future<void> _enter(CloudUser user, {bool freshSignIn = false}) async {
    // The sign-in call and its auth event can both arrive; enter once.
    if (_enteringUserId == user.id) return;
    _enteringUserId = user.id;
    ref.read(accountScopeProvider).signIn(user.id);
    final settings = ref.read(settingsRepositoryProvider);
    CloudProfile? cached;
    try {
      final text = await settings.getString(_profileCacheKey(user.id));
      if (text != null) {
        cached = CloudProfile.fromJson(
          jsonDecode(text) as Map<String, dynamic>,
        );
      }
    } catch (_) {
      cached = null;
    }
    state = state.copyWith(
      status: AccountStatus.signedIn,
      user: user,
      profile: cached,
      clearPendingConfirmation: true,
      cloudSyncEnabled: await settings.getBool(
        CloudSettingsKeys.syncEnabled,
        fallback: true,
      ),
      listeningSyncEnabled: await settings.getBool(
        CloudSettingsKeys.listeningSyncEnabled,
        fallback: true,
      ),
    );

    // Guest records are only linked if the person says so.
    if (await settings.getString(_guestDecisionKey(user.id)) == null) {
      final counts = await ref
          .read(accountDataRepositoryProvider)
          .guestRecordCounts();
      if (counts.isEmpty) {
        await settings.setString(_guestDecisionKey(user.id), 'nothing');
      } else {
        state = state.copyWith(guestRecords: counts);
      }
    }

    unawaited(_sync?.start(user.id, freshSignIn: freshSignIn));
    await refreshProfile(quiet: true);
  }

  Future<void> _leave({String? notice}) async {
    _enteringUserId = null;
    ref.read(accountScopeProvider).signOut();
    await _sync?.stop();
    final configProblem = state.configProblem;
    state = AccountState(notice: notice, configProblem: configProblem);
  }

  void _onDeviceRevoked() {
    unawaited(() async {
      await _cloud?.auth.signOut();
      await _leave(notice: CloudFailureCode.deviceRevoked.message);
    }());
  }

  void _onSessionExpired() {
    unawaited(() async {
      await _cloud?.auth.signOut();
      await _leave(notice: CloudFailureCode.sessionExpired.message);
    }());
  }

  // ---------------------------------------------------------- sign up/in

  Future<bool> register({
    required String email,
    required String password,
    required String displayName,
    required String username,
  }) => _run((cloud) async {
    final outcome = await cloud.auth.signUp(
      email: email,
      password: password,
      username: username.trim().toLowerCase(),
      displayName: displayName.trim(),
    );
    if (outcome == SignUpOutcome.confirmationSent) {
      state = state.copyWith(pendingConfirmationEmail: email.trim());
    }
  });

  Future<bool> signIn({required String email, required String password}) =>
      _run((cloud) async {
        final user = await cloud.auth.signIn(email: email, password: password);
        if (state.user?.id != user.id) await _enter(user, freshSignIn: true);
      });

  /// Sends the confirmation email again (to [email], or the address just
  /// used to sign up).
  Future<bool> resendConfirmation([String? email]) => _run((cloud) async {
    final to = (email ?? state.pendingConfirmationEmail)?.trim();
    if (to == null || to.isEmpty) return;
    await cloud.auth.resendConfirmation(to);
    state = state.copyWith(pendingConfirmationEmail: to);
  }, success: 'We sent another confirmation link.');

  /// After confirming in the browser on another device: try signing in.
  void forgetPendingConfirmation() =>
      state = state.copyWith(clearPendingConfirmation: true);

  /// The screen shows its own confirmation, so there's no notice here.
  Future<bool> sendPasswordReset(String email) =>
      _run((cloud) => cloud.auth.sendPasswordReset(email));

  Future<bool> completePasswordReset(String newPassword) => _run((cloud) async {
    await cloud.auth.updatePassword(newPassword);
    state = state.copyWith(recoveringPassword: false);
  }, success: 'Your new password is set.');

  Future<bool> changePassword({
    required String currentPassword,
    required String newPassword,
  }) => _run((cloud) async {
    await cloud.auth.reauthenticate(currentPassword);
    await cloud.auth.updatePassword(newPassword);
  }, success: 'Your password has been changed.');

  Future<bool> changeEmail(String newEmail) => _run(
    (cloud) => cloud.auth.updateEmail(newEmail),
    success: 'Check both inboxes: we sent a confirmation link to each.',
  );

  Future<bool> signOut() => _run((cloud) async {
    await _sync?.stop();
    await cloud.auth.signOut();
    await _leave();
  });

  // ------------------------------------------------------------ profile

  Future<void> refreshProfile({bool quiet = false}) async {
    final cloud = _cloud;
    final user = state.user;
    if (cloud == null || user == null) return;
    try {
      final profile = await cloud.profiles.fetchProfile();
      await ref
          .read(settingsRepositoryProvider)
          .setString(_profileCacheKey(user.id), jsonEncode(profile.toJson()));
      String? avatar;
      if (profile.avatarPath != null) {
        avatar = await cloud.profiles.avatarUrl(profile.avatarPath!);
      }
      final prefs = await cloud.profiles.fetchPreferences();
      final consents = await cloud.account.activeConsents();
      if (state.user?.id != user.id) return;
      final settings = ref.read(settingsRepositoryProvider);
      await settings.setBool(
        CloudSettingsKeys.syncEnabled,
        prefs.cloudSyncEnabled,
      );
      await settings.setBool(
        CloudSettingsKeys.listeningSyncEnabled,
        prefs.listeningHistoryEnabled,
      );
      state = state.copyWith(
        profile: profile,
        avatarUrl: avatar,
        clearAvatarUrl: avatar == null,
        cloudSyncEnabled: prefs.cloudSyncEnabled,
        listeningSyncEnabled: prefs.listeningHistoryEnabled,
        researchConsent: consents.contains(ConsentType.research),
      );
    } on CloudFailure catch (failure) {
      if (!quiet) state = state.copyWith(error: failure);
      if (failure.code == CloudFailureCode.sessionExpired) _onSessionExpired();
    }
  }

  Future<bool> updateProfile({String? displayName, String? username}) => _run((
    cloud,
  ) async {
    final profile = await cloud.profiles.updateProfile(
      displayName: displayName,
      username: username,
    );
    state = state.copyWith(profile: profile);
    await ref
        .read(settingsRepositoryProvider)
        .setString(_profileCacheKey(profile.id), jsonEncode(profile.toJson()));
  }, success: 'Profile saved.');

  Future<bool> setAvatar(Uint8List bytes, String extension) =>
      _run((cloud) async {
        final profile = await cloud.profiles.uploadAvatar(bytes, extension);
        final url = profile.avatarPath == null
            ? null
            : await cloud.profiles.avatarUrl(profile.avatarPath!);
        state = state.copyWith(profile: profile, avatarUrl: url);
      }, success: 'Profile picture updated.');

  Future<bool> removeAvatar() => _run((cloud) async {
    final profile = await cloud.profiles.removeAvatar();
    state = state.copyWith(profile: profile, clearAvatarUrl: true);
  }, success: 'Profile picture removed.');

  // ------------------------------------------------- guest data linking

  /// The person's answer about this device's guest records. Linking is only
  /// ever done on an explicit yes, and only to the account signed in now.
  Future<void> resolveGuestRecords({required bool link}) async {
    final user = state.user;
    if (user == null) return;
    if (link) {
      await ref.read(accountDataRepositoryProvider).linkGuestRecords(user.id);
    }
    await ref
        .read(settingsRepositoryProvider)
        .setString(_guestDecisionKey(user.id), link ? 'linked' : 'kept_local');
    state = state.copyWith(
      clearGuestRecords: true,
      notice: link
          ? 'Linked to your account. It will sync in a moment.'
          : 'Kept on this device only.',
    );
    _sync?.schedule(immediate: true);
  }

  // ----------------------------------------------------- privacy switches

  Future<bool> setCloudSync(bool enabled) => _run((cloud) async {
    await _savePreferences(cloud, cloudSyncEnabled: enabled);
    await ref
        .read(settingsRepositoryProvider)
        .setBool(CloudSettingsKeys.syncEnabled, enabled);
    state = state.copyWith(cloudSyncEnabled: enabled);
    unawaited(_sync?.syncNow());
  });

  Future<bool> setListeningSync(bool enabled) => _run((cloud) async {
    await _savePreferences(cloud, listeningHistoryEnabled: enabled);
    await ref
        .read(settingsRepositoryProvider)
        .setBool(CloudSettingsKeys.listeningSyncEnabled, enabled);
    state = state.copyWith(listeningSyncEnabled: enabled);
    _sync?.schedule(immediate: true);
  });

  /// Saves preferences with a version check; if another device changed
  /// them in the meantime, re-reads and applies this change on top.
  Future<void> _savePreferences(
    CloudBackend cloud, {
    bool? cloudSyncEnabled,
    bool? listeningHistoryEnabled,
  }) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final current = await cloud.profiles.fetchPreferences();
      try {
        await cloud.profiles.updatePreferences(
          current,
          cloudSyncEnabled: cloudSyncEnabled,
          listeningHistoryEnabled: listeningHistoryEnabled,
        );
        return;
      } on CloudFailure catch (f) {
        if (f.code != CloudFailureCode.conflict || attempt == 1) rethrow;
      }
    }
  }

  Future<bool> setResearchConsent(bool granted) => _run((cloud) async {
    if (granted) {
      await cloud.account.grantConsent(
        ConsentType.research,
        researchPolicyVersion,
      );
    } else {
      await cloud.account.revokeConsent(ConsentType.research);
    }
    state = state.copyWith(researchConsent: granted);
  });

  Future<bool> clearCloudListeningHistory() => _run(
    (cloud) => cloud.listening.clearHistory(),
    success: 'Your listening history was removed from the cloud.',
  );

  /// Everything the cloud holds for this account (null if it failed).
  Future<Map<String, dynamic>?> exportData() async {
    Map<String, dynamic>? data;
    final ok = await _run((cloud) async {
      data = await cloud.account.exportData();
    });
    return ok ? data : null;
  }

  // ------------------------------------------------------------ devices

  Future<bool> revokeDevice(String deviceId) => _run((cloud) async {
    await cloud.devices.revoke(deviceId);
    ref.invalidate(connectedDevicesProvider);
  }, success: 'Device removed.');

  // ---------------------------------------------------- account deletion

  /// Deletes the account after confirming the password. [keepLocalMusic]
  /// keeps this device's songs, playlists and presets (as guest data);
  /// otherwise they're removed from this device too.
  Future<bool> deleteAccount({
    required String password,
    required bool keepLocalMusic,
  }) => _run((cloud) async {
    final uid = state.user?.id;
    if (uid == null) throw const CloudFailure(CloudFailureCode.sessionExpired);
    await cloud.auth.reauthenticate(password);
    await _sync?.stop();
    await cloud.account.deleteAccount();

    final data = ref.read(accountDataRepositoryProvider);
    if (keepLocalMusic) {
      await data.releaseAccount(uid);
    } else {
      await _eraseLocalLibrary();
    }
    await ref.read(deviceIdentityStoreProvider).reset();
    final settings = ref.read(settingsRepositoryProvider);
    await settings.remove(_profileCacheKey(uid));
    await settings.remove(_guestDecisionKey(uid));
    await cloud.auth.signOut();
    await _leave(notice: 'Your MoneyBeats account has been deleted.');
  });

  Future<void> _eraseLocalLibrary() async {
    final tracks = ref.read(trackRepositoryProvider);
    for (final track in await tracks.getAll()) {
      await tracks.delete(track.id);
    }
    await ref.read(listeningSessionRepositoryProvider).clearAll();
    await ref.read(accountDataRepositoryProvider).wipeCollections();
  }
}
