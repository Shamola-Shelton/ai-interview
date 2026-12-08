import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/session/session_state.dart';

/// How the coach's scores moved between the first and the latest scored
/// attempt at one question.
class AttemptProgress {
  const AttemptProgress({
    required this.fromAttempt,
    required this.toAttempt,
    required this.from,
    required this.to,
    required this.dimensions,
  });

  /// Null unless at least two attempts have an overall score.
  static AttemptProgress? of(List<AttemptSummary> attempts) {
    final scored = [
      for (final a in attempts)
        if (a.score != null) a,
    ];
    if (scored.length < 2) return null;
    final first = scored.first;
    final last = scored.last;
    return AttemptProgress(
      fromAttempt: first.attemptNo,
      toAttempt: last.attemptNo,
      from: first.score!,
      to: last.score!,
      dimensions: {
        for (final d in FeedbackDimension.values)
          if (first.dimensions[d] != null && last.dimensions[d] != null)
            d: last.dimensions[d]! - first.dimensions[d]!,
      },
    );
  }

  final int fromAttempt;
  final int toAttempt;
  final double from;
  final double to;

  /// Change per dimension, only where both attempts were scored on it.
  final Map<FeedbackDimension, double> dimensions;

  double get change => to - from;
}
