/// Makes raw recognizer output readable. The streaming models emit ALL-CAPS
/// text without punctuation.
abstract final class TranscriptFormatter {
  /// "TELL ME ABOUT YOURSELF" -> "Tell me about yourself".
  static String format(String raw) {
    final collapsed = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.isEmpty) return '';
    // Only re-case text that came out in capitals; leave mixed case alone.
    final letters = collapsed.replaceAll(RegExp('[^A-Za-z]'), '');
    var text = letters == letters.toUpperCase()
        ? collapsed.toLowerCase()
        : collapsed;
    text = text.replaceAllMapped(RegExp(r"\bi\b(?=[' ]|$)"), (_) => 'I');
    if (!RegExp('[A-Za-z0-9]').hasMatch(text)) return '';
    return text[0].toUpperCase() + text.substring(1);
  }

  /// Display form of a detected question: ends with a question mark.
  static String asQuestion(String text) {
    final t = text.trim();
    if (t.isEmpty || t.endsWith('?')) return t;
    return '${t.replaceAll(RegExp(r'[.!,]+$'), '')}?';
  }
}
