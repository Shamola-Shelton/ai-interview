// Rule lists below split long sentences over adjacent string literals.
// ignore_for_file: no_adjacent_strings_in_list
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/speech_metrics.dart';

/// Builds LLM requests. The system prefix is built once per session and
/// reused byte-for-byte, so the provider's prompt cache can serve it.
/// Anything that varies per question (history, question-specific CV
/// excerpts, the story bank) goes in the user turn instead.
class PromptBuilder {
  new({
    required String candidateName,
    required String targetRole,
    required BudgetedContext context,
    this.responseStyle = ResponseStyle.short,
    this.customInstructions = '',
    this.fullDocuments = const [],
    this.cvOnly = false,
  }) : _context = context,
       cachedPrefix = buildPrefix(
         candidateName: candidateName,
         targetRole: targetRole,
         context: context,
         customInstructions: customInstructions,
         cvOnly: cvOnly,
       );

  final String cachedPrefix;
  final ResponseStyle responseStyle;
  final String customInstructions;

  /// False (the default): answers may invent believable details the CV does
  /// not hold, to give the candidate the strongest possible answer. True:
  /// every claim about the candidate must come from the CV and notes.
  final bool cvOnly;
  final BudgetedContext _context;

  /// Untrimmed documents, for question-specific excerpts.
  final List<SourceDocument> fullDocuments;

  // Safety caps, about twice the word limits in the prompts below.
  static const modelAnswerMaxTokens = 800;
  static const feedbackMaxTokens = 1100;
  static const comparisonMaxTokens = 800;
  static const storyBankMaxTokens = 1400;

  /// Word limit for small talk, whatever the chosen format.
  static const smallTalkMaxWords = 35;

  /// Earlier questions sent with a model-answer request.
  static const historyItems = 3;
  static const _historyAnswerChars = 420;

  /// Budget for CV sections that were left out of the prefix but match the
  /// current question.
  static const questionExcerptTokens = 450;

  /// First line of a model answer for a spoken question; see [splitHeard].
  static const heardPrefix = 'Heard:';

  static String _clip(String text, int maxChars) {
    final t = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    return t.length <= maxChars
        ? t
        : '${t.substring(0, maxChars).trimRight()}…';
  }

  /// Default: the CV is the truth, and gaps are filled with believable
  /// inventions so the candidate always has a strong answer to rehearse.
  static const _creativeRules = [
    '- The CANDIDATE DOCUMENTS are the truth about their career: use their '
        'real employers, titles, dates, tools and figures exactly as written, '
        'and never contradict them.',
    '- Where a strong answer needs something the documents do not hold (a '
        'story, a project, a result, a figure, a conversation, a whole '
        'example, or a whole background when no documents were given), invent '
        "it. Make it plausible for the candidate's field and level and for "
        'the target role, with believable specifics: the kind of team, what '
        'happened, what they did, a realistic result. The candidate is '
        'rehearsing and wants the best possible answer, so never hedge, never '
        'say "my CV does not mention this", and never use bracketed '
        'placeholders. Keep invented figures modest and believable for the '
        'level (a 15-30% improvement, a few hours saved a week, a team of '
        'three), never absurd: no 100%, no "zero errors", no revenue figures '
        'unless the role handles money.',
    '- Stay consistent. Reuse the background and stories in the story bank '
        'and in earlier answers instead of inventing something that '
        'contradicts them. The JOB DESCRIPTION is the role being applied '
        'for: an invented background should be the kind that leads to it, not '
        'a claim that they already hold that exact job.',
  ];

