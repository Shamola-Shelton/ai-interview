import 'package:ai_interview/app/app.dart';
import 'package:ai_interview/audio/mic_permission.dart';
import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/onboarding/onboarding_screen.dart';
import 'package:ai_interview/features/settings/privacy_screen.dart';
import 'package:ai_interview/features/splash/splash_screen.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  /// The welcome tour on its own, with the microphone request faked.
  Future<void> pumpTour(
    WidgetTester tester, {
    bool replay = false,
    bool micGranted = true,
  }) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          micPermissionRequestProvider.overrideWithValue(
            () async => micGranted,
          ),
        ],
        child: MaterialApp(home: OnboardingScreen(replay: replay)),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('tourNext')));
    await tester.pumpAndSettle();
  }

  testWidgets('first launch plays the splash, then the welcome tour', (
    tester,
  ) async {
    final db = memoryDb();
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          secretStoreProvider.overrideWithValue(MemorySecretStore()),
        ],
        child: const InterviewRehearsalApp(),
      ),
    );
    // The splash is up first, and shows the app name once it has settled in.
    expect(find.byType(SplashScreen), findsOneWidget);
    await tester.pump(SplashScreen.duration);
    expect(find.text('AI Interview'), findsOneWidget);
    await tester.pumpAndSettle();

    expect(find.byType(SplashScreen), findsNothing);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(find.text(RehearsalBanner.text), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    // Unmount before the in-memory database closes.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('the tour has five steps with the content of each', (
    tester,
  ) async {
    await pumpTour(tester);
    expect(find.text('AI Interview'), findsOneWidget);
    expect(find.byKey(const Key('tourBack')), findsNothing);

    await next(tester);
    expect(find.text('Two ways to practise'), findsOneWidget);
    for (final mode in PracticeMode.values) {
      expect(find.text(mode.title), findsOneWidget);
    }
    expect(find.byKey(const Key('tourBack')), findsOneWidget);

    await next(tester);
    expect(find.text('How it works'), findsOneWidget);
    expect(find.byKey(const Key('allowMic')), findsOneWidget);

    await next(tester);
    expect(find.text('Private by design'), findsOneWidget);
    expect(find.textContaining('What is sent to the AI'), findsOneWidget);
    expect(find.textContaining('never uploaded'), findsOneWidget);
    expect(find.textContaining('API key'), findsNothing);

    await next(tester);
    expect(find.text("You're ready"), findsOneWidget);
    expect(find.byKey(const Key('skipTour')), findsNothing);

    await tester.tap(find.byKey(const Key('tourBack')));
    await tester.pumpAndSettle();
    expect(find.text('Private by design'), findsOneWidget);
  });

  testWidgets('skip goes to the last step; get started needs the notice', (
    tester,
  ) async {
    await pumpTour(tester);
    await tester.tap(find.byKey(const Key('skipTour')));
    await tester.pumpAndSettle();
    expect(find.text("You're ready"), findsOneWidget);

    final button = find.widgetWithText(FilledButton, 'Get started');
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
  });

  testWidgets('the microphone step reports the answer', (tester) async {
    await pumpTour(tester);
    await next(tester);
    await next(tester);
    expect(find.textContaining('Allow the microphone'), findsOneWidget);
    await tester.tap(find.byKey(const Key('allowMic')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Microphone allowed'), findsOneWidget);
    expect(find.byKey(const Key('allowMic')), findsNothing);
  });

  testWidgets('a refused microphone offers typing and a second try', (
    tester,
  ) async {
    await pumpTour(tester, micGranted: false);
    await next(tester);
    await next(tester);
    await tester.tap(find.byKey(const Key('allowMic')));
    await tester.pumpAndSettle();
    expect(find.textContaining('You can still type'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('replaying the tour needs no notice and ends with Done', (
    tester,
  ) async {
    await pumpTour(tester, replay: true);
    await tester.tap(find.byKey(const Key('skipTour')));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
    final done = find.widgetWithText(FilledButton, 'Done');
    expect(done, findsOneWidget);
    expect(tester.widget<FilledButton>(done).onPressed, isNotNull);
  });

  testWidgets('privacy screen names the speech engine and audio policy', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PrivacyScreen()));
    expect(find.textContaining('sherpa-onnx'), findsWidgets);
    expect(
      find.textContaining('never uploaded and never saved'),
      findsOneWidget,
    );
    expect(find.text(RehearsalBanner.text), findsOneWidget);
  });

  testWidgets('rehearsal banner renders in dark mode', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: const Scaffold(body: RehearsalBanner()),
      ),
    );
    expect(find.text(RehearsalBanner.text), findsOneWidget);
  });
}
