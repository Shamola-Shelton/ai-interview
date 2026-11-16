import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/audio/mic_permission.dart';
import 'package:ai_interview/features/home/getting_started_card.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fakes.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  var micAllowed = false;
  var micAsked = 0;

  setUp(() {
    db = memoryDb();
    micAllowed = false;
    micAsked = 0;
  });

  tearDown(() => db.close());

  Future<void> activate(int profileId) async {
    final settings = AppSettings(
      rehearsalAcknowledged: true,
      activeProfileId: profileId,
    );
    for (final e in settings.toMap().entries) {
      await db.writeSetting(e.key, e.value);
    }
  }

  /// The card on its own, with pages to land on named by what they are.
  Future<void> pumpCard(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: GettingStartedCard()),
        ),
        GoRoute(
          path: Routes.profiles,
          builder: (_, _) => const Scaffold(body: Text('profiles page')),
        ),
        GoRoute(
          path: '/profiles/:id',
          builder: (_, _) => const Scaffold(body: Text('profile page')),
        ),
        GoRoute(
          path: Routes.jobs,
          builder: (_, _) => const Scaffold(body: Text('jobs page')),
        ),
        GoRoute(
          path: '/setup/:mode',
          builder: (_, s) => Scaffold(
            body: Text('setup page ${s.pathParameters['mode']}'),
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          micPermissionCheckProvider.overrideWithValue(() async => micAllowed),
          micPermissionRequestProvider.overrideWithValue(() async {
            micAsked++;
            micAllowed = true;
            return true;
          }),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  String progress(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('guideProgress'))).data!;

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('a new user is pointed at creating a profile and adding a CV', (
    tester,
  ) async {
    await pumpCard(tester);
    expect(find.text('Get started'), findsOneWidget);
    expect(progress(tester), '0 of 4');
    expect(find.byKey(const Key('stepAction_cv')), findsOneWidget);
    // Only the current step shows its hint and button.
    expect(find.byKey(const Key('stepAction_job')), findsNothing);
    expect(find.textContaining('invents a background'), findsOneWidget);

    await tester.tap(find.byKey(const Key('stepAction_cv')));
    await tester.pumpAndSettle();
    expect(find.text('profiles page'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('notes alone do not count as a CV', (tester) async {
    final id = await db.createProfile(name: 'Sam', targetRole: 'Engineer');
    await db.addDocument(
      profileId: id,
      title: 'Notes',
      kind: 'prep',
      sourceFormat: 'txt',
      body: 'Use STAR.',
    );
    await activate(id);
    await pumpCard(tester);
    expect(progress(tester), '0 of 4');
    await tester.tap(find.byKey(const Key('stepAction_cv')));
    await tester.pumpAndSettle();
    expect(find.text('profile page'), findsOneWidget, reason: 'their profile');
    await unmount(tester);
  });

  testWidgets('with a CV and a job, the next step is the microphone', (
    tester,
  ) async {
    await activate((await seedProfile(db)).profileId);
    await pumpCard(tester);
    expect(progress(tester), '2 of 4');
    expect(find.byKey(const Key('stepAction_cv')), findsNothing);
    expect(find.byKey(const Key('stepAction_mic')), findsOneWidget);

    await tester.tap(find.byKey(const Key('stepAction_mic')));
    await tester.pumpAndSettle();
    expect(micAsked, 1);
    expect(progress(tester), '3 of 4');
    expect(find.byKey(const Key('stepAction_practice')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the last step opens model-answer practice', (tester) async {
    await activate((await seedProfile(db)).profileId);
    micAllowed = true;
    await pumpCard(tester);
    expect(progress(tester), '3 of 4');
    await tester.tap(find.byKey(const Key('stepAction_practice')));
    await tester.pumpAndSettle();
    expect(find.text('setup page model'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the job step opens the jobs page', (tester) async {
    final id = await db.createProfile(name: 'Sam', targetRole: 'Engineer');
    await db.addDocument(
      profileId: id,
      title: 'CV',
      kind: 'cv',
      sourceFormat: 'txt',
      body: 'Built things.',
    );
    await activate(id);
    await pumpCard(tester);
    expect(progress(tester), '1 of 4');
    await tester.tap(find.byKey(const Key('stepAction_job')));
    await tester.pumpAndSettle();
    expect(find.text('jobs page'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('it goes away by itself once CV, job and a session are done', (
    tester,
  ) async {
    final seeded = await seedProfile(db);
    await db.createSession(
      profileId: seeded.profileId,
      jobDescriptionId: seeded.jobId,
      mode: 'model',
      input: 'typed',
      questionCap: 5,
    );
    await activate(seeded.profileId);
    await pumpCard(tester); // the microphone is still not allowed
    expect(find.byKey(const Key('gettingStarted')), findsNothing);
    await unmount(tester);
  });

  testWidgets('hiding it is remembered', (tester) async {
    await pumpCard(tester);
    expect(find.byKey(const Key('gettingStarted')), findsOneWidget);
    await tester.tap(find.byKey(const Key('dismissGuide')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('gettingStarted')), findsNothing);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    expect(container.read(settingsProvider).value!.guideDismissed, isTrue);
    expect(AppSettings.fromMap(await db.readSettings()).guideDismissed, isTrue);
    await unmount(tester);
  });
}
