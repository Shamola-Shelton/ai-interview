import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/session/attempt_progress.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/speech_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final m = SpeechMetrics.analyze('a b', Duration.zero);

  AttemptSummary at(
    int n,
    double? score, [
    Map<FeedbackDimension, double> dims = const {},
  ]) => AttemptSummary(n, m, score: score, dimensions: dims);

  test('needs two scored attempts', () {
    expect(AttemptProgress.of(const []), isNull);
    expect(AttemptProgress.of([at(1, 6)]), isNull);
    expect(AttemptProgress.of([at(1, 6), at(2, null)]), isNull);
  });

  test('compares the first and the latest scored attempt', () {
    final p = AttemptProgress.of([at(1, 4), at(2, null), at(3, 6), at(4, 8)])!;
    expect((p.fromAttempt, p.toAttempt), (1, 4));
    expect((p.from, p.to, p.change), (4, 8, 4));
  });

  test('dimensions only count where both attempts were scored', () {
    final p = AttemptProgress.of([
      at(1, 5, {FeedbackDimension.structure: 4, FeedbackDimension.delivery: 6}),
      at(2, 6, {
        FeedbackDimension.structure: 7,
        FeedbackDimension.relevance: 8,
      }),
    ])!;
    expect(p.dimensions, {FeedbackDimension.structure: 3});
  });

  test('a drop is negative', () {
    expect(AttemptProgress.of([at(1, 8), at(2, 6)])!.change, -2);
  });
}
