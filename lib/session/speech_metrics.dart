/// On-device measurements of a spoken (or typed) answer. These are computed
/// locally and passed to the LLM as facts, so feedback on pace and filler
/// words is grounded in numbers rather than guesses.
class SpeechMetrics {
  const new({
    required this.wordCount,
    required this.duration,
    required this.fillers,
  });

  factory analyze(String transcript, Duration duration) {
    final words = countWords(transcript);
    return SpeechMetrics(
      wordCount: words,
      duration: duration,
      fillers: countFillers(transcript),
    );
  }

  final int wordCount;

  /// Zero when unknown (typed answers).
  final Duration duration;

  /// Filler phrase → count.
  final Map<String, int> fillers;

  int get fillerCount => fillers.values.fold(0, (a, b) => a + b);

  /// Words per minute, or null when duration is unknown or too short.
  int? get wordsPerMinute {
    if (duration.inMilliseconds < 3000 || wordCount == 0) return null;
    return (wordCount / (duration.inMilliseconds / 60000)).round();
  }

  String describe() {
    final parts = <String>['$wordCount words'];
    if (duration > Duration.zero) {
      parts.add('${(duration.inMilliseconds / 1000).toStringAsFixed(0)} s');
    }
    final wpm = wordsPerMinute;
    if (wpm != null) parts.add('$wpm words/min');
    if (fillers.isEmpty) {
      parts.add('no filler words detected');
    } else {
      final list = fillers.entries.map((e) => '"${e.key}" ×${e.value}');
      parts.add('filler words: ${list.join(', ')}');
    }
    return parts.join('; ');
  }

  static int countWords(String text) =>
      RegExp("[A-Za-z0-9']+").allMatches(text).length;

  static final _fillerPatterns = <String, RegExp>{
    'um': RegExp(r'\b(?:um+|umm+|uhm+|erm+)\b', caseSensitive: false),
    'uh': RegExp(r'\b(?:uh+|er|ah+)\b', caseSensitive: false),
    'you know': RegExp(
      r'\byou know\b(?!\s+(?:what|how|that|why|when|where|who|if)\b)',
      caseSensitive: false,
    ),
    'I mean': RegExp(
      r'\bi mean\b(?=[,.]|\s+(?:like|um|uh)\b)',
      caseSensitive: false,
    ),
    'basically': RegExp(r'\bbasically\b', caseSensitive: false),
    'actually': RegExp(r'\bactually\b', caseSensitive: false),
    'literally': RegExp(r'\bliterally\b', caseSensitive: false),
    'sort of': RegExp(r'\bsort of\b', caseSensitive: false),
    'kind of': RegExp(r'\bkind of\b', caseSensitive: false),
    // "like" only when set off by commas or before another filler, so
    // "I'd like to" and "things like X" are not counted.
    'like': RegExp(
      r'(?:,\s*like\b|\blike\s*,|\blike\s+(?:um|uh)\b)',
      caseSensitive: false,
    ),
  };

  static Map<String, int> countFillers(String text) {
    final result = <String, int>{};
    for (final e in _fillerPatterns.entries) {
      final n = e.value.allMatches(text).length;
      if (n > 0) result[e.key] = n;
    }
    return result;
  }
}
