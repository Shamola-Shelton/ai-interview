/// The words of the user's answer as they arrive from the transcriber, with
/// when the first started and the last ended (for words per minute).
class AnswerCapture {
  final _parts = <String>[];
  Duration? _firstStart;
  Duration? _lastEnd;

  void clear() {
    _parts.clear();
    _firstStart = null;
    _lastEnd = null;
  }

  void add(String text, {required Duration start, required Duration end}) {
    _parts.add(text);
    _firstStart ??= start;
    _lastEnd = end;
  }

  /// Everything said so far, joined with spaces.
  String get text => _parts.join(' ');

  /// First word to last word; zero before anything was said.
  Duration get duration {
    final first = _firstStart ?? Duration.zero;
    final last = _lastEnd ?? first;
    return last - first;
  }
}
