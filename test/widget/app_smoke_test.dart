import 'package:ai_interview/app/app.dart';
import 'package:ai_interview/audio/mic_permission.dart';
import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/home/home_screen.dart';
import 'package:ai_interview/features/live_session/live_session_screen.dart';
import 'package:ai_interview/features/onboarding/onboarding_screen.dart';
import 'package:ai_interview/features/settings/privacy_screen.dart';
import 'package:ai_interview/features/splash/splash_screen.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/billing_fakes.dart';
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
    // The rehearsal notice alone is not enough: sending text to the AI
    // needs its own, explicit agreement.
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.tap(find.byKey(const Key('aiConsentCheckbox')));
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
    await tester.pumpWidget(
      ProviderScope(
        overrides: [secretStoreProvider.overrideWithValue(MemorySecretStore())],
        child: const MaterialApp(home: PrivacyScreen()),
      ),
    );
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

  testWidgets('home screen renders 4 bottom tabs and switches cleanly', (
    tester,
  ) async {
    final db = memoryDb();
    addTearDown(db.close);
    final seeded = await seedProfile(db);
    final settings = AppSettings(
      rehearsalAcknowledged: true,
      activeProfileId: seeded.profileId,
    );
    for (final e in settings.toMap().entries) {
      await db.writeSetting(e.key, e.value);
    }

    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          micPermissionCheckProvider.overrideWithValue(() async => true),
          billingServiceProvider.overrideWithValue(FakeBilling()),
          entitlementProvider.overrideWith(FixedEntitlement.new),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('tab_coach')), findsOneWidget);
    expect(find.byKey(const Key('tab_model')), findsOneWidget);
    expect(find.byKey(const Key('tab_prep')), findsOneWidget);
    expect(find.byKey(const Key('tab_history')), findsOneWidget);

    // Tab 0: Coach
    expect(find.byKey(const Key('launchpad_coach')), findsOneWidget);
    expect(find.byKey(const Key('startSession_coach')), findsOneWidget);

    // Tab 1: Model Answers
    await tester.tap(find.byKey(const Key('tab_model')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('launchpad_model')), findsOneWidget);
    expect(find.byKey(const Key('startSession_model')), findsOneWidget);

    // Tab 2: Prep
    await tester.tap(find.byKey(const Key('tab_prep')));
    await tester.pumpAndSettle();
    expect(find.text('CV & preparation notes'), findsOneWidget);
    expect(find.text('Target job descriptions'), findsOneWidget);
    expect(find.text('Saved answers cheat sheet'), findsOneWidget);

    // Tab 3: History
    await tester.tap(find.byKey(const Key('tab_history')));
    await tester.pumpAndSettle();
    expect(find.text('No practice sessions yet.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('narrow 320x568 screen at 1.25x text scale has no overflows', (
    tester,
  ) async {
    final db = memoryDb();
    addTearDown(db.close);
    final seeded = await seedProfile(db);
    await db.addSavedAnswer(
      profileId: seeded.profileId,
      jobDescriptionId: seeded.jobId,
      question: 'Tell me about a challenging migration.',
      answer: 'I led the Postgres migration across 4 services with zero downtime.',
    );
    await db.createSession(
      profileId: seeded.profileId,
      jobDescriptionId: seeded.jobId,
      mode: 'model',
      input: 'mic',
      questionCap: 10,
    );
    final settings = AppSettings(
      rehearsalAcknowledged: true,
      activeProfileId: seeded.profileId,
    );
    for (final e in settings.toMap().entries) {
      await db.writeSetting(e.key, e.value);
    }

    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    Widget scaled(Widget child) => MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(1.25)),
      child: child,
    );

    // 1. HomeScreen across all 4 tabs
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          micPermissionCheckProvider.overrideWithValue(() async => true),
          billingServiceProvider.overrideWithValue(FakeBilling()),
          entitlementProvider.overrideWith(FixedEntitlement.new),
        ],
        child: MaterialApp(home: scaled(const HomeScreen())),
      ),
    );
    await tester.pumpAndSettle();
    for (final key in const ['tab_model', 'tab_prep', 'tab_history', 'tab_coach']) {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    // 2. OnboardingScreen across all 5 steps
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          micPermissionRequestProvider.overrideWithValue(() async => true),
        ],
        child: MaterialApp(home: scaled(const OnboardingScreen())),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < OnboardingScreen.steps - 1; i++) {
      await tester.tap(find.byKey(const Key('tourNext')));
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();

    // 3. LiveSessionView (normal + full screen)
    final actions = _NoopSessionActions();
    await tester.pumpWidget(
      MaterialApp(
        home: scaled(
          LiveSessionView(
            state: const SessionViewState(
              mode: PracticeMode.model,
              input: InputKind.mic,
              questionCap: 15,
              phase: SessionPhase.modelAnswerReady,
              question: 'Why do you want to work here?',
              modelAnswer: 'I admire the engineering craft and product impact.',
              modelAnswerVisible: true,
              freeSecondsLeft: 45,
            ),
            actions: actions,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('fullScreenButton')));
    await tester.pump();
    expect(find.byKey(const Key('fullScreenView')), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: scaled(
          LiveSessionView(
            state: const SessionViewState(
              mode: PracticeMode.model,
              input: InputKind.mic,
              questionCap: 15,
              phase: SessionPhase.listening,
              livePartial: 'Tell me about a time you solved a hard scaling bug',
            ),
            actions: actions,
            initialFullScreen: true,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('fullScreenView')), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}

class _NoopSessionActions implements SessionActions {
  @override
  Future<void> submitTypedQuestion(String text) async {}
  @override
  Future<void> treatAsQuestion([String? text]) async {}
  @override
  void toggleModelAnswer() {}
  @override
  Future<void> refineModelAnswer(AnswerRefinement refinement) async {}
  @override
  Future<void> saveModelAnswer() async {}
  @override
  void setResponseStyle(ResponseStyle style) {}
  @override
  Future<void> finishAnswer() async {}
  @override
  Future<void> submitTypedAnswer(String text) async {}
  @override
  Future<void> correctAnswer(String text) async {}
  @override
  Future<void> retry() async {}
  @override
  Future<void> retryLlm() async {}
  @override
  Future<void> nextQuestion() async {}
  @override
  Future<void> finishSessionReview() async {}
  @override
  Future<void> restartListening() async {}
  @override
  void dismissNotice() {}
  @override
  Future<void> end() async {}
  @override
  void setForeground({required bool foreground}) {}
  @override
  Future<void> paywallClosed({required bool premium}) async {}
}
