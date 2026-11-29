// The account screens in the real app, with an in-memory cloud: guest mode,
// registration and email confirmation, sign-in errors, password recovery,
// linking guest data, connected devices and account deletion.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/features/account/account_controller.dart';
import 'package:moneybeats/features/account/auth_screens.dart';
import 'package:moneybeats/features/account/profile_screen.dart';
import 'package:moneybeats/main.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/services/cloud/cloud_models.dart';

import '../helpers/fake_cloud.dart';
import '../helpers/fakes.dart';
import '../helpers/test_env.dart';

const _password = 'Listen2Music!';

class _App {
  _App(this.env, this.cloud, this.container);
  final TestEnv env;
  final FakeCloud? cloud;
  final ProviderContainer container;
}

Future<void> _settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_App> _open(
  WidgetTester tester, {
  FakeCloud? cloud,
  bool guestSession = false,
}) async {
  final env = (await tester.runAsync(() async {
    final env = await TestEnv.create(noIsolate: true);
    if (guestSession) {
      final start = DateTime.utc(2026, 11, 20, 9);
      await env.listening.finalize(
        ListeningSession(
          id: 'guest-1',
          trackId: null,
          trackTitle: 'Guest Song',
          startedAt: start,
          endedAt: start.add(const Duration(minutes: 3)),
          status: ListeningSessionStatus.completed,
          createdAt: start,
          updatedAt: start,
          policyVersion: 1,
          elapsed: const Duration(minutes: 3),
          mediaDuration: const Duration(minutes: 3),
          uniqueContentPlayed: const Duration(minutes: 3),
        ),
      );
    }
    return env;
  }))!;
  addTearDown(() async => tester.runAsync(env.dispose));
  tester.view.physicalSize = const Size(420, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final audio = FakeAudioPlayerService();
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      appDatabaseProvider.overrideWithValue(env.database),
      storageServiceProvider.overrideWithValue(env.storage),
      audioPlayerServiceProvider.overrideWithValue(audio),
      audioFilePickerProvider.overrideWithValue(FakeAudioFilePicker()),
      cloudBackendProvider.overrideWithValue(cloud?.backend),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MoneyBeatsApp(),
    ),
  );
  await _settle(tester);
  await tester.tap(find.byTooltip('Your profile').first);
  await _settle(tester);
  expect(find.byType(ProfileScreen), findsOneWidget);
  return _App(env, cloud, container);
}

void accountTest(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, 4);
  });
}

Future<void> _type(WidgetTester tester, String label, String text) async {
  await tester.enterText(find.widgetWithText(TextFormField, label), text);
  await tester.pump();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await tester.pump(); // lay out the scrolled position before tapping
  await tester.tap(finder);
  await _settle(tester);
}

