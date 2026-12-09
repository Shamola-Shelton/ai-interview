/// When the keyword rules find no question in what the interviewer said,
/// but it was long enough to be one and the interviewer then went quiet, the
/// engine asks the LLM a yes/no question once. This class decides when.
/// Pure: times come from the pipeline's clock.
class QuestionFallback {
  QuestionFallback({
    this.minWords = 5,
    this.quietFor = const Duration(milliseconds: 2500),
  });

  /// Shorter lines ("Okay, great.") are never checked.
  final int minWords;

  /// Silence after the line before it is checked; if the interviewer keeps
  /// talking, the rules get another look at the longer text first.
  final Duration quietFor;

  ({String text, Duration end})? _pending;

  /// An interviewer line in which the rules found no question.
  void missed(String text, Duration end) {
    final words = text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    _pending = words.length >= minWords ? (text: text.trim(), end: end) : null;
  }

  /// A question was found or the listening window changed.
  void clear() => _pending = null;

  /// The text to check, once, when the interviewer has been quiet long
  /// enough; null otherwise.
  String? due({required Duration now, required bool inSpeech}) {
    final p = _pending;
    if (p == null || inSpeech || now - p.end < quietFor) return null;
    _pending = null;
    return p.text;
  }
}
