// Regression tests for the pieces split out of the session engine: the LLM
// runner and reading the coach's feedback.
import 'dart:async';

import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/session/feedback_review.dart';
import 'package:ai_interview/session/llm_runner.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/speech_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

/// Streams whatever the test adds to [next].
class _ControlledLlm implements LlmClient {
  final controllers = <StreamController<String>>[];

  StreamController<String> get last => controllers.last;

  @override
  Stream<String> stream(LlmRequest request) {
    final c = StreamController<String>();
    controllers.add(c);
    return c.stream;
  }
}

const _request = LlmRequest(
  cachedPrefix: 'p',
  userTurn: 'u',
  maxOutputTokens: 100,
);

void main() {
  group('LlmRunner', () {
    test('streams deltas and reports success', () async {
      final llm = _ControlledLlm();
      final runner = LlmRunner(llm);
      final got = <String>[];
      final result = runner.run(_request, got.add, onError: (_) => fail('no'));
      await pumpEventQueue();
      expect(runner.busy, isTrue);
      llm.last
        ..add('Hello ')
        ..add('there');
      await llm.last.close();
      expect(await result, isTrue);
      expect(got.join(), 'Hello there');
      expect(runner.busy, isFalse);
    });

    test('reports an error once and returns false', () async {
      final llm = _ControlledLlm();
      final runner = LlmRunner(llm);
      final errors = <Object>[];
      final result = runner.run(_request, (_) {}, onError: errors.add);
      await pumpEventQueue();
      llm.last.addError(const LlmException(LlmErrorKind.server, 'down'));
      expect(await result, isFalse);
      expect(errors, hasLength(1));
    });

    test('a new request cancels the one before, which returns null', () async {
      final llm = _ControlledLlm();
      final runner = LlmRunner(llm);
      final first = <String>[];
      final firstResult = runner.run(_request, first.add, onError: (_) {});
      await pumpEventQueue();
      final second = <String>[];
      final secondResult = runner.run(_request, second.add, onError: (_) {});
      expect(await firstResult, isNull);
      await pumpEventQueue();
      llm.last.add('new');
      await llm.last.close();
      expect(await secondResult, isTrue);
      expect(first, isEmpty);
      expect(second, ['new']);
    });

    test('cancel stops the request and nothing arrives after it', () async {
      final llm = _ControlledLlm();
      final runner = LlmRunner(llm);
      final got = <String>[];
      final result = runner.run(_request, got.add, onError: (_) {});
      await pumpEventQueue();
      await runner.cancel();
      expect(await result, isNull);
      expect(llm.last.hasListener, isFalse);
      expect(got, isEmpty);
    });
  });

  group('FeedbackReview', () {
    const metrics = SpeechMetrics(
      wordCount: 40,
      duration: Duration(seconds: 20),
      fillers: {'um': 1},
    );
    final feedback = CoachFeedback.parse('''
Score: 7/10 Clear.
Structure: 6/10 Fine.
Specificity: 8/10 Good.
Relevance: 7/10 Fits.
Delivery: 5/10 Fast.
Rewrite: "We cut latency by 75% and costs by 30%."
''');

    FeedbackReview read({
      int attemptNo = 2,
      bool grounded = true,
      String materials = 'Cut latency by 75%.',
    }) => FeedbackReview.read(
      feedback,
      attempts: const [AttemptSummary(1, metrics), AttemptSummary(2, metrics)],
      attemptNo: attemptNo,
      grounded: grounded,
      materials: materials,
      question: 'Tell me about a project.',
      answer: 'We made it faster.',
    );

    test('scores the current attempt only', () {
      final review = read();
      expect(review.attempts.first.score, isNull);
      expect(review.attempts.last.score, 7);
      expect(review.attempts.last.dimensions[FeedbackDimension.specificity], 8);
    });

    test('leaves attempts alone when the feedback is for another one', () {
      final review = read(attemptNo: 3);
      expect(review.attempts.map((a) => a.score), [null, null]);
    });

    test('warns about figures in the rewrite that the user never gave', () {
      final review = read();
      expect(review.warnings, hasLength(1));
      expect(review.warnings.single, contains('30%'));
      expect(review.warnings.single, isNot(contains('75%')));
    });

    test('does not check figures in creative mode', () {
      expect(read(grounded: false).warnings, isEmpty);
    });
  });
}
