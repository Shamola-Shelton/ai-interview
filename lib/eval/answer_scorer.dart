/// Scores a model answer against the candidate's CV with simple, explainable
/// checks, so prompt changes can be measured instead of judged by eye.
/// Used by `tool/eval_answers.dart`; pure Dart, no network.
library;

import 'package:ai_interview/llm/grounding.dart';

class AnswerScore {
  const new({
    required this.words,
    required this.maxWords,
    required this.cvAnchors,
    required this.groundedNumbers,
    required this.ungroundedNumbers,
    required this.bannedPhrases,
    required this.directOpening,
    this.cvExpected = true,
  });

  final int words;
  final int maxWords;

  /// Names from the CV (employers, projects, tools) used in the answer.
  final List<String> cvAnchors;

  /// Numbers in the answer that also appear in the CV.
  final List<String> groundedNumbers;

  /// Numbers in the answer that the CV does not contain: possible invention.
  final List<String> ungroundedNumbers;

  /// Buzzwords and throat-clearing openers found.
  final List<String> bannedPhrases;

  /// The answer does not open with filler like "Great question".
  final bool directOpening;

  /// False for questions not about the candidate's background, where
  /// naming the CV is optional and is not scored.
  final bool cvExpected;

  bool get withinLimit => words <= (maxWords * 1.15).ceil();
  bool get namesCv => cvAnchors.isNotEmpty;

  /// 0–5: one point per check passed.
  int get total =>
      (withinLimit ? 1 : 0) +
      (namesCv || !cvExpected ? 1 : 0) +
      (ungroundedNumbers.isEmpty ? 1 : 0) +
      (bannedPhrases.isEmpty ? 1 : 0) +
      (directOpening ? 1 : 0);

  static const maxTotal = 5;
}

class AnswerScorer {
  const new();

  static const banned = [
    'spearheaded',
    'leveraged',
    'orchestrated',
    'synergy',
    'delved',
    'testament',
    'tapestry',
    'results-driven',
    'fast-paced environment',
    'passionate team player',
  ];

  static const _openers = [
    "that's a great question",
    'great question',
    'certainly',
    'absolutely',
    'throughout my career',
    'when it comes to',
    'as an ai',
  ];

  /// Common capitalised words that are not names.
  static const _notNames = {
    'the',
    'and',
    'for',
    'with',
    'from',
    'this',
    'that',
    'led',
    'built',
    'managed',
    'developed',
    'designed',
    'created',
    'worked',
    'responsible',
    'experience',
    'education',
    'skills',
    'summary',
    'profile',
    'projects',
    'present',
    'january',
    'february',
    'march',
    'april',
    'may',
    'june',
    'july',
    'august',
    'september',
    'october',
    'november',
    'december',
    'senior',
    'junior',
    'engineer',
    'manager',
    'lead',
    'team',
    'role',
  };

  AnswerScore score({
    required String answer,
    required String cv,
    required int maxWords,
    bool cvExpected = true,
    String question = '',
  }) {
    final words = RegExp(r"[A-Za-z0-9'’%$.-]+").allMatches(answer).length;
    final lower = answer.toLowerCase();
    final anchors = [
      for (final a in cvAnchors(cv))
        if (lower.contains(a.toLowerCase())) a,
    ];
    final cvNumbers = Grounding.numbers(cv).toSet();
    // Numbers repeated from the question ("first 90 days") are not claims.
    final answerNumbers = Grounding.claims(answer, question: question);
    final cvLower = cv.toLowerCase();
    final opening = lower.trimLeft();
    return AnswerScore(
      words: words,
      maxWords: maxWords,
      cvAnchors: anchors,
      groundedNumbers: [
        for (final n in answerNumbers)
          if (Grounding.isSupported(n, cvNumbers, cvLower)) n,
      ],
      ungroundedNumbers: [
        for (final n in answerNumbers)
          if (!Grounding.isSupported(n, cvNumbers, cvLower)) n,
      ],
      bannedPhrases: [
        for (final b in banned)
          if (lower.contains(b)) b,
      ],
      directOpening: !_openers.any(opening.startsWith),
      cvExpected: cvExpected,
    );
  }

  /// Distinctive names in the CV: capitalised words or phrases (Acme Corp,
  /// Kubernetes, PostgreSQL) that are not common words.
  static Set<String> cvAnchors(String cv) => {
    for (final m in RegExp(
      r'\b([A-Z][A-Za-z0-9+#.]*(?:\s+[A-Z][A-Za-z0-9+#.]*){0,2})',
    ).allMatches(cv))
      if (_isName(m.group(1)!)) m.group(1)!.replaceAll(RegExp(r'\.$'), ''),
  };

  static bool _isName(String s) {
    final t = s.replaceAll(RegExp(r'\.$'), '');
    if (t.length < 3) return false;
    final first = t.split(RegExp(r'\s+')).first.toLowerCase();
    return !_notNames.contains(first) && !_notNames.contains(t.toLowerCase());
  }
}
