/// What kind of interview question this is, from keywords. Used to pick the
/// answer tactic, the length to aim for and what the coach judges.
library;

enum QuestionType {
  smallTalk('Small talk', 5, 20),
  introduction('Introduction', 60, 90),
  setback('Setback story', 90, 120),
  growth('Weakness / growth', 45, 75),
  fit('Role and company fit', 45, 75),
  behavioural('Behavioural story', 90, 120),
  technical('Technical / practical', 60, 120),
  direct('Direct question', 45, 90);

  QuestionType(this.label, this.minSeconds, this.maxSeconds);

  final String label;

  /// Spoken length to aim for.
  final int minSeconds;
  final int maxSeconds;

  /// Classified from the question's wording. A keyword guess: the prompts
  /// say so and let the model use a better-matching tactic.
  static QuestionType of(String question) {
    if (_smallTalk(question)) return smallTalk;
    final q = question.toLowerCase().trim();
    bool has(String pattern) => RegExp(pattern).hasMatch(q);
    final story = has(storyPattern);
    final setbackWords = has(setbackPattern);
    final growthWords = has(growthPattern);
    if (has(
      r'\b(tell me about yourself|introduce yourself|walk me through your (resume|cv|background)|who are you)\b',
    )) {
      return introduction;
    }
    if ((story && setbackWords) || (setbackWords && !growthWords)) {
      return setback;
    }
    if (growthWords) return growth;
    if (has(
      r'\b(why (us|this role|this company|this job|should we hire you|do you want to work|are you leaving|are you looking)|what attracts you)\b',
    )) {
      return fit;
    }
    if (story) return behavioural;
    if (has(
      r'\b(how (do|would|should|can) you|what is (the difference|your approach|your process)|design|architect|debug|scale|optimi[sz]e|trade-?off|compare|explain)\b',
    )) {
      return technical;
    }
    return direct;
  }

  static const storyPattern =
      r'\b(tell (me|us) about a time|describe a (time|situation|challenge|conflict|project|problem)|give (me |us )?(an |a )?example|share an experience|when have you|explain a time|talk about a time)\b';
  static const setbackPattern =
      r'\b(failed|failure|mistake|regret|criticism|tough feedback|went wrong|setback)\b';
  static const growthPattern =
      r'\b(weakness|weaknesses|area for improvement|struggle with|improve on)\b';

  /// Spoken length to aim for, as text for prompts.
  String get lengthHint => '$minSeconds–$maxSeconds s';

  /// What a strong answer of this type does, for the coach to judge
  /// structure against.
  String get judgeBy => switch (this) {
    smallTalk => 'a short, warm, natural reply; no CV content needed',
    introduction =>
      'present, past, why here: current role and strength, one or two proof '
          'points that match the job, then why this job',
    setback =>
      "one real story: what went wrong and the candidate's part, what they "
          'did, what they changed; mostly action and lesson',
    growth =>
      'a genuine, role-safe growth area, how it is kept in check, and the '
          'habit that now prevents it; no humblebrag',
    fit =>
      "the role's specific problems tied to work already delivered; no "
          'generic flattery',
    behavioural =>
      "STAR: situation and stakes briefly, most time on the candidate's own "
          'actions, a concrete result',
    technical =>
      'the direct answer first, how it is done in practice, trade-offs, and '
          'a link to real experience',
    direct =>
      'a clear point of view in the first sentence, then specific support',
  };

  /// Casual conversation at the start of an interview ("How was your day?").
  static bool _smallTalk(String question) {
    final q = question
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return RegExp(
      r'^(?:(?:hi|hello|hey|good (?:morning|afternoon|evening))\W+)?'
      '(?:how are you(?: doing| today| feeling)?(?: (?:this|today))?'
      "|how(?:'s| is| was| has) (?:your |the |everything|it going)"
      '(?:day|morning|afternoon|evening|week|weekend|commute|journey|trip|'
      'flight|drive|travel|weather)?(?: (?:going|been|so far|today))?'
      '|how have you been|how was (?:the )?(?:traffic|weather|weekend|trip)'
      '|did you (?:find (?:us|the (?:place|office|building))|get here|have '
      '(?:any )?(?:trouble|difficulty)|have a (?:good|nice) (?:day|weekend|'
      'week|trip|journey))(?: (?:ok|okay|alright|all right|easily|here|today))*'
      '|have you had a (?:good|nice|busy|long) (?:day|week|weekend|morning)'
      '|what did you (?:do|get up to) (?:today|this morning|at the weekend|'
      'over the weekend|last weekend|this weekend)'
      '|any (?:big |special )?plans (?:for|this) (?:the |this )?(?:weekend|'
      'evening|week)'
      '|(?:can|could) i get you (?:a |some )?(?:water|coffee|tea|drink)'
      "|(?:nice|lovely|terrible|awful) weather(?: today)?|i hope you're well)"
      r'\W*$',
    ).hasMatch(q);
  }
}