void main() {
  accountTest('without cloud settings the app stays a happy offline player', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('Listening offline'), findsOneWidget);
    expect(find.text('Create account'), findsNothing);
    expect(find.text('Available cash balance'), findsOneWidget);
    expect(find.text(r'$0.00'), findsWidgets);
    expect(find.text('Rewards coming soon'), findsOneWidget);
    expect(find.text('Songs completed'), findsOneWidget);
  });

  accountTest('registration validates input, then waits for the email link', (
    tester,
  ) async {
    final cloud = FakeCloud();
    await _open(tester, cloud: cloud);
    expect(find.text('Listening as a guest'), findsOneWidget);

    await _tapText(tester, 'Create account');
    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.text('Keep listening without an account'), findsOneWidget);
    await _tapText(tester, 'Create account');
    expect(find.byType(RegisterScreen), findsOneWidget);

    // Empty and weak input is caught before anything is sent.
    await _tapText(tester, 'Create account');
    expect(find.text('Please enter a name.'), findsOneWidget);
    expect(find.text('Please enter your email.'), findsOneWidget);
    await _type(tester, 'Your name', 'Ana Beats');
    expect(
      find.text('ana_beats'),
      findsOneWidget,
      reason: 'a username is suggested',
    );
    await _type(tester, 'Email', 'ana@example.test');
    await _type(tester, 'Password', 'short');
    await _type(tester, 'Confirm password', 'short');
    await _tapText(tester, 'Create account');
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    expect(cloud.auth.sentEmails, isEmpty);

    await _type(tester, 'Password', _password);
    await _type(tester, 'Confirm password', _password);
    await _tapText(tester, 'Create account');
    expect(find.byType(VerifyEmailScreen), findsOneWidget);
    expect(find.textContaining('ana@example.test'), findsWidgets);
    expect(cloud.auth.sentEmails, ['confirm:ana@example.test']);

    await _tapText(tester, 'Send the link again');
    expect(cloud.auth.sentEmails, hasLength(2));

    // Signing in before confirming explains what to do.
    await _tapText(tester, "I've confirmed, sign me in");
    await _type(tester, 'Password', _password);
    await _tapText(tester, 'Sign in');
    expect(
      find.text(CloudFailureCode.emailNotConfirmed.message),
      findsOneWidget,
    );
    expect(find.text('Send a new confirmation link'), findsOneWidget);

    cloud.auth.confirm('ana@example.test');
    await _tapText(tester, 'Sign in');
    expect(find.byType(LoginScreen), findsNothing, reason: 'the flow closes');
    expect(find.text('Your profile'), findsOneWidget);
    expect(find.text('Email verified'), findsOneWidget);
    expect(find.text('Cloud synchronization'), findsOneWidget);
  });

  accountTest(
    'wrong passwords get a kind message, and repeated taps send one request',
    (tester) async {
      final cloud = FakeCloud();
      cloud.auth.addAccount('ben@example.test', _password);
      await _open(tester, cloud: cloud);
      await _tapText(tester, 'I already have an account');
      await _type(tester, 'Email', 'ben@example.test');
      await _type(tester, 'Password', 'WrongPass1');
      final before = cloud.state.calls;
      final button = find.widgetWithText(FilledButton, 'Sign in');
      // A slow network: the second tap lands while the first is in flight.
      cloud.state.hold = Completer<void>();
      await tester.tap(button);
      await tester.tap(button, warnIfMissed: false);
      cloud.state.hold!.complete();
      cloud.state.hold = null;
      await _settle(tester);
      expect(
        cloud.state.calls - before,
        1,
        reason: 'no duplicate sign-in requests',
      );
      expect(
        find.text(CloudFailureCode.invalidCredentials.message),
        findsOneWidget,
      );

      // Offline: a friendly message, and music is unaffected.
      cloud.state.offline = true;
      await _type(tester, 'Password', _password);
      await _tapText(tester, 'Sign in');
      expect(find.text(CloudFailureCode.offline.message), findsOneWidget);
    },
  );

  accountTest(
    'forgot password sends a link, and the link asks for a new password',
    (tester) async {
      final cloud = FakeCloud();
      cloud.auth.addAccount('cy@example.test', _password);
      await _open(tester, cloud: cloud);
      await _tapText(tester, 'I already have an account');
      await _type(tester, 'Email', 'cy@example.test');
      await _tapText(tester, 'Forgot password?');
      await _tapText(tester, 'Send reset link');
      expect(cloud.auth.sentEmails, ['reset:cy@example.test']);
      expect(find.textContaining('a reset link is on its way'), findsOneWidget);
      await _tapText(tester, 'Back to sign in');
      await tester.tap(find.byType(BackButton).first);
      await _settle(tester);

      cloud.auth.openRecoveryLink('cy@example.test');
      await _settle(tester);
      expect(find.byType(ResetPasswordScreen), findsOneWidget);
      await _type(tester, 'New password', 'BrandNew123');
      await _type(tester, 'Confirm new password', 'BrandNew123');
      await _tapText(tester, 'Save password');
      expect(cloud.auth.passwordOf('cy@example.test'), 'BrandNew123');
      expect(find.byType(ResetPasswordScreen), findsNothing);
    },
  );

  accountTest('guest data is only linked when the person says so', (
    tester,
  ) async {
    final cloud = FakeCloud();
    cloud.auth.addAccount('dee@example.test', _password);
    final app = await _open(tester, cloud: cloud, guestSession: true);
    await _tapText(tester, 'I already have an account');
    await _type(tester, 'Email', 'dee@example.test');
    await _type(tester, 'Password', _password);
    await _tapText(tester, 'Sign in');
    expect(
      find.text("Add this device's data to your account?"),
      findsOneWidget,
    );
    expect(find.textContaining('1 listening session'), findsOneWidget);
    expect(cloud.listening.stored, isEmpty);

    await _tapText(tester, 'Link to my account');
    await tester.runAsync(
      () => app.container.read(cloudSyncServiceProvider)!.syncNow(),
    );
    await _settle(tester);
    expect(find.text("Add this device's data to your account?"), findsNothing);
    expect(cloud.listening.stored, hasLength(1));
    expect(
      cloud.listening.stored.values.single.assessmentStatus,
      'flagged',
      reason: 'linked guest history is marked as such',
    );
  });

  accountTest('connected devices can be removed', (tester) async {
    final cloud = FakeCloud();
    cloud.auth.addAccount('eve@example.test', _password);
    await _open(tester, cloud: cloud);
    await _tapText(tester, 'I already have an account');
    await _type(tester, 'Email', 'eve@example.test');
    await _type(tester, 'Password', _password);
    await _tapText(tester, 'Sign in');
    await _settle(tester);
    await cloud.devices.register(
      const DeviceIdentity(
        deviceId: 'old-tablet',
        deviceName: 'Old tablet',
        platform: 'android',
      ),
    );

    await _tapText(tester, 'Connected devices');
    expect(find.text('This device'), findsOneWidget);
    expect(find.text('Old tablet'), findsOneWidget);
    await _tapText(tester, 'Remove');
    expect(find.text('Remove Old tablet?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await _settle(tester);
    expect(cloud.devices.revoked, contains('old-tablet'));
    expect(find.text('Removed'), findsOneWidget);
  });

  accountTest(
    'deleting the account needs the password and keeps music by choice',
    (tester) async {
      final cloud = FakeCloud();
      cloud.auth.addAccount('fay@example.test', _password);
      final app = await _open(tester, cloud: cloud);
      await _tapText(tester, 'I already have an account');
      await _type(tester, 'Email', 'fay@example.test');
      await _type(tester, 'Password', _password);
      await _tapText(tester, 'Sign in');

      await _tapText(tester, 'Privacy and data');
      expect(find.text('Sync with my account'), findsOneWidget);
      await _tapText(tester, 'Delete my account');
      final delete = find.widgetWithText(FilledButton, 'Delete my account');
      expect(
        tester.widget<FilledButton>(delete).onPressed,
        isNull,
        reason: 'disabled until the person ticks the box',
      );
      await _tapText(tester, "I understand this can't be undone");
      await _type(tester, 'Password', 'WrongPass1');
      await tester.tap(delete);
      await _settle(tester);
      expect(
        find.text(CloudFailureCode.invalidCredentials.message),
        findsOneWidget,
      );
      expect(cloud.account.deleted, isFalse);

      await _type(tester, 'Password', _password);
      await tester.tap(delete);
      await _settle(tester);
      expect(cloud.account.deleted, isTrue);
      expect(app.container.read(accountControllerProvider).isSignedIn, isFalse);
      expect(
        find.text('Your MoneyBeats account has been deleted.'),
        findsOneWidget,
      );
    },
  );
}
