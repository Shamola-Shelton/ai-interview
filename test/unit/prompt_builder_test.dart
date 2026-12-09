import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/prompt_builder.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/speech_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final context = const ContextBudget().apply(
    documents: [
      const SourceDocument(
        title: 'My CV',
        kind: 'cv',
        body: 'Led a migration to Postgres at Acme.',
      ),
      const SourceDocument(title: 'Notes', kind: 'prep', body: 'Use STAR.'),
    ],
    jobDescription: 'Senior backend engineer',
  );
  final builder = PromptBuilder(
    candidateName: 'Sam',
    targetRole: 'Backend Engineer',
    context: context,
  );
  // "Only use facts from my CV": nothing about the candidate is invented.
  final strict = PromptBuilder(
    candidateName: 'Sam',
    targetRole: 'Backend Engineer',
    context: context,
    cvOnly: true,
  );
  final metrics = SpeechMetrics.analyze('a b c', Duration.zero);

  test('prefix carries CV, notes, job description and rules', () {
    final p = builder.cachedPrefix;
    expect(p, contains('Led a migration to Postgres'));
    expect(p, contains('Use STAR.'));
    expect(p, contains('Senior backend engineer'));
    expect(p, contains('Name: Sam'));
    expect(p, contains('never contradict them'));
    expect(p, contains('rehearsal'));
  });

  test('prefix is identical across different requests (cacheable)', () {
    final a = builder.modelAnswer('Why us?');
    final b = builder.coachFeedback(
      question: 'Tell me about yourself',
      answer: 'I am an engineer',
      metrics: metrics,
    );
    expect(a.cachedPrefix, builder.cachedPrefix);
    expect(b.cachedPrefix, a.cachedPrefix);
  });

  test('every request has a hard output cap', () {
    expect(
      builder.modelAnswer('q', style: ResponseStyle.brief).maxOutputTokens,
      ResponseStyle.brief.maxOutputTokens,
    );
    expect(
      builder.modelAnswer('q', style: ResponseStyle.short).maxOutputTokens,
      ResponseStyle.short.maxOutputTokens,
    );
    expect(
      builder
          .modelAnswer('q', style: ResponseStyle.longParagraphs)
          .maxOutputTokens,
      PromptBuilder.modelAnswerMaxTokens,
    );
    expect(
      builder
          .coachFeedback(question: 'q', answer: 'a', metrics: metrics)
          .maxOutputTokens,
      PromptBuilder.feedbackMaxTokens,
    );
    expect(
      builder
          .deliveryComparison(
            question: 'q',
            modelAnswer: 'm',
            delivery: 'd',
            metrics: metrics,
          )
          .maxOutputTokens,
      PromptBuilder.comparisonMaxTokens,
    );
  });

  test('coach prompt includes question, answer, metrics and STAR', () {
    final m = SpeechMetrics.analyze(
      'Um so I built a thing',
      const Duration(seconds: 10),
    );
    final r = builder.coachFeedback(
      question: 'Describe a project',
      answer: 'Um so I built a thing',
      metrics: m,
    );
    expect(r.userTurn, contains('Describe a project'));
    expect(r.userTurn, contains('Um so I built a thing'));
    expect(r.userTurn, contains('words/min'));
    expect(r.userTurn, contains('STAR'));
    expect(r.userTurn, isNot(contains('previous attempt')));
  });

  test('retry prompt includes the previous attempt', () {
    final r = builder.coachFeedback(
      question: 'q',
      answer: 'better',
      metrics: metrics,
      previousAnswer: 'first try',
    );
    expect(r.userTurn, contains('first try'));
    expect(r.userTurn, contains('\nChange: how this attempt differs'));
  });

  group('coach feedback format', () {
    final plain = builder.coachFeedback(
      question: 'Describe a project',
      answer: 'I built a thing',
      metrics: metrics,
    );

    test('asks for every labelled line the app reads', () {
      for (final label in const [
        'Score',
        'Structure',
        'Specificity',
        'Relevance',
        'Delivery',
        'Quote',
        'Missing',
        'Rewrite',
        'Next',
      ]) {
        expect(plain.userTurn, contains('\n$label:'), reason: label);
      }
    });

    test('the Change line only appears with a previous attempt', () {
      expect(plain.userTurn, isNot(contains('\nChange:')));
    });

    test('quotes must be exact words from the transcript', () {
      expect(plain.userTurn, contains('copied exactly from my transcript'));
      expect(plain.userTurn, contains('never quote anything I did not say'));
    });

    test('grounded mode limits the rewrite to real facts', () {
      final grounded = strict.coachFeedback(
        question: 'q',
        answer: 'a',
        metrics: metrics,
      );
      expect(grounded.userTurn, contains('no new numbers'));
      expect(grounded.userTurn, contains('really in my CV or notes'));
      expect(plain.userTurn, isNot(contains('no new numbers')));
    });

    test('the labels it asks for are the ones the parser reads', () {
      final reply = [
        for (final l in const [
          'Score: 6/10 ok',
          'Structure: 6/10 ok',
          'Quote: "I built" -> ok',
          'Rewrite: I built it.',
        ])
          l,
      ].join('\n');
      expect(CoachFeedback.parse(reply).isStructured, isTrue);
    });
  });

  test('comparison prompt has model answer, delivery and drift check', () {
    final r = strict.deliveryComparison(
      question: 'q',
      modelAnswer: 'MODEL TEXT',
      delivery: 'SPOKEN TEXT',
      metrics: metrics,
    );
    expect(r.userTurn, contains('MODEL TEXT'));
    expect(r.userTurn, contains('SPOKEN TEXT'));
    expect(r.userTurn, contains('Drift from CV'));
    expect(r.userTurn, contains('covered'));
  });

  test('model answer supports brief, long paragraphs, short, bullets and other forms', () {
    for (final style in ResponseStyle.values) {
      final r = builder.modelAnswer('Why us?', style: style);
      expect(r.userTurn, contains(style.promptInstruction));
    }
    expect(
      builder.modelAnswer('Why us?', style: ResponseStyle.brief).userTurn,
      contains('Response format: Brief'),
    );
    expect(
      builder
          .modelAnswer('Why us?', style: ResponseStyle.longParagraphs)
          .userTurn,
      contains('Response format: Long paragraphs'),
    );
    expect(
      builder.modelAnswer('Why us?', style: ResponseStyle.short).userTurn,
      contains('Response format: Short'),
    );
    expect(
      builder.modelAnswer('Why us?', style: ResponseStyle.bullets).userTurn,
      contains('Response format: Bullets'),
    );
    expect(
      builder.modelAnswer('Why us?', style: ResponseStyle.star).userTurn,
      contains('Response format: STAR'),
    );
    expect(
      builder.modelAnswer('Why us?', style: ResponseStyle.outline).userTurn,
      contains('Response format: Outline'),
    );
  });

  test(
    'model answer adapts tactics to the specific question and custom rules',
    () {
      final withRules = PromptBuilder(
        candidateName: 'Sam',
        targetRole: 'Backend Engineer',
        context: context,
        customInstructions:
            'Always use simple English and mention reliability.',
      );
      expect(
        withRules.cachedPrefix,
        contains('Always use simple English and mention reliability.'),
      );
      final intro = withRules.modelAnswer('Tell me about yourself');
      expect(intro.userTurn, contains('Question tactic (Introduction)'));
      expect(
        intro.userTurn,
        contains('Always use simple English and mention reliability.'),
      );

      final behavioural = withRules.modelAnswer(
        'Tell me about a time a migration went wrong',
        interviewerContext: 'We run high-traffic databases. Tell me about a time a migration went wrong',
      );
      expect(
        behavioural.userTurn,
        // "went wrong" makes it a setback story, not a generic one.
        contains('Question tactic (Setback Story)'),
      );
      expect(behavioural.userTurn, contains('We run high-traffic databases.'));

      final technical = withRules.modelAnswer(
        'How do you design an idempotent API?',
      );
      expect(
        technical.userTurn,
        contains('Question tactic (Technical / Practical Judgment)'),
      );

      final weakness = withRules.modelAnswer('What is your biggest weakness?');
      expect(weakness.userTurn, contains('Question tactic (Candour & Growth)'));
    },
  );

  test('model answer carries earlier questions for follow-ups', () {
    final first = builder.modelAnswer('Why us?');
    expect(first.userTurn, isNot(contains('Earlier in this interview')));
    expect(first.userTurn, contains('Tailor it to this candidate'));
    expect(first.userTurn, contains('NOT about their background'));
    final strictTurn = strict.modelAnswer('Why us?').userTurn;
    expect(strictTurn, contains('Never claim experience'));
    expect(strictTurn, contains("outside the candidate's field"));
    expect(
      first.userTurn,
      contains('HARD LIMIT: ${ResponseStyle.short.maxWords} words'),
    );

    final followUp = builder.modelAnswer(
      'Why did you choose that?',
      history: [
        for (var i = 0; i < 5; i++)
          QuestionReviewItem(question: 'Question $i', modelAnswer: 'Answer $i'),
        const QuestionReviewItem(
          question: 'why did you choose that?',
          modelAnswer: 'OLD ATTEMPT',
        ),
      ],
    );
    expect(followUp.userTurn, contains('Q: Question 4\nA: Answer 4'));
    expect(followUp.userTurn, isNot(contains('Question 1')));
    expect(followUp.userTurn, isNot(contains('OLD ATTEMPT')));
    expect(followUp.userTurn, contains('follow-up'));
    expect(followUp.cachedPrefix, builder.cachedPrefix);
  });

  test('mixed and setback questions get the setback tactic', () {
    expect(
      PromptBuilder.questionStrategy('Explain a time you failed'),
      contains('Setback Story'),
    );
    expect(
      PromptBuilder.questionStrategy('What is your biggest weakness?'),
      contains('Candour & Growth'),
    );
    expect(builder.cachedPrefix, contains('QUESTION TACTICS'));
    expect(
      builder.modelAnswer('Why us?').userTurn,
      contains('a different or mixed type'),
      reason: 'the regex guess is a hint, not a rule',
    );
  });

  test('long styles use medium reasoning, short ones low', () {
    expect(
      builder.modelAnswer('q', style: ResponseStyle.star).reasoningEffort,
      ReasoningEffort.medium,
    );
    expect(
      builder.modelAnswer('q', style: ResponseStyle.brief).reasoningEffort,
      ReasoningEffort.low,
    );
  });

  test('question-specific CV sections are added when the CV was cut', () {
    final cv = [
      'SUMMARY\nBackend engineer focused on payments and billing systems.',
      for (var i = 0; i < 40; i++)
        'Project $i\nWorked on billing reports and invoice exports number $i.',
      'KUBERNETES\nMigrated forty services onto Kubernetes clusters with Helm.',
    ].join('\n\n');
    final source = SourceDocument(title: 'CV', kind: 'cv', body: cv);
    final ctx = const ContextBudget(
      maxTokens: 250,
      maxJobTokens: 20,
    ).apply(documents: [source], jobDescription: 'billing invoice reports');
    expect(ctx.anyExcerpted, isTrue);
    expect(ctx.documents.single.body, isNot(contains('Helm')));
    final b = PromptBuilder(
      candidateName: 'Sam',
      targetRole: 'Engineer',
      context: ctx,
      fullDocuments: [source],
    );
    final r = b.modelAnswer('How have you used Kubernetes and Helm?');
    expect(r.userTurn, contains('More CV detail relevant to this question'));
    expect(r.userTurn, contains('Migrated forty services onto Kubernetes'));
    expect(r.cachedPrefix, b.cachedPrefix);
    expect(builder.questionExcerpts('Kubernetes'), isEmpty);
  });

  test('story bank, refinement and heard-line instructions', () {
    final r = builder.modelAnswer(
      'tel me about yorself',
      storyBank: '- [Acme] Situation: x',
      fromSpeech: true,
      refinement: AnswerRefinement.differentExample,
      previousAnswer: 'OLD ANSWER',
    );
    expect(r.userTurn, contains('story bank'));
    expect(r.userTurn, contains('- [Acme] Situation: x'));
    expect(r.userTurn, contains('OLD ANSWER'));
    expect(r.userTurn, contains('DIFFERENT role'));
    expect(r.userTurn, contains(PromptBuilder.heardPrefix));
    expect(builder.storyBank().userTurn, contains('TASK: story bank'));
  });

  test('splitHeard separates the corrected question from the answer', () {
    expect(PromptBuilder.splitHeard('Hea').body, '');
    expect(PromptBuilder.splitHeard('Heard: Tell me ab').body, '');
    final done = PromptBuilder.splitHeard(
      'Heard: "Tell me about yourself"\n\nI build payment systems.',
    );
    expect(done.heard, 'Tell me about yourself');
    expect(done.body, 'I build payment systems.');
    expect(PromptBuilder.splitHeard('Hello there').body, 'Hello there');
  });

  test('small talk is recognised and answered like a person, not from the CV', () {
    for (final q in [
      'How was your day?',
      "How's your day going?",
      'how are you?',
      'Hi, how are you doing today?',
      'Did you find us okay?',
      'How was the traffic?',
      'How was your weekend?',
      'Any plans for the weekend?',
      'How have you been?',
      'Can I get you some water?',
    ]) {
      expect(PromptBuilder.isSmallTalk(q), isTrue, reason: q);
    }
    for (final q in [
      'Tell me about yourself',
      'How was your experience at Acme?',
      'How are you going to handle a migration?',
      'How is your team structured?',
      'Why us?',
    ]) {
      expect(PromptBuilder.isSmallTalk(q), isFalse, reason: q);
    }

    final r = builder.modelAnswer(
      'How was your day?',
      style: ResponseStyle.longParagraphs,
    );
    expect(r.userTurn, contains('This is small talk'));
    expect(r.userTurn, contains('add one light, ordinary'));
    expect(r.userTurn, contains('HARD LIMIT: ${PromptBuilder.smallTalkMaxWords} words'));
    expect(r.userTurn, isNot(contains('Tailor it to this candidate')));
    expect(r.userTurn, isNot(contains('Likely question type')));
    expect(
      r.userTurn,
      isNot(contains(ResponseStyle.longParagraphs.promptInstruction)),
      reason: 'chit-chat is not formatted as an essay',
    );
    expect(builder.cachedPrefix, contains('Small talk'));
    expect(r.userTurn, contains('Answer what was asked first'));
    expect(builder.cachedPrefix, contains('Keep invented figures modest'));
  });

  test('by default the AI may invent details, anchored on the CV', () {
    final p = builder.cachedPrefix;
    expect(p, contains('strongest possible answers'));
    expect(p, contains('real employers, titles, dates, tools and figures'));
    expect(p, contains('invent'));
    expect(p, contains('never use bracketed placeholders'));
    expect(p, contains('Stay consistent'));
    expect(p, isNot(contains('ONLY from the CANDIDATE DOCUMENTS')));

    final turn = builder
        .modelAnswer('Tell me about a time you failed')
        .userTurn;
    expect(turn, contains('make up a fitting, believable one'));
    expect(turn, contains('nothing contradicts the CV'));
    expect(turn, isNot(contains('describe NO incident')));
    expect(turn, isNot(contains('[Your real example')));
  });

  test('with no CV the AI invents one background and keeps to it', () {
    final noCv = PromptBuilder(
      candidateName: 'Sam',
      targetRole: 'Generalist',
      context: const ContextBudget().apply(
        documents: [],
        jobDescription: 'Image reviewer for an e-commerce team',
      ),
    );
    expect(noCv.cachedPrefix, contains('Invent one coherent, believable'));
    final bank = noCv.storyBank().userTurn;
    expect(bank, contains('FIRST write one line starting "Background:"'));
    expect(bank, contains('a failure or mistake'));
    expect(bank, contains('Source: CV or invented'));
    final turn = noCv.modelAnswer('Tell me about yourself').userTurn;
    expect(turn, isNot(contains('ZERO claims')));
    expect(turn, contains('Tailor it to this candidate'));
    // With a CV the bank is built on it and does not invent a background.
    expect(builder.storyBank().userTurn, isNot(contains('Background:')));
  });

  test('the job description is never treated as the candidate history', () {
    expect(strict.cachedPrefix, contains('APPLYING for'));
    expect(strict.cachedPrefix, contains('never what the candidate has done'));
    expect(strict.cachedPrefix, contains('ONLY from the CANDIDATE DOCUMENTS'));
  });

  test('with no CV the task forbids claims about the past', () {
    final noCv = PromptBuilder(
      candidateName: 'Sam',
      targetRole: 'Generalist',
      context: const ContextBudget().apply(
        documents: [],
        jobDescription: 'Image reviewer for an e-commerce team',
      ),
      cvOnly: true,
    );
    expect(noCv.cachedPrefix, contains('history is unknown'));
    final turn = noCv.modelAnswer('Tell me about yourself').userTurn;
    expect(turn, contains('NO CV or notes'));
    expect(turn, contains('ZERO claims about past jobs'));
    expect(turn, contains('not one they have done'));
    expect(
      turn,
      isNot(contains('Tailor it to this candidate')),
      reason: 'the push for CV specifics would invite invention',
    );
  });

  test('a failure question without a failure in the materials gets a shape', () {
    expect(PromptBuilder.isSetbackQuestion('Tell me about a time you failed'), isTrue);
    expect(PromptBuilder.isSetbackQuestion('What is your biggest weakness?'), isFalse);
    expect(PromptBuilder.isSetbackQuestion('Why us?'), isFalse);

    final noEpisode = strict.modelAnswer(
      'Tell me about a time you failed',
      storyBank: '- [Acme] Situation: x | Best for: leadership, scale',
    );
    expect(noEpisode.userTurn, contains('describe NO incident'));
    expect(noEpisode.userTurn, contains('[Your real example'));

    final hasEpisode = strict.modelAnswer(
      'Tell me about a time you failed',
      storyBank: '- [Acme] Situation: outage | Best for: failure, lessons',
    );
    expect(hasEpisode.userTurn, isNot(contains('describe NO incident')));
    expect(hasEpisode.userTurn, contains('Tailor it to this candidate'));
  });

  test('a rewrite names the details that must go', () {
    final r = builder.modelAnswer(
      'Why us?',
      previousAnswer: 'I cut latency by 40%.',
      unsupported: ['40%', 'to zero'],
    );
    expect(r.userTurn, contains('"40%", "to zero"'));
    expect(r.userTurn, contains('NOT in the candidate'));
    expect(r.userTurn, contains('I cut latency by 40%.'));
  });

  test('story bank keeps results as stated, never inferred', () {
    final t = strict.storyBank().userTurn;
    expect(t, contains('Do not infer'));
    expect(t, contains('not stated'));
  });

  test('missing materials are stated, not invented', () {
    final p = PromptBuilder.buildPrefix(
      candidateName: '',
      targetRole: '',
      context: const ContextBudget().apply(documents: [], jobDescription: ''),
    );
    expect(p, contains('(not given)'));
    expect(p, contains('(none provided'));
  });

  test('excerpted documents are labelled', () {
    final ctx = const ContextBudget(maxTokens: 30, maxJobTokens: 5).apply(
      documents: [
        SourceDocument(
          title: 'Long',
          kind: 'cv',
          body: List.generate(
            30,
            (i) => 'Paragraph $i about topics.\n',
          ).join('\n'),
        ),
      ],
      jobDescription: 'topics',
    );
    expect(
      PromptBuilder.buildPrefix(
        candidateName: 'A',
        targetRole: 'B',
        context: ctx,
      ),
      contains('relevant excerpts'),
    );
  });

  test('coach feedback names the question type and its target length', () {
    final req = builder.coachFeedback(
      question: 'Tell me about a time you led a team.',
      answer: 'I led a team.',
      metrics: metrics,
    );
    expect(req.userTurn, contains('Question type'));
    expect(req.userTurn, contains('Behavioural story'));
    expect(req.userTurn, contains('STAR'));
    expect(req.userTurn, contains('aim for 90–120 s'));
    expect(req.tier, LlmTier.quality);
    expect(builder.modelAnswer('q').tier, LlmTier.fast);
  });
}
