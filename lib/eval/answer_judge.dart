import 'package:ai_interview/llm/llm_client.dart';

/// A second model's opinion of a model answer, for the things rules cannot
/// check: does it answer the question that was asked, and does it sound like
/// a person speaking. Used by `tool/eval_answers.dart --judge`, never in the
/// app.
class AnswerJudgement {
  const new({required this.relevance, required this.natural, this.note = ''});

  /// 1-5: does the answer address the question that was asked.
  final int relevance;

  /// 1-5: does it sound like a candidate speaking, not a written essay.
  final int natural;

  /// One line on the main weakness, if any.
  final String note;

  /// A 4 or 5 counts as a pass.
  bool get relevant => relevance >= 4;
  bool get soundsNatural => natural >= 4;

  /// Reads the judge's reply; null when it ignored the format.
  static AnswerJudgement? parse(String reply) {
    int? score(String label) {
      final m = RegExp(
        '^\\s*$label\\s*:\\s*([1-5])\\b',
        caseSensitive: false,
        multiLine: true,
      ).firstMatch(reply);
      return m == null ? null : int.parse(m.group(1)!);
    }

    final relevance = score('relevance');
    final natural = score('natural(?:ness)?');
    if (relevance == null || natural == null) return null;
    final note = RegExp(
      r'^\s*note\s*:\s*(.+)$',
      caseSensitive: false,
      multiLine: true,
    ).firstMatch(reply)?.group(1)?.trim();
    return AnswerJudgement(
      relevance: relevance,
      natural: natural,
      note: note ?? '',
    );
  }
}

class AnswerJudge {
  const new();

  static const _rubric = '''
You grade answers a job candidate will say aloud in an interview. You see the
question and the answer only. Be strict and consistent.

Relevance (1-5): 5 answers exactly what was asked, early; 3 partly answers or
answers a nearby question; 1 ignores the question.
Natural (1-5): 5 sounds like a confident person talking (short sentences,
plain words, no headings or lists); 3 sounds read from a page; 1 is an essay,
a list, or full of buzzwords.

Reply with exactly three lines and nothing else:
Relevance: <1-5>
Natural: <1-5>
Note: <the main weakness in under 15 words, or "none">''';

  /// The request asking the judge about one answer. The rubric is the cached
  /// prefix, so it is sent once per run on providers that cache.
  LlmRequest request({required String question, required String answer}) =>
      LlmRequest(
        cachedPrefix: _rubric,
        userTurn: 'Question: $question\n\nAnswer:\n$answer',
        maxOutputTokens: 60,
        tier: LlmTier.quality,
      );
}
