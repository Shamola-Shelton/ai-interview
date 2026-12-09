import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/audio/mic_permission.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/features/home/home_screen.dart';
import 'package:ai_interview/features/live_session/live_session_screen.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/billing_fakes.dart';
import '../support/fakes.dart';
import 'live_session_view_test.dart' show FakeActions;

/// Screen-reader labels, tap-target sizes and text contrast on the screens
/// people use most, in light, dark and high contrast.
void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  Future<void> expectAccessible(WidgetTester tester) async {
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  }

  final themes = {
    'light': buildTheme(Brightness.light),
    'dark': buildTheme(Brightness.dark),
    'high contrast': buildTheme(Brightness.light, highContrast: true),
  };

  const feedback =
      'Score: 6/10 Clear but thin.\n'
      'Structure: 7/10 Good order.\n'
      'Specificity: 4/10 No numbers.\n'
      'Rewrite: I led the move to Postgres.';

  final states = {
    'your turn': const SessionViewState(
      mode: PracticeMode.coach,
      input: InputKind.mic,
      questionCap: 5,
      phase: SessionPhase.userTurn,
      question: 'Why us?',
    ),
    'feedback': const SessionViewState(
      mode: PracticeMode.coach,
      input: InputKind.typed,
      questionCap: 5,
      phase: SessionPhase.review,
      question: 'Why us?',
      answerText: 'Because of the mission.',
      output: feedback,
    ),
    'model answer': const SessionViewState(
      mode: PracticeMode.model,
      input: InputKind.mic,
      questionCap: 5,
      phase: SessionPhase.modelAnswerReady,
      question: 'Why us?',
      modelAnswer: 'I admire the product.',
      modelAnswerVisible: true,
    ),
  };

  for (final MapEntry(key: themeName, value: theme) in themes.entries) {
    for (final MapEntry(key: name, value: state) in states.entries) {
      testWidgets('live session, $name, $themeName', (tester) async {
        final semantics = tester.ensureSemantics();
        tester.view.physicalSize = const Size(800, 1800);
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              billingServiceProvider.overrideWithValue(FakeBilling()),
              entitlementProvider.overrideWith(FixedEntitlement.new),
            ],
            child: MaterialApp(
              theme: theme,
              home: LiveSessionView(state: state, actions: FakeActions()),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        await expectAccessible(tester);
        semantics.dispose();
      });
    }

    testWidgets('home, $themeName', (tester) async {
      final semantics = tester.ensureSemantics();
      final db = memoryDb();
      addTearDown(db.close);
      final seeded = await seedProfile(db);
      for (final e in AppSettings(
        rehearsalAcknowledged: true,
        activeProfileId: seeded.profileId,
      ).toMap().entries) {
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
          child: MaterialApp(theme: theme, home: const HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await expectAccessible(tester);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      semantics.dispose();
    });
  }
}
