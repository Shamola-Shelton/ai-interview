/// Keeps the CV + documents + job description within a token budget.
///
/// When everything fits, it is included verbatim. Otherwise documents are
/// split into sections and the sections that share the most keywords with
/// the job description are kept (in original order). Selection depends only
/// on the job description, not the question, so the prompt prefix stays
/// stable for the whole session and can be cached by the provider.
library;

/// Rough token estimate (about 4 characters per token for English).
int estimateTokens(String text) => (text.length / 4).ceil();

class SourceDocument {
  const new({required this.title, required this.kind, required this.body});

  final String title;

  /// 'cv' or 'prep'.
  final String kind;
  final String body;
}

class BudgetedDocument {
  const new({
    required this.title,
    required this.kind,
    required this.body,
    required this.excerpted,
  });

  final String title;
  final String kind;
  final String body;

  /// True when only some sections were kept.
  final bool excerpted;
}

class BudgetedContext {
  const new({
    required this.jobDescription,
    required this.documents,
    required this.jobTruncated,
  });

  final String jobDescription;
  final List<BudgetedDocument> documents;
  final bool jobTruncated;

  bool get anyExcerpted => jobTruncated || documents.any((d) => d.excerpted);

  int get estimatedTokens =>
      estimateTokens(jobDescription) +
      documents.fold(0, (sum, d) => sum + estimateTokens(d.body));
}

class ContextBudget {
  const new({this.maxTokens = 3000, this.maxJobTokens = 900});

  final int maxTokens;
  final int maxJobTokens;

  static const excerptGap = '[…]';