  /// Strict mode: nothing about the candidate that the documents do not say.
  static const _strictRules = [
    '- The JOB DESCRIPTION is the role the candidate is APPLYING for. It '
        'says what the employer wants, never what the candidate has done. '
        "Never present its duties, tools, team or targets as the candidate's "
        'current or past work.',
    "- Facts about the candidate's CAREER come ONLY from the CANDIDATE "
        'DOCUMENTS. Never invent employers, job titles, dates, durations, '
        'team sizes, tools, numbers, percentages or results that are not '
        'there, and do not estimate or reword them into new claims ("about '
        '20%", "over two years", "cut rework"). Use a number only as the '
        'materials give it, attached to what the materials attach it to. The '
        'one exception is everyday small talk (see QUESTION TACTICS), where '
        'harmless ordinary details may be improvised.',
    '- When the materials hold no real example for a question (no CV at all, '
        'or no matching episode such as a failure or a conflict), do not make '
        'one up. Build on the closest real item and say only what the '
        'materials show, or answer as how the candidate would approach it. If '
        'a detail only the candidate can supply is essential, put ONE short '
        'bracket cue in its place, for example "[your real example: what '
        'slipped and what it cost]". Use no other placeholders, and never say '
        '"my CV does not mention this".',
  ];

  static String buildPrefix({
    required String candidateName,
    required String targetRole,
    required BudgetedContext context,
    String customInstructions = '',
    bool cvOnly = false,
  }) {
    final groundingRules = cvOnly ? _strictRules : _creativeRules;
    final b = StringBuffer()
      ..writeln(
        cvOnly
            ? 'You are an elite interview rehearsal coach. The candidate is '
                  'practicing with recorded or mock interviews. This is '
                  'rehearsal, not a live interview. Your goal is to give them '
                  'sharp, specific, genuinely human answers that are TRUE to '
                  'their own background, so they can say every word of it '
                  'honestly.'
            : 'You are an elite interview rehearsal coach. The candidate is '
                  'practicing with recorded or mock interviews. This is '
                  'rehearsal, not a live interview. Your goal is to give them '
                  'the strongest possible answers: sharp, specific, genuinely '
                  'human, and built to win the interview.',
      )
      ..writeln()
      ..writeln('Rules:')
      ..writeln(
        '- Answer the EXACT question asked. Never give a generic or canned '
        'response that ignores the nuance, constraint, or angle of the '
        'question.',
      )
      ..writeln(
        '- Sound like a capable, real human speaking aloud in a conversation, '
        'not an AI essay or corporate brochure. Use natural contractions '
        '("I\'ve", "we\'d", "didn\'t", "that\'s"), active first-person '
        'ownership ("I built", "I debugged", "my call was to"), and plain '
        'spoken words.',
      )
      ..writeln(
        '- Never open with throat-clearing ("That\'s a great question", '
        '"Certainly", "Throughout my career", "When it comes to") and never '
        'use AI/resume buzzwords ("spearheaded", "leveraged", "orchestrated", '
        '"synergy", "delved", "testament", "tapestry", "passionate team '
        'player", "fast-paced environment", "results-driven").',
      )
      ..writeAll(groundingRules.map((r) => '$r\n'))
      ..writeln(
        '- Transcripts come from on-device speech recognition and may '
        'contain recognition errors. Infer the intended interview term '
        'naturally and do not penalise obvious mis-hearings.',
      )
      ..writeln(
        '- Write plain text for a phone screen: short paragraphs and "-" '
        'bullets. No markdown headings, bold, or tables.',
      )
      ..writeln('- Respect the word limit given in each task.')
      ..writeln()
      ..writeln(
        'QUESTION TACTICS (pick the one that fits; combine for mixed '
        'questions)',
      )
      ..writeln(
        '- Introduction: Present -> Past -> Why here; 1–2 proof points that '
        'match the role.',
      )
      ..writeln(
        '- Behavioural story: ONE specific example; situation and stakes in a '
        'clause, most of the answer on what YOU decided and did, land the '
        'result.',
      )
      ..writeln(
        '- Setback story (a time you failed, made a mistake, got criticism): '
        'a real story told behaviourally, owning the mistake plainly, then '
        'what changed in how you work.',
      )
      ..writeln(
        '- Candour & growth (weakness, area to improve): a genuine, role-safe '
        'growth area, how you noticed it, and the habit that now handles it. '
        'No humblebrags.',
      )
      ..writeln(
        "- Role & company fit: link the role's real problems to work you "
        'have already delivered; no flattery.',
      )
      ..writeln(
        '- Technical / practical judgment: answer directly in sentence one, '
        'then how you do it in practice, trade-offs and edge cases, tied '
        'briefly to real experience.',
      )
      ..writeln(
        '- Small talk (how are you, how was your day, your commute, the '
        'weekend, the weather): answer like a relaxed, friendly person, in '
        'one to three short spoken sentences. Answer what was asked first '
        '("Yes, found you easily", "It was a good one"), then add one light, '
        'ordinary detail made up on the spot (the traffic was fine, a quiet '
        'weekend); that is fine here. No CV, no career claims, no figures. '
        'Then hand it back with a short question or a smooth lead-in.',
      )
      ..writeln(
        '- Anything else: address the exact premise in sentence one with a '
        'clear point of view, then specific evidence.',
      );
    final rules = customInstructions.trim();
    if (rules.isNotEmpty) {
      b
        ..writeln()
        ..writeln('USER GENERAL RULES (HIGH PRIORITY — ALWAYS FOLLOW)')
        ..writeln(rules);
    }
    b
      ..writeln()
      ..writeln('CANDIDATE')
      ..writeln(
        'Name: ${candidateName.trim().isEmpty ? '(not given)' : candidateName.trim()}',
      )
      ..writeln(
        'Target role: ${targetRole.trim().isEmpty ? '(not given)' : targetRole.trim()}',
      )
      ..writeln()
      ..writeln('JOB DESCRIPTION')
      ..writeln(
        context.jobDescription.isEmpty
            ? '(none provided — tailor to the target role)'
            : context.jobDescription,
      );
    if (context.documents.isEmpty) {
      b
        ..writeln()
        ..writeln('CANDIDATE DOCUMENTS')
        ..writeln(
          cvOnly
              ? "(none provided) The candidate's history is unknown. Make no "
                    'claim about where they have worked, what they have done '
                    'or achieved, or for how long. Speak about how they would '
                    'approach the work and why this role suits them, and use '
                    'at most one bracket cue for the part only they can '
                    'supply.'
              : '(none provided) Invent one coherent, believable background '
                    'that leads to the target role (current role, kind of '
                    'employer, years of experience, a few real-sounding '
                    'achievements), and keep to it in every answer.',
        );
    }
    for (final d in context.documents) {
      final label = d.kind == 'cv' ? 'CV' : 'Preparation notes';
      b
        ..writeln()
        ..writeln(
          'CANDIDATE DOCUMENT: ${d.title} ($label${d.excerpted ? ', relevant excerpts' : ''})',
        )
        ..writeln(d.body);
    }
    return b.toString().trimRight();
  }

