import 'package:ai_interview/billing/usage_client.dart';
import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/practice_language.dart';
import 'package:ai_interview/session/listening_pipeline.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:ai_interview/transcription/speech_recognizer.dart';
import 'package:ai_interview/vad/energy_vad.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/billing_fakes.dart';
import '../support/fakes.dart';
import '../support/telemetry_fakes.dart';
import '../support/tone.dart';

void main() {
  late AppDatabase db;
  late FakeLlm llm;
  late CountingCue cue;
  late int profileId;
  late int jobId;
  late SessionEngine engine;
  final states = <SessionViewState>[];

  setUp(() async {
    db = memoryDb();
    llm = FakeLlm();
    cue = CountingCue();
    states.clear();
    final seeded = await seedProfile(db);
    profileId = seeded.profileId;
    jobId = seeded.jobId;
  });

  tearDown(() async {
    await engine.end();
    await db.close();
  });

  SessionEngine make(
    PracticeMode mode, {
    InputKind input = InputKind.typed,
    int cap = 10,
    bool cvOnly = false,
    PipelineFactory? pipeline,
    UsageClient? usage,
    Telemetry telemetry = const NoopTelemetry(),
    String? firstQuestion,
  }) {
    engine = SessionEngine(
      config: SessionConfig(
        profileId: profileId,
        jobId: jobId,
        mode: mode,
        input: input,
        questionCap: cap,
        cvOnly: cvOnly,
        firstQuestion: firstQuestion,
      ),
      db: db,
      llmFactory: (_) => llm,
      onChange: states.add,
      cue: cue,
      pipelineFactory: pipeline,
      usage: usage,
      telemetry: telemetry,
    );
    return engine;
  }

  group('Mode 1: answer, then coach (typed)', () {
    test('question -> your turn -> feedback streams -> review', () async {
      llm.respond('Score: 7/10 Good structure.');
      make(PracticeMode.coach);
      await engine.start();
      expect(engine.state.phase, SessionPhase.listening);

      await engine.submitTypedQuestion('Tell me about a time you led a team.');
      expect(engine.state.phase, SessionPhase.userTurn);
      expect(engine.state.question, contains('led a team'));
      expect(cue.plays, 1);
      expect(llm.requests, isEmpty, reason: 'no LLM call before answering');

      await engine.submitTypedAnswer('Um, I led a migration to Postgres.');
      expect(engine.state.phase, SessionPhase.review);
      expect(engine.state.output, 'Score: 7/10 Good structure. ');
      expect(engine.state.llmCalls, 1);

      // Streamed token by token, not delivered at once.
      final outputs = states.map((s) => s.output).where((o) => o.isNotEmpty);
      expect(outputs.toSet().length, greaterThan(2));

      final req = llm.requests.single;
      expect(req.userTurn, contains('led a team'));
      expect(req.userTurn, contains('Um, I led a migration'));
      expect(req.userTurn, contains('"um" ×1'));
      expect(req.cachedPrefix, contains('Led a migration to Postgres'));
      expect(req.cachedPrefix, contains('Senior backend engineer'));
      expect(req.maxOutputTokens, greaterThan(0));
    });

    test('another language reaches the prompt; speech is English only', () async {
      engine = SessionEngine(
        config: SessionConfig(
          profileId: profileId,
          jobId: jobId,
          mode: PracticeMode.coach,
          input: InputKind.mic,
          questionCap: 5,
          language: PracticeLanguage.french,
        ),
        db: db,
        llmFactory: (_) => llm,
        onChange: states.add,
      );
      await engine.start();
      expect(engine.state.notice, contains('English only'));
      expect(engine.state.notice, contains('French'));
      await engine.submitTypedQuestion('Why us?');
      await engine.submitTypedAnswer('Parce que la mission me plait beaucoup.');
      expect(llm.requests.single.cachedPrefix, contains('in French'));
    });

    test('a session can start on a question to practise again', () async {
      llm.respond('Score: 8/10 Better.');
      make(PracticeMode.coach, firstQuestion: '  Why us?  ');
      await engine.start();
      expect(engine.state.phase, SessionPhase.userTurn);
      expect(engine.state.question, 'Why us?');
      await engine.submitTypedAnswer('Because of the mission and team.');
      expect(engine.state.phase, SessionPhase.review);
    });

    test('a very short answer is not coached unless asked', () async {
      make(PracticeMode.coach);
      await engine.start();
      await engine.submitTypedQuestion('Why us?');
      await engine.submitTypedAnswer('Mission.');
      expect(engine.state.phase, SessionPhase.review);
      expect(engine.state.error, contains('only 1 word'));
      expect(llm.requests, isEmpty);
      llm.respond('Score: 2/10 Too short.');
      await engine.retryLlm();
      expect(llm.requests, hasLength(1));
      expect(engine.state.output, contains('2/10'));
    });

    test('a corrected transcript is saved and coached again', () async {
      llm
        ..respond('Score: 4/10 Unclear.')
        ..respond('Score: 7/10 Clear.');
      make(PracticeMode.coach);
      await engine.start();
      await engine.submitTypedQuestion('Why us?');
      await engine.submitTypedAnswer('I like the Mitchell and the team here.');
      await engine.correctAnswer('I like the mission and the team here.');
      expect(llm.requests, hasLength(2));
      expect(llm.requests.last.userTurn, contains('the mission and the team'));
      expect(llm.requests.last.userTurn, isNot(contains('previous attempt')));
      expect(engine.state.attempts, hasLength(1));
      expect(engine.state.attempts.single.score, 7);
      final q = (await db.watchQuestions(engine.sessionId!).first).single;
      final saved = (await db.watchAttempts(q.id).first).single;
      expect(saved.transcript, 'I like the mission and the team here.');
      expect(saved.feedback, contains('7/10'));
      // The same text again changes nothing.
      await engine.correctAnswer('I like the mission and the team here.');
      expect(llm.requests, hasLength(2));
    });

    test('attempt, answer and feedback are stored (text only)', () async {
      llm.respond('Nice.');
      make(PracticeMode.coach);
      await engine.start();
      await engine.submitTypedQuestion('Why do you want this job?');
      await engine.submitTypedAnswer('Because of the mission and team.');

      final questions = await db.watchQuestions(engine.sessionId!).first;
      expect(questions.single.source, 'typed');
      final attempts = await db.watchAttempts(questions.single.id).first;
      expect(attempts.single.transcript, 'Because of the mission and team.');
      expect(attempts.single.feedback.trim(), 'Nice.');
      expect(attempts.single.wordCount, 6);
      final session = await db.getSession(engine.sessionId!);
      expect(session!.llmCalls, 1);
    });

    test('retry gives a second attempt that references the first', () async {
      make(PracticeMode.coach);
      await engine.start();
      await engine.submitTypedQuestion('Describe your biggest failure.');
      await engine.submitTypedAnswer('First try answer, quite thin.');
      await engine.retry();
      expect(engine.state.phase, SessionPhase.userTurn);
      expect(engine.state.attemptNo, 2);
      await engine.submitTypedAnswer('Second try answer, much better.');

      expect(engine.state.attempts.map((a) => a.attemptNo), [1, 2]);
      expect(llm.requests.last.userTurn, contains('First try answer, quite thin.'));
      expect(llm.requests.last.userTurn, contains('Second try answer'));
      expect(engine.state.llmCalls, 2);
      final q = (await db.watchQuestions(engine.sessionId!).first).single;
      expect(await db.watchAttempts(q.id).first, hasLength(2));
    });

    test('question cap is enforced and surfaced', () async {
      make(PracticeMode.coach, cap: 1);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about yourself.');
      await engine.submitTypedAnswer('I am an engineer at Acme.');
      await engine.nextQuestion();
      expect(engine.state.capReached, isTrue);
      await engine.submitTypedQuestion('Why this company?');
      expect(engine.state.questionsAsked, 1);
      expect(engine.state.notice, contains('cap'));
      expect(engine.state.phase, SessionPhase.listening);
      expect(await db.countQuestions(engine.sessionId!), 1);
    });

    test('LLM failure shows an error and can be retried', () async {
      llm.failNext = const LlmException(LlmErrorKind.rateLimited, 'slow');
      make(PracticeMode.coach);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about yourself.');
      await engine.submitTypedAnswer('I am an engineer at Acme.');
      expect(engine.state.phase, SessionPhase.review);
      expect(engine.state.error, contains('busy'));
      expect(engine.state.canRetryLlm, isTrue);

      llm.respond('Recovered.');
      await engine.retryLlm();
      expect(engine.state.error, isNull);
      expect(engine.state.output.trim(), 'Recovered.');
      expect(engine.state.llmCalls, 2);
    });

    test('empty typed answers are ignored', () async {
      make(PracticeMode.coach);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about yourself.');
      await engine.submitTypedAnswer('   ');
      expect(engine.state.phase, SessionPhase.userTurn);
      expect(llm.requests, isEmpty);
    });
  });

  group('free practice time', () {
    test('the first heartbeat goes out before the first AI request', () async {
      final usage = FakeUsage(free(300));
      llm.respond('A good answer.');
      make(PracticeMode.model, usage: usage);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      expect(usage.calls.first, 'start');
      expect(engine.state.freeSecondsLeft, 300);
      expect(engine.state.premium, isFalse);
      expect(engine.state.paywall, isFalse);
      expect(engine.state.modelAnswer, contains('good answer'));
      // The counter survives the new-question reset of the view state.
      expect(engine.state.freeSecondsLeft, isNotNull);
    });

    test('a premium user has no countdown', () async {
      final usage = FakeUsage(premium());
      make(PracticeMode.model, usage: usage);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      expect(engine.state.premium, isTrue);
      expect(engine.state.freeSecondsLeft, isNull);
    });

    test('a free user who is already out of time gets the paywall', () async {
      make(PracticeMode.model, usage: FakeUsage(free(0)));
      await engine.start();
      await pumpEventQueue();
      expect(engine.state.paywall, isTrue);
      expect(engine.state.freeSecondsLeft, 0);
    });

    test('the backend refusing an answer raises the paywall', () async {
      llm.failNext = const LlmException(LlmErrorKind.paywall, 'used up');
      make(PracticeMode.model, usage: FakeUsage(free(200)));
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      expect(engine.state.paywall, isTrue);
      expect(engine.state.error, contains('free practice time'));
    });

    test('subscribing at the paywall lifts it', () async {
      final usage = FakeUsage(free(0));
      make(PracticeMode.model, usage: usage);
      await engine.start();
      await pumpEventQueue();
      expect(engine.state.paywall, isTrue);
      usage.current = premium();
      await engine.paywallClosed(premium: true);
      expect(engine.state.paywall, isFalse);
      expect(engine.state.premium, isTrue);
      expect(engine.state.freeSecondsLeft, isNull);
    });

    test('closing the paywall without subscribing changes nothing', () async {
      make(PracticeMode.model, usage: FakeUsage(free(0)));
      await engine.start();
      await pumpEventQueue();
      await engine.paywallClosed(premium: false);
      expect(engine.state.paywall, isTrue);
    });

    test('leaving the app and coming back opens a new heartbeat', () async {
      final usage = FakeUsage(free(300));
      make(PracticeMode.model, usage: usage);
      await engine.start();
      await pumpEventQueue();
      engine
        ..setForeground(foreground: false)
        ..setForeground(foreground: true);
      await pumpEventQueue();
      expect(usage.calls.where((c) => c == 'start'), hasLength(2));
    });

    test('a session without a usage client is not metered', () async {
      make(PracticeMode.model);
      await engine.start();
      expect(engine.state.freeSecondsLeft, isNull);
      expect(engine.state.paywall, isFalse);
    });
  });

  group('Mode 2: question, then model answer, review at end (typed)', () {
    test('question -> model answer -> next question -> end review', () async {
      llm
        ..respond('I led a Postgres migration at Acme.')
        ..respond('I enjoy solving distributed systems problems.');
      make(PracticeMode.model);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project you led.');

      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(
        engine.state.modelAnswer.trim(),
        'I led a Postgres migration at Acme.',
      );
      expect(engine.state.modelAnswerVisible, isTrue);
      expect(cue.plays, 0, reason: 'no delivery turn in Mode 2');
      expect(llm.requests.single.userTurn, contains('model answer'));
      expect(engine.state.llmCalls, 1);
      expect(engine.state.reviewItems, hasLength(1));

      // Tap Next question -> listens for the next question.
      await engine.nextQuestion();
      expect(engine.state.phase, SessionPhase.listening);
      expect(engine.state.reviewItems, hasLength(1));

      // Second question -> second model answer.
      await engine.submitTypedQuestion('Why backend engineering?');
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(
        engine.state.modelAnswer.trim(),
        'I enjoy solving distributed systems problems.',
      );
      expect(engine.state.llmCalls, 2);
      expect(engine.state.reviewItems, hasLength(2));

      // Review comes at the end of the session.
      await engine.finishSessionReview();
      expect(engine.state.phase, SessionPhase.review);
      expect(engine.state.reviewItems.map((i) => i.question), [
        'Tell me about a project you led.',
        'Why backend engineering?',
      ]);

      final qs = await db.watchQuestions(engine.sessionId!).first;
      expect(qs, hasLength(2));
      final a = (await db.watchAttempts(qs.first.id).first).single;
      expect(a.modelAnswer, contains('Postgres migration'));
    });

    test('in CV-only mode a figure not in the CV is rewritten once', () async {
      llm
        ..respond('At Acme I cut latency by 83%.')
        ..respond('At Acme I led the Postgres migration.');
      make(PracticeMode.model, cvOnly: true);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project you led.');

      expect(llm.requests, hasLength(2));
      final rewrite = llm.requests.last.userTurn;
      expect(rewrite, contains('"83%"'));
      expect(rewrite, contains('At Acme I cut latency by 83%.'));
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(
        engine.state.modelAnswer.trim(),
        'At Acme I led the Postgres migration.',
      );
      expect(engine.state.reviewItems.single.modelAnswer, isNot(contains('83')));
      expect(engine.state.llmCalls, 2);
      final qs = await db.watchQuestions(engine.sessionId!).first;
      final attempts = await db.watchAttempts(qs.single.id).first;
      expect(attempts.single.modelAnswer, isNot(contains('83')));
    });

    test('by default invented figures are kept, not rewritten', () async {
      llm.respond('At Acme I cut latency by 83%.');
      make(PracticeMode.model);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project you led.');
      expect(llm.requests, hasLength(1));
      expect(engine.state.modelAnswer, contains('83%'));
    });

    test('small talk may improvise details and is not rewritten', () async {
      llm.respond('Pretty good, thanks. I was up at 6:30 and traffic was light.');
      make(PracticeMode.model);
      await engine.start();
      await engine.submitTypedQuestion('How was your day?');
      expect(llm.requests, hasLength(1));
      expect(engine.state.modelAnswer, contains('traffic was light'));
    });

    test('a rewrite is not repeated and a bad one is still shown', () async {
      llm
        ..respond('I cut latency by 83%.')
        ..respond('I cut latency by 91%.');
      make(PracticeMode.model, cvOnly: true);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project you led.');
      expect(llm.requests, hasLength(2), reason: 'at most one rewrite');
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
    });

    test('the model answer can be hidden and shown again', () async {
      make(PracticeMode.model);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about yourself.');
      engine.toggleModelAnswer();
      expect(engine.state.modelAnswerVisible, isFalse);
      engine.toggleModelAnswer();
      expect(engine.state.modelAnswerVisible, isTrue);
    });

    test(
      'response style can be changed and retry regenerates in new style',
      () async {
        llm
          ..respond('Short answer.')
          ..respond('- Bullet 1\n- Bullet 2');
        make(PracticeMode.model);
        await engine.start();
        await engine.submitTypedQuestion('Describe a conflict you resolved.');
        expect(llm.requests.last.userTurn, contains('Response format: Short'));

        engine.setResponseStyle(ResponseStyle.bullets);
        expect(engine.state.responseStyle, ResponseStyle.bullets);
        await engine.retry();
        expect(engine.state.phase, SessionPhase.modelAnswerReady);
        expect(engine.state.modelAnswer.trim(), '- Bullet 1\n- Bullet 2');
        expect(
          llm.requests.last.userTurn,
          contains('Response format: Bullets'),
        );
        expect(engine.state.reviewItems, hasLength(1));
        expect(engine.state.attemptNo, 2);
      },
    );

    test(
      'refine regenerates from the previous answer; save stores it',
      () async {
        llm
          ..respond('First answer.')
          ..respond('Shorter answer.');
        make(PracticeMode.model);
        await engine.start();
        await engine.submitTypedQuestion('Tell me about a project you led.');
        await engine.refineModelAnswer(AnswerRefinement.shorter);
        expect(llm.requests.last.userTurn, contains('First answer.'));
        expect(llm.requests.last.userTurn, contains('40% shorter'));
        expect(engine.state.modelAnswer.trim(), 'Shorter answer.');
        expect(
          engine.state.reviewItems.single.modelAnswer.trim(),
          'Shorter answer.',
        );

        await engine.saveModelAnswer();
        expect(engine.state.answerSaved, isTrue);
        final saved = await db.watchSavedAnswers(jobId).first;
        expect(saved.single.answer, 'Shorter answer.');
      },
    );

    test(
      'spoken question: Heard line becomes the understood question',
      () async {
        llm.respond(
          'Heard: Tell me about yourself\n\nI build payment systems.',
        );
        make(PracticeMode.model);
        await engine.start();
        await engine.treatAsQuestion('tel me about yorself');
        expect(llm.requests.single.userTurn, contains('Heard:'));
        expect(engine.state.heardQuestion, 'Tell me about yourself');
        expect(engine.state.modelAnswer.trim(), 'I build payment systems.');
        expect(
          states.every((s) => !s.modelAnswer.contains('Heard:')),
          isTrue,
          reason: 'the Heard line never shows inside the answer',
        );
      },
    );

    test('story bank is built once and reused from the cache', () async {
      llm
        ..respond('- [Acme] Situation: migration')
        ..respond('Answer one.');
      engine = SessionEngine(
        config: SessionConfig(
          profileId: profileId,
          jobId: jobId,
          mode: PracticeMode.model,
          input: InputKind.typed,
          questionCap: 10,
          buildStoryBank: true,
        ),
        db: db,
        llmFactory: (_) => llm,
        onChange: states.add,
      );
      await engine.start();
      await pumpEventQueue();
      expect(llm.requests.first.userTurn, contains('TASK: story bank'));
      await engine.submitTypedQuestion('Tell me about a project you led.');
      expect(llm.requests.last.userTurn, contains('[Acme] Situation'));
      await engine.end();

      llm.respond('Answer two.');
      engine = SessionEngine(
        config: SessionConfig(
          profileId: profileId,
          jobId: jobId,
          mode: PracticeMode.model,
          input: InputKind.typed,
          questionCap: 10,
          buildStoryBank: true,
        ),
        db: db,
        llmFactory: (_) => llm,
        onChange: states.add,
      );
      await engine.start();
      await pumpEventQueue();
      final before = llm.requests.length;
      await engine.submitTypedQuestion('Why this job?');
      expect(llm.requests.length, before + 1, reason: 'no second story bank');
      expect(llm.requests.last.userTurn, contains('[Acme] Situation'));
    });

    test('model answer failure can be retried', () async {
      llm.failNext = const LlmException(LlmErrorKind.network, 'offline');
      make(PracticeMode.model);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about yourself.');
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(engine.state.error, contains('internet'));
      expect(engine.state.canRetryLlm, isTrue);
      llm.respond('Here is the answer.');
      await engine.retryLlm();
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(engine.state.modelAnswer.trim(), 'Here is the answer.');
    });
  });

  group('microphone path: audio -> question -> LLM', () {
    late ManualAudioSource audio;
    late ScriptedRecognizer recognizer;

    PipelineFactory factory() =>
        (_) async => ListeningPipeline(
          source: audio,
          vad: EnergyVad(),
          recognizer: recognizer,
        );

    setUp(() => audio = ManualAudioSource());

    test(
      'detects a spoken question, takes the answer, gives feedback',
      () async {
        recognizer = ScriptedRecognizer([
          'WELCOME TELL ME ABOUT A TIME YOU LED A TEAM',
          'UM SO I LED A MIGRATION TO POSTGRES',
        ]);
        llm.respond('Score: 8/10.');
        make(PracticeMode.coach, input: InputKind.mic, pipeline: factory());
        await engine.start();
        expect(engine.state.phase, SessionPhase.listening);
        expect(engine.state.usesMic, isTrue);

        // The interviewer speaks: live words appear before the sentence ends.
        await audio.feed(concat([silence(0.5), tone(1.5)]));
        expect(engine.state.livePartial, 'Welcome');
        expect(engine.state.phase, SessionPhase.listening);

        // ...and a short pause ends the sentence and triggers the question.
        await audio.feed(silence(1.2));
        expect(engine.state.phase, SessionPhase.userTurn);
        expect(engine.state.question, 'tell me about a time you led a team');
        expect(engine.state.livePartial, isEmpty);
        expect(cue.plays, 1);

        // Chime period, then the user's answer, then a pause.
        await audio.feed(concat([silence(1.0), tone(2.5)]));
        expect(engine.state.livePartial, 'Um');
        await audio.feed(silence(3.6));
        expect(engine.state.phase, SessionPhase.review);
        expect(engine.state.answerText, 'Um so I led a migration to postgres');
        expect(engine.state.output.trim(), 'Score: 8/10.');

        final lines = await db.getTranscript(engine.sessionId!);
        expect(lines.map((l) => l.speaker), ['interviewer', 'user']);
        final req = llm.requests.single;
        expect(req.userTurn, contains('Um so I led a migration'));
        expect(req.userTurn, contains('words/min'));
        expect(
          engine.state.attempts.single.metrics.duration,
          greaterThan(Duration.zero),
        );
      },
    );

    test('the question is detected within a second of the pause', () async {
      recognizer = ScriptedRecognizer(['WHY DO YOU WANT TO WORK HERE']);
      make(PracticeMode.coach, input: InputKind.mic, pipeline: factory());
      await engine.start();
      await audio.feed(tone(2));
      expect(engine.state.phase, SessionPhase.listening);
      // 0.7 s endpoint + one chunk of slack.
      await audio.feed(silence(0.8));
      expect(engine.state.phase, SessionPhase.userTurn);
    });

    test('statements are not treated as questions', () async {
      recognizer = ScriptedRecognizer(['WELCOME MY NAME IS SAM']);
      make(PracticeMode.coach, input: InputKind.mic, pipeline: factory());
      await engine.start();
      await audio.feed(concat([tone(2), silence(2)]));
      expect(engine.state.phase, SessionPhase.listening);
      expect(engine.state.question, isNull);
      expect(engine.state.lines, hasLength(1));
      expect(llm.requests, isEmpty);
    });

    test('warns when the answer picks up the interviewer', () async {
      recognizer = ScriptedRecognizer([
        'WHY DO YOU WANT TO WORK HERE',
        'WHY DO YOU WANT TO WORK HERE BECAUSE OF THE MISSION',
      ]);
      llm.respond('Score: 6/10.');
      make(PracticeMode.coach, input: InputKind.mic, pipeline: factory());
      await engine.start();
      await audio.feed(concat([tone(2), silence(1)]));
      expect(engine.state.phase, SessionPhase.userTurn);
      await audio.feed(concat([silence(1), tone(2.5), silence(3.6)]));
      expect(engine.state.phase, SessionPhase.review);
      expect(engine.state.notice, SessionEngine.interviewerEchoNotice);
    });

    test('a missed question is checked with the LLM after a pause', () async {
      recognizer = ScriptedRecognizer([
        'SO NEXT YOUR EXPERIENCE WITH DISTRIBUTED SYSTEMS',
      ]);
      llm.respond('YES');
      make(PracticeMode.coach, input: InputKind.mic, pipeline: factory());
      await engine.start();
      await audio.feed(concat([tone(2), silence(1)]));
      expect(engine.state.phase, SessionPhase.listening);
      expect(llm.requests, isEmpty, reason: 'waits for the pause');
      await audio.feed(silence(2.5));
      await pumpEventQueue();
      expect(llm.requests.single.maxOutputTokens, 5);
      expect(llm.requests.single.userTurn, contains('distributed systems'));
      expect(engine.state.phase, SessionPhase.userTurn);
      expect(
        engine.state.question,
        'So next your experience with distributed systems',
      );
    });

    test('a NO from the check keeps listening', () async {
      recognizer = ScriptedRecognizer([
        'WE ARE A TEAM OF FORTY ENGINEERS IN LONDON',
      ]);
      llm.respond('NO');
      make(PracticeMode.coach, input: InputKind.mic, pipeline: factory());
      await engine.start();
      await audio.feed(concat([tone(2), silence(4)]));
      await pumpEventQueue();
      expect(llm.requests, hasLength(1));
      expect(engine.state.phase, SessionPhase.listening);
      // Checked once, not on every tick.
      await audio.feed(silence(3));
      await pumpEventQueue();
      expect(llm.requests, hasLength(1));
    });

    test('"treat as question" recovers a missed question', () async {
      recognizer = ScriptedRecognizer([
        'YOUR EXPERIENCE WITH DISTRIBUTED SYSTEMS',
      ]);
      make(PracticeMode.coach, input: InputKind.mic, pipeline: factory());
      await engine.start();
      await audio.feed(concat([tone(2), silence(2)]));
      expect(engine.state.question, isNull);

      await engine.treatAsQuestion();
      expect(engine.state.phase, SessionPhase.userTurn);
      expect(engine.state.question, 'Your experience with distributed systems');
      final q = (await db.watchQuestions(engine.sessionId!).first).single;
      expect(q.source, 'manual');
    });

    test('no answer: returns to review with a helpful message', () async {
      recognizer = ScriptedRecognizer(['WHY DO YOU WANT TO WORK HERE']);
      make(PracticeMode.coach, input: InputKind.mic, pipeline: factory());
      await engine.start();
      await audio.feed(concat([tone(2), silence(1.8)]));
      expect(engine.state.phase, SessionPhase.userTurn);
      await audio.feed(silence(17));
      expect(engine.state.phase, SessionPhase.review);
      expect(engine.state.error, contains("didn't hear"));
      expect(engine.state.attemptNo, 0);
      expect(llm.requests, isEmpty);
    });

    test('"I\'m done" finalizes words still in progress', () async {
      recognizer = ScriptedRecognizer([
        'WHY DO YOU WANT TO WORK HERE',
        'BECAUSE I LIKE YOUR MISSION',
      ]);
      make(PracticeMode.coach, input: InputKind.mic, pipeline: factory());
      await engine.start();
      await audio.feed(concat([tone(2), silence(1.8)]));
      await audio.feed(concat([silence(1.0), tone(2)]));
      expect(engine.state.phase, SessionPhase.userTurn);
      await engine.finishAnswer();
      expect(engine.state.phase, SessionPhase.review);
      expect(engine.state.answerText, 'Because I like your mission');
    });

    test('Mode 2: question -> model answer -> next question -> next question heard', () async {
      recognizer = ScriptedRecognizer([
        'DESCRIBE A PROJECT YOU OWNED',
        'WHY DO YOU WANT TO WORK HERE',
      ]);
      llm
        ..respond('I led the Postgres migration at Acme.')
        ..respond('Because of your engineering culture.');
      make(PracticeMode.model, input: InputKind.mic, pipeline: factory());
      await engine.start();

      // First question ends -> model answer streams -> ready for next question.
      await audio.feed(concat([tone(2), silence(1.2)]));
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(
        engine.state.modelAnswer.trim(),
        'I led the Postgres migration at Acme.',
      );
      expect(engine.state.modelAnswerVisible, isTrue);
      expect(cue.plays, 0);

      // Tap Next question -> listens for the next question.
      await engine.nextQuestion();
      expect(engine.state.phase, SessionPhase.listening);

      // Second question ends -> second model answer streams.
      await audio.feed(concat([tone(2), silence(1.2)]));
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(
        engine.state.modelAnswer.trim(),
        'Because of your engineering culture.',
      );
      expect(llm.requests, hasLength(2));

      // End of session review.
      await engine.finishSessionReview();
      expect(engine.state.phase, SessionPhase.review);
      expect(engine.state.reviewItems, hasLength(2));
    });

    test(
      'speech while viewing model answer is ignored until nextQuestion',
      () async {
        recognizer = ScriptedRecognizer([
          'DESCRIBE A PROJECT YOU OWNED',
          'LATE',
        ]);
        make(PracticeMode.model, input: InputKind.mic, pipeline: factory());
        await engine.start();
        await audio.feed(concat([tone(2), silence(1.2)]));
        expect(engine.state.phase, SessionPhase.modelAnswerReady);
        expect(engine.state.answerText, isEmpty);
      },
    );

    test('Mode 2 handles many consecutive questions and mid-question pauses without getting stuck', () async {
      recognizer = ScriptedRecognizer([
        'TELL ME ABOUT YOURSELF',
        'WHY THIS ROLE',
        'IN YOUR LAST JOB',
        'WHAT CHALLENGES DID YOU SOLVE',
        'HOW DO YOU HANDLE TIGHT DEADLINES',
      ]);
      llm
        ..respond('Answer 1')
        ..respond('Answer 2')
        ..respond('Answer 3')
        ..respond('Answer 4');
      make(PracticeMode.model, input: InputKind.mic, pipeline: factory());
      await engine.start();

      // Q1
      await audio.feed(concat([tone(1.5), silence(1.2)]));
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(engine.state.modelAnswer.trim(), 'Answer 1');

      // Q2 (reaches initial cap of 2)
      await engine.nextQuestion();
      await audio.feed(concat([tone(1.5), silence(1.2)]));
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(engine.state.modelAnswer.trim(), 'Answer 2');

      // Q3 (prefaced across a pause: "IN YOUR LAST JOB" + pause + "WHAT CHALLENGES DID YOU SOLVE")
      await engine.nextQuestion();
      expect(engine.state.capReached, isFalse);
      await audio.feed(concat([tone(1.0), silence(1.0)]));
      expect(engine.state.phase, SessionPhase.listening);
      await audio.feed(concat([tone(1.5), silence(1.2)]));
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(engine.state.modelAnswer.trim(), 'Answer 3');

      // Q4
      await engine.nextQuestion();
      await audio.feed(concat([tone(1.5), silence(1.2)]));
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(engine.state.modelAnswer.trim(), 'Answer 4');
    });

    test('recognizer startup failure falls back to typed practice', () async {
      make(
        PracticeMode.coach,
        input: InputKind.mic,
        pipeline: (_) async => throw const RecognizerUnavailable('no model'),
      );
      await engine.start();
      expect(engine.state.phase, SessionPhase.listening);
      expect(engine.state.audioUnavailable, contains('not available'));
      expect(engine.state.usesMic, isFalse);

      llm.respond('Fine.');
      await engine.submitTypedQuestion('Tell me about yourself.');
      await engine.submitTypedAnswer('I am Sam.');
      expect(engine.state.phase, SessionPhase.review);
    });
  });

  test('ending a session closes it and releases the wakelock', () async {
    final wake = <bool>[];
    engine = SessionEngine(
      config: SessionConfig(
        profileId: profileId,
        jobId: jobId,
        mode: PracticeMode.coach,
        input: InputKind.mic,
        questionCap: 5,
      ),
      db: db,
      llmFactory: (_) => llm,
      onChange: (_) {},
      pipelineFactory: (_) async => ListeningPipeline(
        source: ManualAudioSource(),
        vad: EnergyVad(),
        recognizer: ScriptedRecognizer([]),
      ),
      setWakelock: ({required enabled}) async => wake.add(enabled),
    );
    await engine.start();
    await engine.end();
    expect(wake, [true, false]);
    expect(engine.state.phase, SessionPhase.ended);
    expect((await db.getSession(engine.sessionId!))!.endedAt, isNotNull);
  });

  test('long documents trigger an excerpt notice', () async {
    await db.addDocument(
      profileId: profileId,
      title: 'Big',
      kind: 'prep',
      sourceFormat: 'txt',
      body: List.generate(1200, (i) => 'Paragraph $i with notes.\n').join('\n'),
    );
    make(PracticeMode.coach);
    await engine.start();
    expect(engine.state.notice, contains('relevant'));
  });

  group('analytics', () {
    late EventLog log;
    setUp(() => log = EventLog());

    test('a Mode 2 answer is reported once, with labels only', () async {
      llm.respond('I led the Postgres migration.');
      make(PracticeMode.model, cvOnly: true, telemetry: log);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about your proudest project.');

      expect(log.named(Events.answerReceived), [
        {'mode': 'model', 'kind': 'answer', 'grounded': 1, 'qtype': 'direct'},
      ]);
    });

    test('a refinement is reported as refined', () async {
      llm
        ..respond('A first answer.')
        ..respond('A shorter one.');
      make(PracticeMode.model, telemetry: log);
      await engine.start();
      await engine.submitTypedQuestion('Why do you want this role?');
      await engine.refineModelAnswer(AnswerRefinement.shorter);

      expect(log.named(Events.answerReceived).map((p) => p['kind']), [
        'answer',
        'refined',
      ]);
      expect(log.named(Events.answerReceived).last['grounded'], 0);
    });

    test('Mode 1 feedback is reported when it arrives, not before', () async {
      llm.respond('Score: 6/10 Decent.');
      make(PracticeMode.coach, telemetry: log);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a failure.');
      expect(log.names, isNot(contains(Events.answerReceived)));

      await engine.submitTypedAnswer('I missed a deadline once.');
      expect(log.named(Events.answerReceived).single['kind'], 'feedback');
      expect(log.named(Events.answerReceived).single['mode'], 'coach');
    });

    test('ending reports the session once, with counts', () async {
      llm.respond('An answer.');
      make(PracticeMode.model, telemetry: log);
      await engine.start();
      await engine.submitTypedQuestion('Why this company?');
      await engine.end();
      await engine.end();

      expect(log.named(Events.sessionFinished), [
        {'mode': 'model', 'questions': 1, 'llm_calls': 1},
      ]);
    });

    test('a failed request is reported by kind, without the message', () async {
      llm.failNext = const LlmException(
        LlmErrorKind.rateLimited,
        'secret details about the CV',
      );
      make(PracticeMode.model, telemetry: log);
      await engine.start();
      await engine.submitTypedQuestion('Describe a conflict.');

      expect(log.named(Events.llmError), [
        {'kind': 'rateLimited'},
      ]);
      expect(log.names, isNot(contains(Events.answerReceived)));
    });

    test('no event carries what the user typed or the model wrote', () async {
      llm.respond('Confidential answer text about Acme.');
      make(PracticeMode.model, telemetry: log);
      await engine.start();
      await engine.submitTypedQuestion('What did you do at Initech?');
      await engine.end();

      expect(log.events, isNotEmpty);
      for (final e in log.events) {
        expect(Events.problemWith(e.name, e.params), isNull, reason: e.name);
        for (final v in e.params.values) {
          expect('$v', isNot(contains('Initech')));
          expect('$v', isNot(contains('Acme')));
        }
      }
    });

    test('analytics that throws never breaks the session', () async {
      llm.respond('Fine answer.');
      make(PracticeMode.model, telemetry: const ThrowingTelemetry());
      await engine.start();
      await engine.submitTypedQuestion('Why this role?');
      expect(engine.state.phase, SessionPhase.modelAnswerReady);
      expect(engine.state.modelAnswer, contains('Fine answer'));
      await engine.end();
      expect(engine.state.phase, SessionPhase.ended);
    });
  });

  group('Mode 1 structured feedback', () {
    String reply({String rewrite = 'I led the migration to Postgres.'}) =>
        'Score: 7/10 Clear.\n'
        'Structure: 6/10 Result missing.\n'
        'Specificity: 8/10 Named Postgres.\n'
        'Quote: "I led a migration" -> owns the work\n'
        'Rewrite: $rewrite\n'
        'Next: End on the result.';

    test('the scores are kept with the attempt', () async {
      llm.respond(reply());
      make(PracticeMode.coach, cvOnly: true);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      await engine.submitTypedAnswer('I led a migration to Postgres.');

      final attempt = engine.state.attempts.single;
      expect(attempt.score, 7);
      expect(attempt.dimensions[FeedbackDimension.structure], 6);
      expect(attempt.dimensions[FeedbackDimension.specificity], 8);
      expect(attempt.dimensions, isNot(contains(FeedbackDimension.delivery)));
    });

    test('each retry keeps its own scores', () async {
      llm
        ..respond(reply())
        ..respond(reply().replaceFirst('7/10', '9/10'));
      make(PracticeMode.coach, cvOnly: true);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      await engine.submitTypedAnswer('I led a migration to Postgres.');
      await engine.retry();
      await engine.submitTypedAnswer('I led the Postgres migration end to end.');

      expect(engine.state.attempts.map((a) => a.score), [7, 9]);
    });

    test('plain feedback still works and leaves the score empty', () async {
      llm.respond('You did fine.');
      make(PracticeMode.coach, cvOnly: true);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      await engine.submitTypedAnswer('I led a migration to Postgres.');

      expect(engine.state.phase, SessionPhase.review);
      expect(engine.state.attempts.single.score, isNull);
      expect(engine.state.feedbackWarnings, isEmpty);
    });

    test('a rewrite with a figure from nowhere is flagged', () async {
      llm.respond(reply(rewrite: 'I led the migration and cut latency by 35%.'));
      make(PracticeMode.coach, cvOnly: true);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      await engine.submitTypedAnswer('I led a migration to Postgres.');

      expect(engine.state.feedbackWarnings, hasLength(1));
      expect(engine.state.feedbackWarnings.single, contains('35%'));
      expect(engine.state.feedbackWarnings.single, contains('not in your CV'));
    });

    test('a figure the user said themselves is not flagged', () async {
      llm.respond(reply(rewrite: 'I led the migration and cut latency by 35%.'));
      make(PracticeMode.coach, cvOnly: true);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      await engine.submitTypedAnswer('I cut latency by 35% in the migration.');

      expect(engine.state.feedbackWarnings, isEmpty);
    });

    test('creative mode does not flag invented figures', () async {
      llm.respond(reply(rewrite: 'I led the migration and cut latency by 35%.'));
      make(PracticeMode.coach);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      await engine.submitTypedAnswer('I led a migration to Postgres.');

      expect(engine.state.feedbackWarnings, isEmpty);
    });

    test('warnings clear when the next attempt starts', () async {
      llm.respond(reply(rewrite: 'I cut latency by 35%.'));
      make(PracticeMode.coach, cvOnly: true);
      await engine.start();
      await engine.submitTypedQuestion('Tell me about a project.');
      await engine.submitTypedAnswer('I led a migration to Postgres.');
      expect(engine.state.feedbackWarnings, isNotEmpty);

      llm.respond('Score: 8/10');
      await engine.retry();
      expect(engine.state.phase, SessionPhase.userTurn);
      expect(engine.state.feedbackWarnings, isEmpty);
      await engine.submitTypedAnswer('I led the Postgres migration.');
      expect(engine.state.feedbackWarnings, isEmpty);
    });
  });
}