  BudgetedContext apply({
    required List<SourceDocument> documents,
    required String jobDescription,
  }) {
    final jd = jobDescription.trim();
    final jobText = truncateToTokens(jd, maxJobTokens);
    final jobTruncated = jobText.length < jd.length;
    final docBudget = maxTokens - estimateTokens(jobText);

    final cleaned = [
      for (final d in documents)
        if (d.body.trim().isNotEmpty)
          SourceDocument(title: d.title, kind: d.kind, body: d.body.trim()),
    ];
    final total = cleaned.fold(0, (s, d) => s + estimateTokens(d.body));
    if (total <= docBudget) {
      return BudgetedContext(
        jobDescription: jobText,
        jobTruncated: jobTruncated,
        documents: [
          for (final d in cleaned)
            BudgetedDocument(
              title: d.title,
              kind: d.kind,
              body: d.body,
              excerpted: false,
            ),
        ],
      );
    }

    final keywords = extractKeywords(jd);
    final candidates = <_Section>[];
    for (var di = 0; di < cleaned.length; di++) {
      final sections = splitSections(cleaned[di].body);
      for (var si = 0; si < sections.length; si++) {
        final text = sections[si];
        var score = keywordOverlap(text, keywords).toDouble();
        if (cleaned[di].kind == 'cv') score += 0.5;
        // The first section of a CV is usually the name/summary header.
        final pinned = cleaned[di].kind == 'cv' && si == 0;
        candidates.add(_Section(di, si, text, score, pinned: pinned));
      }
    }

    final ranked = [...candidates]
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        final byDoc = a.doc.compareTo(b.doc);
        return byDoc != 0 ? byDoc : a.index.compareTo(b.index);
      });

    var remaining = docBudget;
    final chosen = <_Section>{};
    for (final s in ranked) {
      final cost = estimateTokens(s.text) + 2;
      if (cost <= remaining) {
        chosen.add(s);
        remaining -= cost;
      }
    }

    final out = <BudgetedDocument>[];
    for (var di = 0; di < cleaned.length; di++) {
      final kept = chosen.where((s) => s.doc == di).toList()
        ..sort((a, b) => a.index.compareTo(b.index));
      if (kept.isEmpty) continue;
      final total = candidates.where((s) => s.doc == di).length;
      final buffer = StringBuffer();
      var last = -1;
      for (final s in kept) {
        if (buffer.isNotEmpty) buffer.write('\n\n');
        if (s.index != last + 1 && last != -1) buffer.write('$excerptGap\n\n');
        buffer.write(s.text);
        last = s.index;
      }
      out.add(
        BudgetedDocument(
          title: cleaned[di].title,
          kind: cleaned[di].kind,
          body: buffer.toString(),
          excerpted: kept.length < total,
        ),
      );
    }
    return BudgetedContext(
      jobDescription: jobText,
      jobTruncated: jobTruncated,
      documents: out,
    );
  }

  /// Cuts [text] to about [tokens] tokens, preferring a paragraph or
  /// sentence boundary.
  static String truncateToTokens(String text, int tokens) {
    final maxChars = tokens * 4;
    if (text.length <= maxChars) return text;
    final cut = text.substring(0, maxChars);
    final para = cut.lastIndexOf('\n\n');
    if (para > maxChars * 0.6) return '${cut.substring(0, para)}\n$excerptGap';
    final sentence = cut.lastIndexOf('. ');
    if (sentence > maxChars * 0.6) {
      return '${cut.substring(0, sentence + 1)} $excerptGap';
    }
    return '$cut $excerptGap';
  }

  /// Splits on blank lines and on heading-like lines (short, ending in a
  /// colon, or all caps).
  static List<String> splitSections(String body) {
    final sections = <String>[];
    final current = <String>[];
    void flush() {
      final text = current.join('\n').trim();
      if (text.isNotEmpty) sections.add(text);
      current.clear();
    }

    for (final raw in body.split('\n')) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        flush();
        continue;
      }
      if (_isHeading(line) && current.isNotEmpty) flush();
      current.add(line);
    }
    flush();

    // Merge very small sections (e.g. a lone heading) into the next one.
    final merged = <String>[];
    for (var i = 0; i < sections.length; i++) {
      if (estimateTokens(sections[i]) < 8 && i + 1 < sections.length) {
        sections[i + 1] = '${sections[i]}\n${sections[i + 1]}';
      } else {
        merged.add(sections[i]);
      }
    }
    return merged;
  }

  static bool _isHeading(String line) {
    final t = line.trim();
    if (t.length > 60 || t.length < 3) return false;
    if (t.endsWith(':')) return true;
    final letters = t.replaceAll(RegExp('[^A-Za-z]'), '');
    return letters.length >= 3 && letters == letters.toUpperCase();
  }

  static Set<String> extractKeywords(String text) => {
    for (final w in _words(text))
      if (w.length >= 3 && !_stopwords.contains(w)) w,
  };

  static int keywordOverlap(String text, Set<String> keywords) =>
      _words(text).toSet().intersection(keywords).length;

  static Iterable<String> _words(String text) =>
      RegExp(r"[a-z0-9+#][a-z0-9+#.\-']*")
          .allMatches(text.toLowerCase())
          .map((m) => m.group(0)!.replaceAll(RegExp(r"[.\-']+$"), ''));

  static const _stopwords = {
    'the',
    'and',
    'for',
    'with',
    'you',
    'your',
    'our',
    'are',
    'will',
    'this',
    'that',
    'from',
    'have',
    'has',
    'was',
    'were',
    'they',
    'their',
    'who',
    'what',
    'when',
    'where',
    'how',
    'all',
    'any',
    'can',
    'not',
    'but',
    'its',
    'into',
    'about',
    'more',
    'other',
    'such',
    'also',
    'able',
    'work',
    'working',
    'role',
    'team',
    'teams',
    'join',
    'within',
    'across',
    'including',
    'experience',
    'strong',
    'ability',
    'skills',
    'must',
    'should',
    'would',
    'years',
    'year',
    'per',
    'etc',
    'well',
    'new',
    'use',
    'using',
    'based',
    'job',
    'company',
    'candidate',
    'responsibilities',
    'requirements',
  };
}

class _Section {
  new(this.doc, this.index, this.text, this.score, {required this.pinned});
  final int doc;
  final int index;
  final String text;
  final double score;
  final bool pinned;
}
