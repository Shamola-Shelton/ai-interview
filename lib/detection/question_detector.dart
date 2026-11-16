/// Pipeline stage 5: rule-based question detection (no LLM).
abstract interface class QuestionDetector {
  /// The question found in a finalized transcript segment, or null.
  DetectedQuestion? detect(String segment);
}

enum QuestionRule { questionMark, interrogative, auxiliary, imperative, leadIn }

class DetectedQuestion {
  const new(this.text, this.rule);

  /// The sentence that was recognised as the question.
  final String text;
  final QuestionRule rule;

  @override
  String toString() => 'DetectedQuestion($rule: $text)';
}

/// Detects interviewer questions and prompts with simple, testable rules:
///
/// 1. A sentence ending in "?" (with at least [minWords] words).
/// 2. A sentence starting with an interrogative (how, why, what, ...) that is
///    not followed by a pronoun ("What we look for is..." is a statement).
/// 3. A sentence starting with an auxiliary + pronoun ("can you", "have you").
/// 4. An interview imperative ("tell me about", "describe", "walk me
///    through", "give an example of", ...).
/// 5. A request lead-in ("I'd like to hear about", "I'm curious how").
///
/// Leading fillers and acknowledgements ("Okay, great, so ...") and
/// politeness lead-ins ("I'd like you to ...") are stripped first. If a
/// segment contains several questions, the last one is returned, since that
/// is the one the candidate is expected to answer.
class RuleBasedQuestionDetector implements QuestionDetector {
  const new({this.minWords = 3});

  final int minWords;

  static const _fillers = [
    'all right',
    'thank you',
    'thanks',
    'so',
    'okay',
    'ok',
    'alright',
    'right',
    'great',
    'good',
    'and',
    'now',
    'next',
    'well',
    'um',
    'uh',
    'cool',
    'perfect',
    'excellent',
    'sure',
    'yeah',
    'yes',
    'fine',
    'then',
    'lovely',
    'awesome',
    'nice',
    'brilliant',
    'moving on',
    'finally',
    'first',
    'firstly',
    'to start',
    'to begin',
    'let me ask',
    'my next question is',
    'next question',
    'the next question is',
    'question',
  ];

  static const _politeLeadIns = [
    'i would like you to',
    "i'd like you to",
    'i want you to',
    "i'd love for you to",
    'i would love for you to',
    'please',
    "i'm going to ask you to",
    'i am going to ask you to',
  ];

  static const _interrogatives = {
    'how',
    'why',
    'what',
    "what's",
    'whats',
    'when',
    'where',
    'which',
    'who',
    "who's",
    'whom',
    'whose',
    "how's",
  };

  static const _pronouns = {
    'i',
    'we',
    'they',
    'he',
    'she',
    'it',
    'our',
    'my',
    'this',
    'that',
    'these',
    'those',
    'their',
    "we're",
    "i'm",
    "it's",
    "that's",
    "they're",
    "we'll",
    "i'll",
    "you'll",
    "you're",
    'you',
  };

  static const _auxiliaries = {
    'can',
    'could',
    'would',
    'will',
    'do',
    'does',
    'did',
    'have',
    'has',
    'had',
    'are',
    'were',
    'is',
    'was',
    'should',
    'shall',
    'may',
    'might',
    "what's",
    'any',
  };

  static const _auxSubjects = {
    'you',
    'there',
    'it',
    'anything',
    'anyone',
    'your',
    'we',
    'i',
  };

  static final _imperative = RegExp(
    r'^(tell (me|us)( a( little)? bit| a little| more| a bit more| a little more)?( about| how| why| what| when| where| of)\b'
    r'|tell (me|us) about\b'
    r'|describe\b'
    r'|walk (me|us) through\b'
    r'|talk (me|us) through\b'
    r'|take (me|us) through\b'
    r'|run (me|us) through\b'
    r'|talk( a( little)? bit| more)? (to me |to us )?about\b'
    r'|give (me |us )?(an |a |one |some |another )?(example|examples|instance|idea|overview)\b'
    r'|share (with me |with us )?(an |a |one |some )?(example|time|situation|experience|story)\b'
    r'|explain\b'
    r'|think (of|about|back to) a time\b'
    r'|outline\b'
    r'|summari[sz]e\b'
    r'|introduce yourself\b'
    r'|name (a|one|two|three|some)\b'
    r'|elaborate\b'
    r'|discuss\b)',
  );

  static final _requestLeadIn = RegExp(
    r"^(i'?d|i would|we'?d|we would) (like|love) to (hear|know|understand|learn|ask)\b"
    r"|^(would|i'd) love to (hear|know|learn)\b"
    r"|^(i'?m|i am|we'?re|we are) (curious|interested) (about|in|how|why|what|to)\b"
    r'|^curious (how|why|what|about|to)\b'
    r"|^i'?m wondering\b|^i was wondering\b|^i wonder\b",
  );

  static final _notAQuestion = RegExp(
    r'^tell (me|us) (if|when|whenever)\b'
    r'|^(how|what) (about|if) (we|i)\b',
  );

  static final _tagOnly = RegExp(
    r'^(right|okay|ok|yeah|you know|make sense|makes sense|does that make sense|is that clear|sound good|sounds good|all good|ready|any questions)\??$',
  );

