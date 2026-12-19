// The Earn tab in the real app, with an in-memory cloud: what people see
// without accounts or signed out, funded (test) campaigns, consent and
// joining, submitting a listen, and the Wallet staying at $0.00.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moneybeats/core/providers.dart';
import 'package:moneybeats/features/earn/campaign_screen.dart';
import 'package:moneybeats/main.dart';
import 'package:moneybeats/models/listening.dart';
import 'package:moneybeats/repositories/listening_session_repository.dart';
import 'package:moneybeats/services/cloud/account_scope.dart';

import '../helpers/fake_cloud.dart';
import '../helpers/fakes.dart';
import '../helpers/test_env.dart';

Future<void> _settle(WidgetTester tester, [int frames = 8]) async {
  for (var i = 0; i < frames; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<TestEnv> _open(
  WidgetTester tester, {
  FakeCloud? cloud,
  double width = 420,
}) async {
  final env = (await tester.runAsync(() => TestEnv.create(noIsolate: true)))!;
  addTearDown(() async => tester.runAsync(env.dispose));
  tester.view.physicalSize = Size(width, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      appDatabaseProvider.overrideWithValue(env.database),
      storageServiceProvider.overrideWithValue(env.storage),
      audioPlayerServiceProvider.overrideWithValue(FakeAudioPlayerService()),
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
  await tester.tap(find.text('Earn').last);
  await _settle(tester);
  return env;
}

Future<void> _tapText(WidgetTester tester, String text) async {
  if (find.text(text).evaluate().isEmpty) {
    // Long pages build lazily: scroll until it exists.
    final screen = find.byType(CampaignScreen);
    await tester.scrollUntilVisible(
      find.text(text),
      300,
      scrollable: screen.evaluate().isEmpty
          ? find.byType(Scrollable).first
          : find
                .descendant(of: screen, matching: find.byType(Scrollable))
                .first,
    );
  }
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await _settle(tester);
}

void earnTest(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, 4);
  });
}

void main() {
  earnTest(
    'without accounts, Earn says it is coming and music works as usual',
    (tester) async {
      await _open(tester);
      expect(find.text('Coming soon'), findsOneWidget);
      expect(
        find.textContaining('Your music works exactly as usual'),
        findsOneWidget,
      );
    },
  );

  earnTest('the six tabs fit a small phone', (tester) async {
    await _open(tester, width: 360);
    expect(tester.takeException(), isNull);
    for (final label in [
      'Home',
      'Library',
      'Studio',
      'Activity',
      'Earn',
      'Wallet',
    ]) {
      expect(find.text(label), findsWidgets);
    }
  });

  earnTest('signed out, Earn invites you to sign in', (tester) async {
    await _open(tester, cloud: FakeCloud());
    expect(find.text('Sign in to see funded campaigns'), findsOneWidget);
  });

  earnTest('with no funded campaigns, nothing is made up', (tester) async {
    final cloud = FakeCloud();
    cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
    await cloud.auth.signIn(
      email: 'ana@example.test',
      password: 'Listen2Music!',
    );
    await _open(tester, cloud: cloud);
    expect(find.text('No funded opportunities right now'), findsOneWidget);
  });

  earnTest(
    'join a funded test campaign, submit a listen, and see the commitment recorded',
    (tester) async {
      final cloud = FakeCloud();
      final userId = cloud.auth.addAccount('ana@example.test', 'Listen2Music!');
      await cloud.auth.signIn(
        email: 'ana@example.test',
        password: 'Listen2Music!',
      );
      cloud.commercial.addOffer(
        id: 'camp',
        name: 'Sunday listening session',
        sandbox: true,
        questions: [
          {
            'id': 'enjoyment',
            'kind': 'scale',
            'prompt': 'How much did you enjoy it?',
            'scale_max': 5,
          },
        ],
      );
      final env = await _open(tester, cloud: cloud);

      expect(find.text('Sunday listening session'), findsOneWidget);
      expect(find.text(r'$5.00'), findsWidgets);
      expect(find.text('Test campaign'), findsOneWidget);
      expect(find.text('3 places left'), findsOneWidget);

      await _tapText(tester, 'Artist Discovery');
      expect(
        find.text('Sunday listening session'),
        findsNothing,
        reason: 'filters work',
      );
      await tester.ensureVisible(find.text('All', skipOffstage: false));
      await tester.pump();
      await _tapText(tester, 'All');

      await _tapText(tester, 'Sunday listening session');
      expect(find.byType(CampaignScreen), findsOneWidget);
      expect(
        find.textContaining('This campaign uses test money'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Never the music file or its name'),
        findsOneWidget,
      );
      expect(
        find.textContaining("can't show whether someone was paying attention"),
        findsOneWidget,
      );

      final join = find.widgetWithText(
        FilledButton,
        'Join and reserve my place',
      );
      await tester.scrollUntilVisible(
        join,
        300,
        scrollable: find
            .descendant(
              of: find.byType(CampaignScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        tester.widget<FilledButton>(join).onPressed,
        isNull,
        reason: 'consent comes first',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Country you live in'),
        'US',
      );
      await _tapText(tester, "I'm 18 or older");
      await _tapText(
        tester,
        'I agree to share the information above for this campaign',
      );
      await _tapText(tester, 'Join and reserve my place');
      expect(find.text("You're in! Your place is reserved."), findsOneWidget);
      expect(
        find.textContaining('No finished listens since you joined'),
        findsOneWidget,
      );

      // Listen to a song (recorded by the Listening Intelligence Engine).
      await tester.runAsync(() async {
        final start = cloud.state.now.subtract(const Duration(minutes: 10));
        await ListeningSessionRepository(
          env.database,
          scope: AccountScope(userId),
        ).finalize(
          ListeningSession(
            id: 'listen-1',
            trackId: null,
            trackTitle: 'My Favourite Song',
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
      });
      await _tapText(tester, 'Refresh');
      expect(find.text('My Favourite Song'), findsOneWidget);

      await _tapText(tester, '4');
      await _tapText(tester, 'Submit');
      expect(find.text('Completed, thank you!'), findsOneWidget);
      expect(
        find.textContaining(
          r'$5.00 is recorded as a reward commitment (test money, not real)',
        ),
        findsOneWidget,
      );
      expect(cloud.commercial.submissions.single['feedback'], {'enjoyment': 4});

      // The Wallet balance is untouched.
      await tester.pageBack();
      await _settle(tester);
      await tester.tap(find.text('Wallet').last);
      await _settle(tester);
      expect(find.text('Balance'), findsOneWidget);
      expect(find.byKey(const Key('wallet-balance')), findsOneWidget);
      expect(
        find.text(r'$0.00'),
        findsWidgets,
        reason: 'the balance stays at zero',
      );
      expect(
        find.textContaining(
          "They aren't part of your balance and can't be withdrawn yet",
        ),
        findsOneWidget,
      );
    },
  );
}
