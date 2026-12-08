/// Mode 1 feedback, read from the model's labelled lines. Pure Dart.
///
/// The model writes plain text, one labelled item per line (see
/// `PromptBuilder.coachFeedback`), so the answer can still stream onto the
/// screen word by word. This reads whatever has arrived so far, including a
/// half-finished reply, and never throws. When the model ignores the format,
/// [CoachFeedback.isStructured] is false and the screen shows the plain text.
library;

enum FeedbackDimension {
  structure('Structure'),
  specificity('Specificity'),
  relevance('Relevance'),
  delivery('Delivery');

  FeedbackDimension(this.label);
  final String label;
}

/// A 0-10 score with the model's one-line reason.
class DimensionScore {
  const DimensionScore(this.score, this.note);
  final double score;
  final String note;
}

/// A phrase the model says the user said, with what it did for the answer.
class FeedbackQuote {
  const FeedbackQuote(this.text, this.note);
  final String text;
  final String note;
}

class CoachFeedback {
  const CoachFeedback({
    this.overall,
    this.summary = '',
    this.dimensions = const {},
    this.quotes = const [],
    this.missing = const [],
    this.rewrite,
    this.next,
    this.change,
  });

  /// Reads [text], which may be unfinished.
  factory parse(String text) {
    final sections = <({String label, StringBuffer body})>[];
    for (final line in text.split('\n')) {
      final m = _label.firstMatch(line);
      if (m != null) {
        sections.add((
          label: m.group(1)!.toLowerCase(),
          body: StringBuffer(m.group(2)!.trim()),
        ));
      } else if (sections.isNotEmpty && line.trim().isNotEmpty) {
        // A rewrite keeps its line breaks; everything else is one run.
        sections.last.body
          ..write(sections.last.label == 'rewrite' ? '\n' : ' ')
          ..write(line.trim());
      }
    }

    double? overall;
    var summary = '';
    final dimensions = <FeedbackDimension, DimensionScore>{};
    final quotes = <FeedbackQuote>[];
    final missing = <String>[];
    String? rewrite;
    String? next;
    String? change;

    for (final s in sections) {
      final value = s.body.toString().trim();
      switch (s.label) {
        case 'score':
          final score = _scoreOf(value);
          if (score != null && overall == null) {
            overall = score.$1;
            summary = score.$2;
          }
        case 'quote':
          final q = _quoteOf(value);
          if (q != null) quotes.add(q);
        case 'missing':
          if (value.isNotEmpty) missing.add(value);
        case 'rewrite':
          if (value.isNotEmpty) rewrite = _unwrap(value);
        case 'next':
          if (value.isNotEmpty) next = value;
        case 'change':
          if (value.isNotEmpty) change = value;
        default:
          final d = FeedbackDimension.values
              .where((d) => d.name == s.label)
              .firstOrNull;
          final score = d == null ? null : _scoreOf(value);
          if (d != null && score != null) {
            dimensions.putIfAbsent(d, () => DimensionScore(score.$1, score.$2));
          }
      }
    }
    return CoachFeedback(
      overall: overall,
      summary: summary,
      dimensions: dimensions,
      quotes: quotes,
      missing: missing,
      rewrite: rewrite,
      next: next,
      change: change,
    );
  }

  /// The overall score out of 10, once the first line has arrived.
  final double? overall;

  /// What followed the overall score on its line ("Good structure.").
  final String summary;

  final Map<FeedbackDimension, DimensionScore> dimensions;
  final List<FeedbackQuote> quotes;

  /// Evidence from the CV the answer could have used.
  final List<String> missing;

  /// A stronger version of the weakest part of the answer.
  final String? rewrite;

  /// The one thing to do on the next attempt.
  final String? next;

  /// How this attempt differs from the previous one.
  final String? change;

  /// True when the reply follows the format enough to show as cards.
  bool get isStructured =>
      dimensions.isNotEmpty || quotes.isNotEmpty || rewrite != null;

  static final _label = RegExp(
    r'^\s*(?:[-*•]\s*)?'
    '(score|structure|specificity|relevance|delivery|quote|missing|rewrite|'
    r'next|change)\s*:\s*(.*)$',
    caseSensitive: false,
  );

  static final _outOfTen = RegExp(r'(\d+(?:\.\d+)?)\s*/\s*10');

  /// "7/10 Good structure." -> (7, "Good structure."). Null without a score.
  static (double, String)? _scoreOf(String value) {
    final m = _outOfTen.firstMatch(value);
    if (m == null) return null;
    final score = double.tryParse(m.group(1)!);
    if (score == null || score < 0 || score > 10) return null;
    final rest = value
        .replaceFirst(m.group(0)!, '')
        .trim()
        .replaceFirst(RegExp(r'^[-–—:,.]+\s*'), '');
    return (score, rest);
  }

  // Opening quote, the words, closing quote, then an optional separator
  // (-> \u2192 \u2014 \u2013 - :) and the note.
  static final _quoted = RegExp(
    '^[\u201C"\u2018\']\\s*(.+?)\\s*[\u201D"\u2019\']\\s*'
    '(?:->|\u2192|\u2014|\u2013|-|:)?\\s*(.*)\$',
  );

  static FeedbackQuote? _quoteOf(String value) {
    if (value.isEmpty) return null;
    final q = _quoted.firstMatch(value);
    if (q != null) return FeedbackQuote(q.group(1)!, q.group(2)!.trim());
    final arrow = RegExp(r'\s*(?:->|→)\s*').firstMatch(value);
    if (arrow != null) {
      return FeedbackQuote(
        value.substring(0, arrow.start),
        value.substring(arrow.end).trim(),
      );
    }
    return FeedbackQuote(value, '');
  }

  /// A rewrite the model wrapped in quotation marks, without them.
  static String _unwrap(String value) {
    final m = RegExp(r'^[“"](.*)[”"]$', dotAll: true).firstMatch(value.trim());
    return m == null ? value : m.group(1)!.trim();
  }

  /// Whether [quote] really appears in [answer], ignoring case, punctuation
  /// and spacing. Pieces separated by "..." must each appear. A quote the
  /// model made up is not shown as the user's words.
  static bool quoteAppearsIn(String quote, String answer) {
    final haystack = _plain(answer);
    final pieces = quote
        .split(RegExp(r'…|\.{3}'))
        .map(_plain)
        .where((p) => p.isNotEmpty)
        .toList();
    return pieces.isNotEmpty && pieces.every(haystack.contains);
  }

  static String _plain(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r"[^a-z0-9%$ ']"), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// The quotes that appear in [answer], and how many did not.
  ({List<FeedbackQuote> verified, int unverified}) checkQuotes(String answer) {
    final verified = [
      for (final q in quotes)
        if (quoteAppearsIn(q.text, answer)) q,
    ];
    return (verified: verified, unverified: quotes.length - verified.length);
  }
}
