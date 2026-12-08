/// Scores one Mode 1 feedback reply with simple, explainable checks, so a
/// change to the coaching prompt or model can be measured. Pure Dart.
library;

import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/llm/grounding.dart';

class FeedbackScore {
  const FeedbackScore({
    required this.followsFormat,
    required this.quotes,
    required this.verifiedQuotes,
    required this.ungroundedInRewrite,
    required this.overall,
    required this.dimensionsDiffer,
  });

  /// Every line the app shows was present: overall and four dimension scores,
  /// at least one quote, a rewrite and a next step.
  final bool followsFormat;

  final int quotes;

  /// Quotes that really appear in what the user said.
  final int verifiedQuotes;

  /// Figures in the rewrite that are not in the user's materials or answer.
  final List<String> ungroundedInRewrite;

  final double? overall;

  /// The four dimension scores are not all the same number, a sign the model
  /// looked at each one instead of repeating a single grade.
  final bool dimensionsDiffer;

  /// Share of quotes that are real; 1 when there are none to check.
  double get quoteAccuracy => quotes == 0 ? 1 : verifiedQuotes / quotes;

  bool get rewriteGrounded => ungroundedInRewrite.isEmpty;
}

class FeedbackScorer {
  const FeedbackScorer();

  /// [answer] is what the user said. [known] is everything the rewrite may
  /// repeat figures from: the CV and notes, the job description, the question
  /// and the answer.
  FeedbackScore score({
    required String reply,
    required String answer,
    required String known,
  }) {
    final f = CoachFeedback.parse(reply);
    final check = f.checkQuotes(answer);
    final values = f.dimensions.values.map((d) => d.score).toSet();
    return FeedbackScore(
      followsFormat:
          f.overall != null &&
          f.dimensions.length == FeedbackDimension.values.length &&
          f.quotes.isNotEmpty &&
          f.rewrite != null &&
          f.next != null,
      quotes: f.quotes.length,
      verifiedQuotes: check.verified.length,
      ungroundedInRewrite: f.rewrite == null
          ? const []
          : Grounding.unsupported(f.rewrite!, known: known),
      overall: f.overall,
      dimensionsDiffer: values.length > 1,
    );
  }
}

/// How good the answer being coached really is, set by the evaluation case.
enum AnswerQuality { weak, strong }

/// Whether the overall scores separate weak answers from strong ones: every
/// strong answer must score higher than every weak answer, on average at
/// least [margin] points higher. Cases without a score are ignored.
bool separatesQuality(
  List<({AnswerQuality quality, double? overall})> results, {
  double margin = 2,
}) {
  double? mean(AnswerQuality q) {
    final s = [
      for (final r in results)
        if (r.quality == q && r.overall != null) r.overall!,
    ];
    return s.isEmpty ? null : s.reduce((a, b) => a + b) / s.length;
  }

  final weak = mean(AnswerQuality.weak);
  final strong = mean(AnswerQuality.strong);
  if (weak == null || strong == null) return false;
  return strong - weak >= margin;
}