  @override
  DetectedQuestion? detect(String segment) {
    final sentences = splitSentences(segment);
    for (final s in sentences.reversed) {
      final rule = classify(s);
      if (rule != null) {
        return DetectedQuestion(_withoutLeadFillers(s), rule);
      }
      // Streaming recognizers emit no punctuation, so "thanks for coming in
      // tell me about yourself" is one run-on sentence. Look for a strong
      // question cue inside it and take everything from there.
      final embedded = _findEmbedded(s);
      if (embedded != null) return embedded;
    }
    return null;
  }

  /// Strong cues that start a question anywhere in a sentence. Deliberately
  /// narrower than [classify] to avoid firing on ordinary statements.
  static final _strongCue = RegExp(
    r'^(tell (me|us)( a( little)? bit| a little| more| a bit more| a little more)? (about|how|why|what|when|of)\b'
    r'|describe (a |an |the |your |how |what |when )\b'
    r'|describe\b'
    r'|walk (me|us) through\b'
    r'|talk (me|us) through\b'
    r'|take (me|us) through\b'
    r'|run (me|us) through\b'
    r'|talk (to me |to us )?about\b'
    r'|explain (how|why|what|your|the|to me|to us)\b'
    r'|give (me |us )?(an |a |one |some |another )?(example|examples|instance)\b'
    r'|share (an |a |one |some )?(example|time|situation|experience|story)\b'
    r"|(i'?d|i would|we'?d|we would) (like|love) to (hear|know|understand|learn)\b"
    r'|(can|could|would|will) you\b'
    r'|(do|did|have|are|were) you\b'
    r"|(what's|whats|how's|hows|who's|whos) (your|the|a|an|one)\b"
    '|(why|how|what|when|where|which|who) '
    '(do|does|did|would|could|can|will|should|have|has|are|were|is|was) '
    r'(you|your|i|we|they|he|she|it|this|that|the|a|an|there)\b'
    r'|(what|which|whose) [a-z]+ (do|does|did|would|could|can|will|should|have|has|are|were|is|was) (you|your|we|they|it|there|the)\b'
    r'|how (many|much|often|long|far|comfortable|familiar) (do|does|did|would|could|can|will|should|have|has|are|were|is|was)\b'
    r'|(what|how) about (your|the|a|an|when|if)\b)',
  );

  /// Drops leading fillers ("okay so ...") from a sentence that was already
  /// recognised as a question, keeping the original casing of the rest.
  String _withoutLeadFillers(String sentence) {
    final tokens = sentence.trim().split(RegExp(r'\s+'));
    final target = normalize(sentence);
    for (var i = tokens.length - 1; i > 0; i--) {
      final rest = tokens.sublist(i).join(' ');
      if (normalize(rest) == target) return rest;
    }
    return sentence.trim();
  }

  DetectedQuestion? _findEmbedded(String sentence) {
    final tokens = sentence.trim().split(RegExp(r'\s+'));
    for (var i = 1; i <= tokens.length - minWords; i++) {
      final candidate = tokens.sublist(i).join(' ');
      final norm = normalize(candidate);
      if (norm.isEmpty || _notAQuestion.hasMatch(norm)) continue;
      if (_strongCue.hasMatch(norm)) {
        final rule = classify(candidate) ?? QuestionRule.interrogative;
        return DetectedQuestion(candidate.trim(), rule);
      }
    }
    return null;
  }

  /// Returns the rule that matches [sentence], or null.
  QuestionRule? classify(String sentence) {
    final raw = sentence.trim();
    if (raw.isEmpty) return null;
    final norm = normalize(raw);
    if (norm.isEmpty || _tagOnly.hasMatch(norm)) return null;
    if (_notAQuestion.hasMatch(norm)) return null;
    final words = norm.split(' ');
    if (words.length < minWords) return null;

    if (_imperative.hasMatch(norm)) return QuestionRule.imperative;
    if (_requestLeadIn.hasMatch(norm)) return QuestionRule.leadIn;

    final first = words[0];
    final second = words.length > 1 ? words[1] : '';
    final endsWithMark = raw.endsWith('?');

    if (_interrogatives.contains(first)) {
      if (endsWithMark) return QuestionRule.questionMark;
      // "What we look for is ..." / "How I see it ..." are statements.
      if (first != 'why' && _pronouns.contains(second)) return null;
      return QuestionRule.interrogative;
    }
    if (_auxiliaries.contains(first) && _auxSubjects.contains(second)) {
      return endsWithMark ? QuestionRule.questionMark : QuestionRule.auxiliary;
    }
    if (endsWithMark) return QuestionRule.questionMark;
    return null;
  }

  /// Lower-cases, removes punctuation (keeping apostrophes) and strips
  /// leading fillers and politeness lead-ins.
  static String normalize(String sentence) {
    var s = sentence
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll(RegExp("[^a-z0-9' ]"), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    var changed = true;
    while (changed && s.isNotEmpty) {
      changed = false;
      for (final f in [..._fillers, ..._politeLeadIns]) {
        if (s == f) return '';
        if (s.startsWith('$f ')) {
          s = s.substring(f.length + 1).trimLeft();
          changed = true;
        }
      }
    }
    return s;
  }

  /// Splits on sentence-ending punctuation, keeping the punctuation.
  static List<String> splitSentences(String text) {
    final out = <String>[];
    final re = RegExp('[^.?!]+[.?!]*');
    for (final m in re.allMatches(text)) {
      final s = m.group(0)!.trim();
      if (s.isNotEmpty) out.add(s);
    }
    return out;
  }
}
