import 'package:ai_interview/features/history/session_detail_screen.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = memoryDb());
  tearDown(() => db.close());

  Future<void> openWithFeedback(WidgetTester tester, String feedback) async {
    final profileId = await db.createProfile(name: 'Sam');
    final sessionId = await db.createSession(
      profileId: profileId,
      jobDescriptionId: null,
      mode: 'coach',
      input: 'typed',
      questionCap: 5,
    );
    final questionId = await db.addQuestion(
      sessionId: sessionId,
      body: 'Describe a project',
      source: 'typed',
    );
    await db.addAttempt(
      questionId: questionId,
      attemptNo: 1,
      transcript: 'We moved the ledger to Postgres.',
      feedback: feedback,
    );
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(home: SessionDetailScreen(sessionId: sessionId)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Describe a project'));
    await tester.pumpAndSettle();
    // Drift streams must be gone before the database closes.
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('saved structured feedback is shown as cards', (tester) async {
    await openWithFeedback(
      tester,
      'Score: 7/10 Clear.\n'
      'Structure: 6/10 Result missing.\n'
      'Quote: "moved the ledger to Postgres" -> owns it\n'
      'Quote: "we saved millions" -> invented\n'
      'Rewrite: We moved the ledger to Postgres.',
    );
    expect(find.byKey(const Key('feedbackDimensions')), findsOneWidget);
    expect(find.text('“moved the ledger to Postgres”'), findsOneWidget);
    expect(find.textContaining('we saved millions'), findsNothing);
    expect(find.byKey(const Key('feedbackRewrite')), findsOneWidget);
  });

  testWidgets('older plain feedback is still shown as text', (tester) async {
    await openWithFeedback(tester, 'Score: 6/10\n- Clear opening.');
    expect(find.byKey(const Key('feedbackDimensions')), findsNothing);
    expect(find.textContaining('Clear opening.'), findsOneWidget);
  });
}
