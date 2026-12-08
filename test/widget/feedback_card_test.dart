import 'package:ai_interview/features/live_session/live_session_screen.dart';
import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/speech_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'live_session_view_test.dart' show FakeActions, base;

const spoken =
    'So um we moved the ledger to Postgres and I think it went well. '
    'It was a big project.';

const reply = '''
Score: 7/10 Clear, but the result comes late.
Structure: 6/10 Result is missing.
Specificity: 8/10 Named the Postgres migration.
Relevance: 7/10 Fits the payments role.
Delivery: 5/10 Four fillers.
Quote: "we moved the ledger to Postgres" -> owns the project
Quote: "we crushed every deadline" -> never said this
Missing: The latency drop from 480ms to 120ms.
Rewrite: We moved the ledger to Postgres and cut p99 latency to 120ms.
Next: End on the result.
''';

void main() {
  Future<void> pumpCard(
    WidgetTester tester, {
    String output = reply,
    List<String> warnings = const [],
    List<AttemptSummary> attempts = const [],
    PracticeMode mode = PracticeMode.coach,
  }) async {
    tester.view.physicalSize = const Size(800, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: LiveSessionView(
          state: base(mode: mode).copyWith(
            phase: SessionPhase.review,
            question: 'Describe a project',
            answerText: spoken,
            output: output,
            feedbackWarnings: warnings,
            attempts: attempts,
            attemptNo: attempts.length,
          ),
          actions: FakeActions(),
        ),
      ),
    );
  }

  testWidgets('structured feedback shows scores, quotes, gaps and a rewrite', (
    tester,
  ) async {
    await pumpCard(tester);
    expect(find.byKey(const Key('outputCard')), findsOneWidget);
    expect(find.text('7 / 10'), findsWidgets);
    for (final d in FeedbackDimension.values) {
      expect(find.byKey(Key('dimension_${d.name}')), findsOneWidget);
    }
    expect(find.text('Result is missing.'), findsOneWidget);
    expect(find.byKey(const Key('feedbackMissing')), findsOneWidget);
    expect(find.textContaining('latency drop'), findsOneWidget);
    expect(find.byKey(const Key('feedbackRewrite')), findsOneWidget);
    expect(find.byKey(const Key('feedbackNext')), findsOneWidget);
  });

  testWidgets('only quotes that the user really said are shown', (
    tester,
  ) async {
    await pumpCard(tester);
    expect(find.text('“we moved the ledger to Postgres”'), findsOneWidget);
    expect(find.textContaining('we crushed every deadline'), findsNothing);
    expect(find.textContaining('never said this'), findsNothing);
  });

  testWidgets('the rewrite can be copied', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpCard(tester);
    await tester.ensureVisible(find.byKey(const Key('copyRewrite')));
    await tester.tap(find.byKey(const Key('copyRewrite')));
    await tester.pump();
    expect(copied, startsWith('We moved the ledger to Postgres'));
    expect(find.text('Rewrite copied'), findsOneWidget);
  });

  testWidgets('a figure warning sits under the rewrite', (tester) async {
    await pumpCard(
      tester,
      warnings: ['"120ms" in the suggested rewrite is not in your CV.'],
    );
    expect(find.byKey(const Key('feedbackWarning')), findsOneWidget);
    expect(find.textContaining('not in your CV'), findsOneWidget);
  });

  testWidgets('no warning shows when there is none', (tester) async {
    await pumpCard(tester);
    expect(find.byKey(const Key('feedbackWarning')), findsNothing);
  });

  testWidgets('feedback that ignores the format still shows as text', (
    tester,
  ) async {
    await pumpCard(
      tester,
      output: 'Score: 6/10\n- What worked: clear opening\n- Add a number.',
    );
    expect(find.byKey(const Key('outputCard')), findsOneWidget);
    expect(find.text('6 / 10'), findsOneWidget);
    expect(find.textContaining('What worked: clear opening'), findsOneWidget);
    expect(find.byKey(const Key('feedbackDimensions')), findsNothing);
  });

  testWidgets('a half-streamed reply shows what has arrived', (tester) async {
    await pumpCard(
      tester,
      output: 'Score: 7/10 Clear.\nStructure: 6/10 Result miss',
    );
    expect(find.byKey(const Key('dimension_structure')), findsOneWidget);
    expect(find.byKey(const Key('dimension_delivery')), findsNothing);
    expect(find.byKey(const Key('feedbackRewrite')), findsNothing);
  });

  group('attempt progress', () {
    final metrics = SpeechMetrics.analyze('a b c', const Duration(seconds: 3));

    testWidgets('two scored attempts show the change and which dimensions', (
      tester,
    ) async {
      await pumpCard(
        tester,
        attempts: [
          AttemptSummary(
            1,
            metrics,
            score: 5,
            dimensions: const {
              FeedbackDimension.structure: 4,
              FeedbackDimension.delivery: 6,
            },
          ),
          AttemptSummary(
            2,
            metrics,
            score: 7.5,
            dimensions: const {
              FeedbackDimension.structure: 7,
              FeedbackDimension.delivery: 5,
            },
          ),
        ],
      );
      expect(find.byKey(const Key('attemptProgress')), findsOneWidget);
      expect(find.textContaining('5 → 7.5 (+2.5)'), findsOneWidget);
      expect(find.text('Structure +3'), findsOneWidget);
      expect(find.text('Delivery −1'), findsOneWidget);
      expect(find.textContaining('#1: 5/10'), findsOneWidget);
      expect(find.textContaining('#2: 7.5/10'), findsOneWidget);
    });

    testWidgets('unscored attempts show no progress', (tester) async {
      await pumpCard(
        tester,
        attempts: [AttemptSummary(1, metrics), AttemptSummary(2, metrics)],
      );
      expect(find.byKey(const Key('attemptProgress')), findsNothing);
      expect(find.textContaining('#1: 3 words'), findsOneWidget);
    });
  });
}
