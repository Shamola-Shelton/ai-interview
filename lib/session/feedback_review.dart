import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/llm/grounding.dart';
import 'package:ai_interview/session/session_state.dart';

/// What the session keeps from the coach's feedback on one attempt.
class FeedbackReview {
  const new({required this.attempts, required this.warnings});

  /// Reads [feedback] on attempt [attemptNo]: scores that attempt in
  /// [attempts], and, when [grounded], warns about figures in the rewrite
  /// that are in neither the user's [materials], the question nor the answer.
  factory FeedbackReview.read(
    CoachFeedback feedback, {
    required List<AttemptSummary> attempts,
    required int attemptNo,
    required bool grounded,
    required String materials,
    required String question,
    required String answer,
  }) {
    final scored = [...attempts];
    if (scored.isNotEmpty && scored.last.attemptNo == attemptNo) {
      scored[scored.length - 1] = scored.last.scored(feedback.overall, {
        for (final e in feedback.dimensions.entries) e.key: e.value.score,
      });
    }
    final rewrite = feedback.rewrite;
    final unsupported = grounded && rewrite != null
        ? Grounding.unsupported(
            rewrite,
            known: '$materials\n$question\n$answer',
          )
        : const <String>[];
    return FeedbackReview(
      attempts: scored,
      warnings: [for (final u in unsupported) unsupportedWarning(u)],
    );
  }

  final List<AttemptSummary> attempts;
  final List<String> warnings;

  static String unsupportedWarning(String figure) =>
      '"$figure" in the suggested rewrite is not in your CV or your answer. '
      'Only say it if it is true.';
}
