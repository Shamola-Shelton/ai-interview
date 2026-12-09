import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/audio/mic_permission.dart';
import 'package:ai_interview/features/onboarding/onboarding_screen.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fakes.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('a new user can answer a first question straight from the tour', (
    tester,
  ) async {
    final db = memoryDb();
    addTearDown(db.close);
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    SessionConfig? started;
    final router = GoRouter(
      initialLocation: Routes.onboarding,
      routes: [
        GoRoute(
          path: Routes.onboarding,
          builder: (_, _) => const OnboardingScreen(),
        ),
        GoRoute(
          path: Routes.home,
          builder: (_, _) => const Scaffold(body: Text('home')),
        ),
        GoRoute(
          path: Routes.liveSession,
          builder: (_, s) {
            started = s.extra! as SessionConfig;
            return const Scaffold(body: Text('live'));
          },
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          databaseProvider.overrideWithValue(db),
          micPermissionRequestProvider.overrideWithValue(() async => false),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('skipTour')));
    await tester.pumpAndSettle();

    final button = find.byKey(const Key('tryFirstQuestion'));
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pump();
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
    await tester.ensureVisible(find.byKey(const Key('aiConsentCheckbox')));
    await tester.tap(find.byKey(const Key('aiConsentCheckbox')));
    await tester.pump();
    await tester.ensureVisible(button);
    await tester.tap(button);
    // The database works on real time; let it run between frames.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('live'), findsOneWidget);
    expect(started!.mode, PracticeMode.coach);
    expect(started!.input, InputKind.typed);
    expect(started!.firstQuestion, OnboardingScreen.firstQuestion);
    await tester.runAsync(() async {
      final settings = AppSettings.fromMap(await db.readSettings());
      expect(settings.rehearsalAcknowledged, isTrue);
      expect(settings.aiConsent, isTrue);
      expect(settings.activeProfileId, started!.profileId);
      expect(await db.getProfile(started!.profileId), isNotNull);
    });

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