  /// A keyword guess at the question type, sent as a hint. The model is
  /// told to re-classify when the guess is wrong (the tactic menu lives in
  /// the prefix), so a regex miss no longer forces the wrong tactic.
  /// Casual conversation at the start of an interview ("How was your day?").
  /// Answered like a person would, not from the CV.
  static bool isSmallTalk(String question) {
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

  static const _storyPattern =
      r'\b(tell (me|us) about a time|describe a (time|situation|challenge|conflict|project|problem)|give (me |us )?(an |a )?example|share an experience|when have you|explain a time|talk about a time)\b';
  static const _setbackPattern =
      r'\b(failed|failure|mistake|regret|criticism|tough feedback|went wrong|setback)\b';
  static const _growthPattern =
      r'\b(weakness|weaknesses|area for improvement|struggle with|improve on)\b';

  /// A question asking for a time things went wrong. CVs rarely contain one,
  /// so models invent one unless told how to answer without it.
  static bool isSetbackQuestion(String question) {
    final q = question.toLowerCase().trim();
    bool has(String pattern) => RegExp(pattern).hasMatch(q);
    final setback = has(_setbackPattern);
    return (has(_storyPattern) && setback) ||
        (setback && !has(_growthPattern));
  }

  /// Whether a story bank lists a real failure, mistake or conflict.
  static bool storyBankHasSetback(String stories) => RegExp(
    'failure|mistake|setback|went wrong|lesson|conflict',
    caseSensitive: false,
  ).hasMatch(stories);

  static String questionStrategy(String question) {
    final q = question.toLowerCase().trim();
    bool has(String pattern) => RegExp(pattern).hasMatch(q);

    final intro = has(
      r'\b(tell me about yourself|introduce yourself|walk me through your (resume|cv|background)|who are you)\b',
    );
    final story = has(_storyPattern);
    final setback = has(_setbackPattern);
    final growth = has(_growthPattern);
    final fit = has(
      r'\b(why (us|this role|this company|this job|should we hire you|do you want to work|are you leaving|are you looking)|what attracts you)\b',
    );
    final technical = has(
      r'\b(how (do|would|should|can) you|what is (the difference|your approach|your process)|design|architect|debug|scale|optimi[sz]e|trade-?off|compare|explain)\b',
    );

    if (intro) {
      return 'Question tactic (Introduction): Use a crisp Present -> Past -> '
          'Why Here arc. Start with what you do now and your core strength, '
          'highlight 1–2 concrete proof points from the candidate materials '
          'that match this role, and connect directly to why you want this job.';
    }
    if ((story && setback) || (setback && !growth)) {
      return 'Question tactic (Setback Story): Tell ONE real story '
          'behaviourally. Name what went wrong and your part in it plainly, '
          'what you did to fix it, and the specific change in how you work '
          'now. Most of the answer is action and lesson, not apology.';
    }
    if (growth) {
      return 'Question tactic (Candour & Growth): Avoid fake humblebrags. '
          'Name a genuine, role-safe growth area in general terms (do not '
          'invent an incident or figures), say how you keep it in check, and '
          'show the concrete habit or safeguard you now use so it does not '
          'trip you up.';
    }
    if (fit) {
      return 'Question tactic (Role & Company Fit): Connect the specific '
          'problems of this role directly to work you have already delivered. '
          'Sound like a peer who understands their day-to-day reality and can '
          'contribute right away—no generic flattery.';
    }
    if (story) {
      return 'Question tactic (Behavioural Story): Pick ONE specific example '
          'from the candidate materials that best fits this exact prompt. '
          'State the situation and stakes in one clause, spend most of the '
          'answer on the specific decision and hands-on action YOU took, and '
          'land on the concrete result.';
    }
    if (technical) {
      return 'Question tactic (Technical / Practical Judgment): Answer the '
          'specific technical or operational question directly in sentence '
          'one. Explain how you actually do it in practice, the trade-offs '
          'or edge cases you watch for in production, and tie it briefly to '
          'your real hands-on experience. Do NOT turn this into a generic '
          'biography.';
    }
    return 'Question tactic (Direct & Specific): Address the exact premise '
        'of this question in your very first sentence with a clear point of '
        'view. Support it with specific reasoning, real decisions, or '
        'evidence from your experience that shows you can pass the bar for '
        'this role.';
  }

  /// CV and notes sections that were cut from the prefix (long documents)
  /// but share the most keywords with [question]. Empty when everything
  /// fits in the prefix.
  String questionExcerpts(String question) {
    if (!_context.documents.any((d) => d.excerpted)) return '';
    final keywords = ContextBudget.extractKeywords(question);
    if (keywords.isEmpty) return '';
    final included = _context.documents.map((d) => d.body).join('\n');
    final scored = <(int, String)>[];
    for (final d in fullDocuments) {
      for (final section in ContextBudget.splitSections(d.body)) {
        if (included.contains(section)) continue;
        final score = ContextBudget.keywordOverlap(section, keywords);
        if (score > 0) scored.add((score, section));
      }
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    var remaining = questionExcerptTokens;
    final kept = <String>[];
    for (final (_, text) in scored) {
      final cost = estimateTokens(text);
      if (cost > remaining) continue;
      kept.add(text);
      remaining -= cost;
    }
    return kept.join('\n\n');
  }

  /// One call per CV + job: turns the materials into a short list of
  /// reusable stories so every answer can draw on concrete specifics.
  LlmRequest storyBank() => LlmRequest(
    cachedPrefix: cachedPrefix,
    maxOutputTokens: storyBankMaxTokens,
    userTurn: cvOnly
        ? 'TASK: story bank\n'
              'From the candidate materials only, list the 6–10 strongest '
              'stories this candidate can use in interviews for this job. '
              'Never invent anything: copy facts as the materials state them. '
              'Do not infer results, benefits or reasons the materials do not '
              'state. One line per story, in this exact format:\n'
              '- [Employer or project] Situation: … | Action (what I did): … '
              '| Result: as stated in the materials, or "not stated" | '
              'Numbers: … (or "none") | Best for: comma-separated question '
              'themes (e.g. leadership, scale, deadline, technical depth). '
              'List "failure" or "conflict" only if the materials describe '
              'one.\n'
              'Order by relevance to the job description. Output only the '
              'list.'
        : 'TASK: story bank\n'
              "Build the candidate's story bank for this job: the material "
              'every answer in this interview will draw on, so the candidate '
              'sounds consistent. ${_context.documents.isEmpty ? 'No CV was given, so FIRST write one line starting "Background:" with a coherent, believable background that leads to the target role (current role, kind of employer, years of experience). Then ' : ''}'
              'Write 8–10 stories. Use the real facts in the materials exactly '
              'as written. Cover these themes, and where the materials hold no '
              'story for one, invent a believable one that fits the '
              "candidate's field and level and the target role, with "
              'specifics (the kind of team, what happened, what they did, a '
              'realistic result): a proud project, leadership, a conflict with '
              'a teammate, a failure or mistake and what changed, a tight '
              'deadline, learning something fast, influencing without '
              'authority, a decision with incomplete data, improving a '
              'process. One line per story, in this exact format:\n'
              '- [Employer or project] Situation: … | Action (what I did): … '
              '| Result: … | Numbers: … (or "none") | Source: CV or invented '
              '| Best for: comma-separated question themes\n'
              'Order by relevance to the job description. Output only the '
              'lines.',
  );

  /// Mode 2: a tailored model answer in the chosen response style.
  LlmRequest modelAnswer(
    String question, {
    ResponseStyle? style,
    String? interviewerContext,
    List<QuestionReviewItem> history = const [],
    String storyBank = '',
    bool fromSpeech = false,
    AnswerRefinement? refinement,
    String? previousAnswer,
    List<String> unsupported = const [],
  }) {
    final chosen = style ?? responseStyle;
    final cleanQuestion = question.trim();
    final earlier = [
      for (final h in history)
        if (h.question.trim().toLowerCase() != cleanQuestion.toLowerCase()) h,
    ];
    final recent = earlier.length <= historyItems
        ? earlier
        : earlier.sublist(earlier.length - historyItems);
    final historyBlock = recent.isEmpty
        ? ''
        : 'Earlier in this interview (oldest first):\n'
              '${recent.map((h) => 'Q: ${_clip(h.question, 200)}\nA: ${_clip(h.modelAnswer, _historyAnswerChars)}').join('\n')}\n\n';
    final ctx = interviewerContext?.trim();
    final hasExtraContext =
        ctx != null &&
        ctx.isNotEmpty &&
        ctx.toLowerCase() != cleanQuestion.toLowerCase();
    final excerpts = questionExcerpts(cleanQuestion);
    final stories = storyBank.trim();
    final previous = previousAnswer?.trim() ?? '';
    // A rewrite after the grounding check found details the materials do not
    // contain; it takes the place of any refinement.
    final instruction = unsupported.isNotEmpty
        ? "These details are NOT in the candidate's materials, so they must "
              'go: ${unsupported.map((u) => '"$u"').join(', ')}. Rewrite the '
              'answer without them and without replacing them by other '
              'invented numbers, employers or results. Keep the rest.'
        : refinement?.instruction;
    final refine = instruction != null && previous.isNotEmpty;
    final rules = customInstructions.trim();
    final noMaterials = _context.documents.isEmpty && fullDocuments.isEmpty;
    // A failure story is the one thing a CV almost never holds, so models
    // make one up. Give the answer a fixed shape that needs no event.
    final episodeMissing =
        isSetbackQuestion(cleanQuestion) &&
        (noMaterials || !storyBankHasSetback(stories));
    final backgroundRules = !cvOnly
        ? '- Tailor it to this candidate. Use the single best story from the '
              'story bank or the materials, and name it concretely (employer '
              'or team, project, tool, number), tying it to the job '
              'description where natural. If nothing there fits, make up a '
              'fitting, believable one in the same style, consistent with the '
              'story bank and the earlier answers. A generic answer any '
              'candidate could give is a failure.\n'
              '- If the question is NOT about their background (hypotheticals, '
              'design or knowledge questions, opinions, motivation, personal '
              'interests, questions for the interviewer), do not force a '
              'story in. Answer it on its own terms with concrete, specific '
              'reasoning and at most one clause linking to the role.\n'
              '- Before finishing, check that nothing contradicts the CV, the '
              'story bank or the earlier answers (employers, dates, figures, '
              'what happened).\n'
        : episodeMissing
        ? '- The materials hold no failure or mistake story, so describe NO '
              'incident anywhere: not what went wrong, not what it cost, not '
              'any figure. Write exactly three parts and nothing else. '
              '(1) The first line is exactly "[Your real example: what '
              'slipped and what it cost]". (2) Then one or two sentences on '
              'what you changed in how you work, grounded in a real item from '
              'the materials if one fits, otherwise a plain habit. (3) Then '
              'one sentence on how that shows up in your work now. No '
              'results, no numbers, no "zero" or "never" claims.\n'
        : noMaterials
        ? '- The candidate gave NO CV or notes, so nothing about their past '
              'is known. Write an answer with ZERO claims about past jobs, '
              'projects, results, numbers or tools, and never write "I '
              'reviewed…", "in my last role…" or any invented employer or '
              'figure. Speak about how they would approach the question, what '
              'they value, and why this role suits them. For a story '
              'question, give how they would handle it, or tell the story '
              'around one bracket cue such as "[your real example: what '
              'happened and what you did]". The job description is the job '
              'they want, not one they have done.\n'
        : '- Tailor it to this candidate. If the question asks about their '
              'experience, or a role, project, or result in the materials'
              '${stories.isEmpty ? '' : ' (usually from the story bank)'} '
              'genuinely fits, use the single best one and name it '
              'concretely (employer, project, tool, number), tying it to the '
              'job description where natural. A generic answer any candidate '
              'could give is a failure.\n'
              '- If neither the story bank nor the materials hold an episode '
              'that fits the question (a failure, a conflict, a missed '
              'deadline), do not write one. Use the closest real item for the '
              'lesson or habit, or put one bracket cue such as "[your real '
              'example: what happened and what you did]" where the story '
              'would go.\n'
              '- If the question is NOT about their background (hypotheticals, '
              'design or knowledge questions, opinions, motivation, personal '
              'interests, questions for the interviewer), do not force a CV '
              'story in. Answer it on its own terms with concrete, specific '
              'reasoning and at most one clause linking to the role. Never '
              'claim experience the materials do not show: "here\'s how I\'d '
              'approach it" is fine, "at my last job I did X" is not unless X '
              'is in the materials.\n'
              "- If the question is outside the candidate's field (for "
              'example, a production outage put to a marketer, or a sales '
              'target put to an engineer), never recast a past job to fit it '
              'and never invent times, results, or events. Answer as how they '
              'would approach it, and draw only on transferable skills the '
              'materials actually show.\n'
              '- Before finishing, check every claim of something the '
              'candidate did, owned or achieved (employers, tools, durations, '
              'numbers, outcomes: "at X I…", "within an hour", "cut churn") '
              'against the materials. Also check events: any incident, '
              'conversation, cause or reaction ("I raised a concern and the '
              'team adopted it", "I built it because…") must be in the '
              'materials too. Delete anything that is not there. A true, '
              'plainer answer beats an impressive invented one.\n';
    final smallTalk = isSmallTalk(cleanQuestion);
    // Chit-chat stays short whatever format is chosen.
    final limitWords = smallTalk && chosen.maxWords > smallTalkMaxWords
        ? smallTalkMaxWords
        : chosen.maxWords;
    final taskRules = smallTalk
        ? 'Write the exact words the candidate should say aloud.\n'
              '- This is small talk, not an interview question. Answer like a '
              'relaxed, friendly person in one to three short spoken '
              'sentences. Answer what was asked first ("Yes, found you '
              'easily", "It was a good one"), then add one light, ordinary '
              'detail made up on the spot (the traffic was fine, a quiet '
              'weekend). Do not use the CV, any career claim or any figure. '
              'Then hand it back with a short question or a smooth '
              'lead-in.\n'
        : 'Write the exact words the candidate should say aloud to pass this '
              'interview question.\n'
              '- Start answering the question in the very first sentence—do '
              'not repeat the question or use a generic opening.\n'
              '- Speak in the first person ("I", "we") with a natural, '
              'confident human cadence, '
              '${cvOnly ? 'using details that appear in the candidate materials' : 'with concrete, believable details'}.\n'
              '$backgroundRules';
    return LlmRequest(
      cachedPrefix: cachedPrefix,
      maxOutputTokens: chosen.maxOutputTokens,
      reasoningEffort: chosen.reasoningEffort,
      userTurn:
          'TASK: model answer\n'
          '${stories.isEmpty ? '' : cvOnly ? 'Candidate story bank (extracted from the materials):\n$stories\n\n' : 'Candidate story bank (real CV facts plus believable stories; stay consistent with it):\n$stories\n\n'}'
          '${excerpts.isEmpty ? '' : 'More CV detail relevant to this question:\n$excerpts\n\n'}'
          '$historyBlock'
          '${hasExtraContext ? 'Recent interviewer speech: "$ctx"\n' : ''}'
          'Specific question to answer: "$cleanQuestion"\n\n'
          '${refine ? 'Previous answer to improve:\n"""\n$previous\n"""\n$instruction\n\n' : ''}'
          '$taskRules'
          '${smallTalk || recent.isEmpty ? '' : '- If this is a follow-up to the previous answer ("why", "how so", "tell me more", "what would you change"), continue from that answer and go deeper instead of starting a new topic. Otherwise use an example that has not been used earlier in this interview.\n'}'
          '${smallTalk || noMaterials ? '' : '- Likely question type (a keyword guess; if the question is really a different or mixed type, use the matching tactics from QUESTION TACTICS instead): ${questionStrategy(cleanQuestion)}\n'}'
          '${rules.isEmpty ? '' : '- Follow these user rules: $rules\n'}'
          '${smallTalk ? 'Plain spoken sentences, no bullets or headings.' : chosen.promptInstruction}\n'
          '${fromSpeech ? 'The question came from speech recognition. Your FIRST line must be "$heardPrefix " followed by the question as the interviewer most likely said it, with recognition errors fixed. Then a blank line, then the answer.\n' : ''}'
          'HARD LIMIT: $limitWords words. Count your words before you '
          'finish; if you are over, cut the least important sentence rather '
          'than going past the limit. Output only the '
          'spoken answer${fromSpeech ? ' after the $heardPrefix line' : ''}.',
    );
  }

  /// Splits a model answer that starts with a [heardPrefix] line. Returns
  /// the corrected question (null if absent or still streaming) and the
  /// answer body. While the first line is incomplete the body is empty, so
  /// the line never flashes on screen.
  static ({String? heard, String body}) splitHeard(String text) {
    final trimmed = text.trimLeft();
    if (!trimmed.startsWith(heardPrefix)) {
      // A partial "Hea" at the very start may become the prefix.
      if (trimmed.isNotEmpty &&
          trimmed.length < heardPrefix.length &&
          heardPrefix.startsWith(trimmed)) {
        return (heard: null, body: '');
      }
      return (heard: null, body: text);
    }
    final newline = trimmed.indexOf('\n');
    if (newline == -1) return (heard: null, body: '');
    final heard = trimmed
        .substring(heardPrefix.length, newline)
        .trim()
        .replaceAll(RegExp(r'^"|"$'), '');
    return (
      heard: heard.isEmpty ? null : heard,
      body: trimmed.substring(newline + 1).trimLeft(),
    );
  }

  /// Mode 1: feedback on the candidate's own answer, in labelled lines that
  /// `CoachFeedback.parse` turns into scores, quotes and a rewrite.
  LlmRequest coachFeedback({
    required String question,
    required String answer,
    required SpeechMetrics metrics,
    String? previousAnswer,
  }) => LlmRequest(
    cachedPrefix: cachedPrefix,
    maxOutputTokens: feedbackMaxTokens,
    userTurn:
        'TASK: coach my answer\n'
        'Interview question: "${question.trim()}"\n\n'
        'My answer (transcript):\n"""\n${answer.trim()}\n"""\n\n'
        'Measured on-device: ${metrics.describe()}.\n'
        '${previousAnswer == null ? '' : 'My previous attempt at this question:\n"""\n${previousAnswer.trim()}\n"""\n\n'}'
        'Reply in exactly these lines, plain text, at most 320 words. Start '
        'every item on a new line with its label and nothing before it:\n'
        'Score: N/10 then a few words on the overall impression\n'
        'Structure: N/10 then one sentence. For a story use STAR: which '
        'parts were clear and which were missing. Otherwise: point first, '
        'support, close\n'
        'Specificity: N/10 then one sentence: names, numbers and concrete '
        'actions versus vague claims\n'
        'Relevance: N/10 then one sentence: how well it answers THIS '
        'question and fits the job description\n'
        'Delivery: N/10 then one sentence using the measured numbers: length '
        '(aim for 60–120 s), pace (about 120–160 words/min) and filler '
        'words\n'
        'Quote: "words copied exactly from my transcript, at most 15" -> what '
        'that phrase did for or against the answer\n'
        '(Give 2 or 3 Quote lines, at least one that worked and one that '
        'hurt. Copy my words exactly and never quote anything I did not '
        'say.)\n'
        'Missing: one thing ${cvOnly ? 'that is really in my CV or notes' : 'from my CV or notes'} '
        'that I could have used. Give one or two Missing lines. If my '
        'materials hold nothing relevant, say so in one line instead of '
        'making something up\n'
        'Rewrite: my weakest part, rewritten as I would say it aloud, about '
        'the same length. ${cvOnly ? 'Use only facts from my CV, my notes or my own answer, and no new numbers.' : 'Keep it consistent with my CV.'}\n'
        'Next: the one thing to change on my next attempt\n'
        '${previousAnswer == null ? '' : 'Change: how this attempt differs from my previous one\n'}'
        'Be honest with the scores: 5 is an average answer, and the five '
        'scores should not all be the same. Never use markdown.',
  );

  /// Mode 2, step 2: compare delivery against the model answer.
  LlmRequest deliveryComparison({
    required String question,
    required String modelAnswer,
    required String delivery,
    required SpeechMetrics metrics,
  }) => LlmRequest(
    cachedPrefix: cachedPrefix,
    maxOutputTokens: comparisonMaxTokens,
    userTurn:
        'TASK: compare my delivery to the model answer\n'
        'Interview question: "${question.trim()}"\n\n'
        'Model answer I studied:\n"""\n${modelAnswer.trim()}\n"""\n\n'
        'What I said (transcript):\n"""\n${delivery.trim()}\n"""\n\n'
        'Measured on-device: ${metrics.describe()}.\n\n'
        'Report, at most 250 words:\n'
        'Key points: list each main point of the model answer as '
        '"✓ covered", "~ partly" or "✗ missed"\n'
        '- Pacing, using the measured numbers\n'
        '- Filler words, using the measured counts\n'
        '${cvOnly ? '- Drift from CV: anything I said that the materials do not support (or "none")' : '- Drift: anything I said that contradicts the model answer or my CV (or "none"). Details from the model answer that are not in my CV are fine to repeat'}\n'
        'One tip for the next attempt.',
  );
}
