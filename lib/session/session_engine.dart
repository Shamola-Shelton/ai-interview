import 'dart:async';
import 'dart:convert';

import 'package:ai_interview/audio/chime.dart';
import 'package:ai_interview/billing/usage_client.dart';
import 'package:ai_interview/detection/question_detector.dart';
import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/llm/grounding.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/prompt_builder.dart';
import 'package:ai_interview/llm/question_type.dart';
import 'package:ai_interview/session/answer_capture.dart';
import 'package:ai_interview/session/listening_pipeline.dart';
import 'package:ai_interview/session/practice_meter.dart';
import 'package:ai_interview/session/question_fallback.dart';
import 'package:ai_interview/session/session_config.dart';
import 'package:ai_interview/session/session_helpers.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/speech_metrics.dart';
import 'package:ai_interview/session/turn_assigner.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:crypto/crypto.dart';

export 'package:ai_interview/session/session_config.dart';

/// pipeline; only prompts and the UI flow differ.
class SessionEngine implements SessionActions {
  new({
    required this.config,
    required this.db,
    required LlmClientFactory llmFactory,
    required this.onChange,
    this.detector = const RuleBasedQuestionDetector(),
    this.cue,
    this.pipelineFactory,
    this.setWakelock,
    this.budget = const ContextBudget(),
    this.usage,
    this.telemetry = const NoopTelemetry(),
  }) : _state = SessionViewState(
         mode: config.mode,
         input: config.input,
         questionCap: config.questionCap,
         responseStyle: config.responseStyle,
       ) {
    _llm = llmFactory(
      (_) => _set(
        _state.copyWith(notice: 'The main AI was busy; the backup answered.'),
      ),
    );
    _turns = TurnAssigner(answerEndSilence: config.answerEndSilence);
  }

  final SessionConfig config;
  final AppDatabase db;
  final QuestionDetector detector;
  final TurnCue? cue;
  final PipelineFactory? pipelineFactory;
  final WakelockSetter? setWakelock;
  final ContextBudget budget;
  final void Function(SessionViewState) onChange;

  /// Counts the free practice time. Null in tests and when not metered.
  final UsageClient? usage;

  /// Anonymous usage events: labels and counts only, never what was said.
  final Telemetry telemetry;
  PracticeMeter? _meter;
  Future<void>? _meterReady;

  late final LlmClient _llm;
  late final TurnAssigner _turns;
  SessionViewState _state;
  SessionViewState get state => _state;

  int? _sessionId;
  int? get sessionId => _sessionId;
  PromptBuilder? _prompts;
  ListeningPipeline? _pipeline;
  StreamSubscription<PipelineEvent>? _pipelineSub;
  StreamSubscription<String>? _llmSub;
  int? _questionId;
  final _answer = AnswerCapture();
  final _typedClock = Stopwatch();
  String? _previousAnswer;

  /// The previous attempt's answer as it was when this attempt began, so a
  /// corrected transcript is compared with the right one.
  String? _previousForAttempt;
  Future<void> Function()? _retryLlm;
  bool _ended = false;
  int _listeningLineStart = 0;

  static const _maxLines = 40;

  // ---------------------------------------------------------------- start

  Future<void> start() async {
    final profile = await db.getProfile(config.profileId);
    if (profile == null) throw StateError('Profile not found');
    final docs = await db.getDocuments(config.profileId);
    final job = config.jobId == null ? null : await db.getJob(config.jobId!);
    final sources = [
      for (final d in docs)
        SourceDocument(title: d.title, kind: d.kind, body: d.body),
    ];
    _materials = [for (final d in sources) d.body, job?.body ?? ''].join('\n');
    final context = budget.apply(
      documents: sources,
      jobDescription: job?.body ?? '',
    );
    _prompts = PromptBuilder(
      candidateName: profile.name,
      targetRole: profile.targetRole,
      context: context,
      responseStyle: config.responseStyle,
      customInstructions: config.customInstructions,
      fullDocuments: sources,
      cvOnly: config.cvOnly,
      language: config.language,
    );
    _sessionId = await db.createSession(
      profileId: config.profileId,
      jobDescriptionId: config.jobId,
      mode: config.mode.name,
      input: config.input.name,
      questionCap: config.questionCap,
    );
    if (config.input == InputKind.mic && !config.language.speechSupported) {
      _set(
        _state.copyWith(
          notice:
              'Speech recognition understands English only for now. To '
              'practise in ${config.language.englishName}, type the questions '
              'and your answers.',
        ),
      );
    } else if (sources.isEmpty) {
      _set(
        _state.copyWith(
          notice:
              config.cvOnly
                  ? 'No CV or notes in this profile, so answers stay general. '
                        'Add your CV in Profiles for answers about your own '
                        'experience.'
                  : 'No CV in this profile, so answers use an invented '
                        'background. Add your CV in Profiles to use your real '
                        'experience.',
        ),
      );
    } else if (context.anyExcerpted) {
      _set(
        _state.copyWith(
          notice:
              'Your documents are long, so only the parts most relevant to '
              'the job description are sent.',
        ),
      );
    }
    // Free practice time is counted from here. The backend only answers
    // while heartbeats come in, so the first one goes out before any request.
    final usage = this.usage;
    if (usage != null) {
      _meter = PracticeMeter(usage, onChange: _onMeter);
      _meterReady = _meter!.start();
    }
    // Inventing mode builds a bank even with no CV: it is what keeps the
    // invented background consistent from one answer to the next.
    if (config.buildStoryBank &&
        config.mode == PracticeMode.model &&
        (sources.isNotEmpty || !config.cvOnly)) {
      unawaited(_prepareStoryBank());
    }

    final factory = pipelineFactory;
    if (config.input == InputKind.mic && factory != null) {
      _set(_state.copyWith(phase: SessionPhase.preparing, status: 'Starting…'));
      try {
        final pipeline = await factory(
          (status) => _set(_state.copyWith(status: status)),
        );
        if (_ended) {
          await pipeline.dispose();
          return;
        }
        _pipeline = pipeline;
        _pipelineSub = pipeline.events.listen(_onPipelineEvent);
        await pipeline.start();
        await setWakelock?.call(enabled: true);
      } on Object catch (e) {
        await _pipeline?.dispose();
        _pipeline = null;
        _set(_state.copyWith(audioUnavailable: e.toString()));
      }
    }
    _set(_state.copyWith(phase: SessionPhase.listening, status: ''));
    final first = config.firstQuestion?.trim() ?? '';
    if (first.isNotEmpty && !_ended) await _handleQuestion(first, 'typed');
  }

  // ------------------------------------------------------------- pipeline

  void _onPipelineEvent(PipelineEvent e) {
    if (_ended) return;
    switch (e) {
      case PipelineTick():
        _onTick(e);
      case PipelinePartial(:final text):
        _set(_state.copyWith(livePartial: text));
      case PipelineSpeechStarted(:final at):
        _turns.onSpeechStarted(at);
      case PipelineTranscript():
        unawaited(_onTranscript(e));
      case PipelineFailure(:final error):
        _set(_state.copyWith(error: 'Transcription error: $error'));
      case PipelineRecovered(:final reason):
        _set(
          _state.copyWith(
            livePartial: '',
            clearError: true,
            notice: reason == 'manual'
                ? 'Microphone and speech recognition restarted.'
                : 'Listening was restarted automatically ($reason).',
          ),
        );
      case PipelineFinished():
        break;
    }
  }

  /// Restarts the mic and speech recognizer (when transcription stalls).
  @override
  Future<void> restartListening() async {
    final pipeline = _pipeline;
    if (pipeline == null) return;
    _set(_state.copyWith(status: 'Restarting microphone…'));
    await pipeline.restart();
    if (_state.phase == SessionPhase.listening) pipeline.resetListening();
    _set(_state.copyWith(status: ''));
  }

  void _onTick(PipelineTick t) {
    if (_state.phase == SessionPhase.listening && config.questionFallback) {
      final line = _fallback.due(now: t.now, inSpeech: t.inSpeech);
      if (line != null) unawaited(_checkMissedQuestion(line));
    }
    if (_state.phase != SessionPhase.userTurn) {
      if ((t.levelDb - _state.levelDb).abs() > 3) {
        _set(_state.copyWith(levelDb: t.levelDb));
      }
      return;
    }
    final start = _turns.turnStart ?? t.now;
    final reason = _turns.tick(
      now: t.now,
      inSpeech: t.inSpeech,
      lastSpeechEnd: t.lastSpeechEnd,
    );
    _set(_state.copyWith(levelDb: t.levelDb, turnElapsed: t.now - start));
    if (reason != null) unawaited(_endTurn(reason));
  }

  Future<void> _onTranscript(PipelineTranscript t) async {
    final speaker = _turns.assign(t.start);
    // Update in-memory state first: "I'm done" must see the last words even
    // if the database write is still in flight.
    final lines = [..._state.lines, TranscriptLine(speaker, t.text, t.start)];
    if (lines.length > _maxLines) {
      lines.removeRange(0, lines.length - _maxLines);
    }
    _saveTranscript(speaker, t);

    final answering =
        _state.phase == SessionPhase.userTurn ||
        _state.phase == SessionPhase.finishing;
    if (speaker == Speaker.user && answering) {
      _answer.add(t.text, start: t.start, end: t.end);
      _set(
        _state.copyWith(
          lines: lines,
          livePartial: '',
          answerText: _answer.text,
        ),
      );
      return;
    }
    _set(_state.copyWith(lines: lines, livePartial: ''));

    if (speaker == Speaker.interviewer &&
        _state.phase == SessionPhase.listening) {
      var found = detector.detect(t.text);
      var heard = t.text;
      if (found == null &&
          lines.length >= 2 &&
          _listeningLineStart < lines.length - 1) {
        // If the interviewer paused briefly mid-question, combine with the
        // preceding interviewer segment from this listening window.
        final prev = lines[lines.length - 2];
        if (prev.speaker == Speaker.interviewer &&
            (t.start - prev.start) <= const Duration(seconds: 6)) {
          heard = '${prev.text} ${t.text}';
          found = detector.detect(heard);
        }
      }
      if (found != null) {
        _fallback.clear();
        await _handleQuestion(found.text, 'detected');
      } else {
        _fallback.missed(heard, t.end);
      }
    }
  }

  final _writes = <Future<void>>[];

  void _saveTranscript(Speaker speaker, PipelineTranscript t) {
    final sessionId = _sessionId;
    if (sessionId == null) return;
    final write = db.addTranscriptSegment(
      sessionId: sessionId,
      speaker: speaker.name,
      body: t.text,
      startMs: t.start.inMilliseconds,
      endMs: t.end.inMilliseconds,
    );
    _writes.add(write);
    unawaited(write.whenComplete(() => _writes.remove(write)));
  }

  // ------------------------------------------------------------ questions

  /// Typed question entry (text practice, or when detection misses).
  @override
  Future<void> submitTypedQuestion(String text) async {
    if (text.trim().isEmpty) return;
    await _handleQuestion(text.trim(), 'typed');
  }

  /// "Treat as question": uses [text], any live partial words still being
  /// spoken, or the latest interviewer line.
  @override
  Future<void> treatAsQuestion([String? text]) async {
    if (text == null && _state.livePartial.trim().isNotEmpty) {
      final live = _state.livePartial.trim();
      await _pipeline?.finalizeNow();
      await Future<void>.delayed(Duration.zero);
      final latest = _state.lines
          .where((l) => l.speaker == Speaker.interviewer)
          .lastOrNull
          ?.text;
      final chosen = (latest != null && latest.trim().isNotEmpty)
          ? latest
          : live;
      await _handleQuestion(chosen, 'manual');
      return;
    }
    final chosen =
        text ??
        _state.lines
            .where((l) => l.speaker == Speaker.interviewer)
            .lastOrNull
            ?.text;
    if (chosen == null) {
      _set(
        _state.copyWith(
          notice: 'Nothing transcribed yet. Type the question instead.',
        ),
      );
      return;
    }
    await _handleQuestion(chosen, 'manual');
  }

  /// Asks the LLM whether a line the rules skipped was a question. Never
  /// shows an error: the "Treat as question" button is always there.
  Future<void> _checkMissedQuestion(String line) async {
    var yes = false;
    try {
      final reply = await _llm
          .stream(PromptBuilder.questionCheck(line))
          .join()
          .timeout(const Duration(seconds: 6));
      yes = PromptBuilder.saysYes(reply);
    } on Object {
      return;
    }
    _track(Events.questionCheck, {'result': yes ? 'yes' : 'no'});
    if (yes && !_ended && _state.phase == SessionPhase.listening) {
      await _handleQuestion(line, 'llm');
    }
  }

  final _fallback = QuestionFallback();

  static const interviewerEchoNotice =
"Your answer seems to include the interviewer's voice. Pause the "
      'recording while you answer, or use headphones.';

  Future<void> _handleQuestion(String text, String source) async {
    _fallback.clear();
    final phase = _state.phase;
    if (phase != SessionPhase.listening &&
        phase != SessionPhase.modelAnswerReady &&
        phase != SessionPhase.review) {
      return;
    }
    if (_state.capReached) {
      _set(
        _state.copyWith(
          notice:
              'Question cap reached (${_state.questionCap}). End the session '
              'or raise the cap in Settings.',
        ),
      );
      return;
    }
    await _cancelLlm();
    _questionId = await db.addQuestion(
      sessionId: _sessionId!,
      body: text,
      source: source,
    );
    _previousAnswer = null;
    _questionFromSpeech = source != 'typed';
    _set(
      SessionViewState(
        mode: _state.mode,
        input: _state.input,
        questionCap: _state.questionCap,
        responseStyle: _state.responseStyle,
        phase: _state.phase,
        lines: _state.lines,
        question: text,
        llmCalls: _state.llmCalls,
        questionsAsked: _state.questionsAsked + 1,
        reviewItems: _state.reviewItems,
        audioUnavailable: _state.audioUnavailable,
        notice: _state.notice,
        freeSecondsLeft: _state.freeSecondsLeft,
        premium: _state.premium,
        paywall: _state.paywall,
      ),
    );
    if (config.mode == PracticeMode.coach) {
      await _beginAnswer();
    } else {
      await _generateModelAnswer();
    }
  }

  // ---------------------------------------------------------- model answer

  bool _questionFromSpeech = false;
  String _storyBank = '';

  /// Everything an answer may repeat figures from: documents and job text.
  String _materials = '';

  /// Key for the cached story bank: changes whenever the CV, notes, job
  /// description or custom rules change.
  String get _storyBankKey =>
      'storyBank:${sha256.convert(utf8.encode(_prompts!.cachedPrefix))}';

  Future<void> _prepareStoryBank() async {
    final key = _storyBankKey;
    final cached = await db.readSetting(key);
    if (cached != null && cached.trim().isNotEmpty) {
      _storyBank = cached;
      return;
    }
    final calls = _state.llmCalls + 1;
    _set(_state.copyWith(llmCalls: calls));
    await db.setSessionLlmCalls(_sessionId!, calls);
    await _meterReady;
    try {
      final text = tidyLengthCut(
        await _llm.stream(_prompts!.storyBank()).join(),
      ).trim();
      if (text.isEmpty || _ended) return;
      _storyBank = text;
      await db.writeSetting(key, text);
    } on Object {
      // Optional: answers still work from the CV alone.
    }
  }

  Future<void> _generateModelAnswer({AnswerRefinement? refinement}) async {
    final question = _state.question;
    if (question == null) return;
    final previous = refinement == null ? null : _state.modelAnswer;
    _pipeline?.transcribing = false;
    _set(
      _state.copyWith(
        phase: SessionPhase.generatingModelAnswer,
        modelAnswer: '',
        answerSaved: false,
        modelAnswerVisible: true,
        clearError: true,
        canRetryLlm: false,
      ),
    );
    final buffer = StringBuffer();
    final fromSpeech = _questionFromSpeech && _state.heardQuestion == null;
    final interviewerContext = recentInterviewerContext(_state.lines);
    var answer = '';
    var unsupported = <String>[];
    // One pass, plus one rewrite if the answer states figures that are not
    // in the candidate's materials (models invent them however firmly the
    // prompt forbids it).
    for (var pass = 0; pass < 2; pass++) {
      buffer.clear();
      final ok = await _runLlm(
        _prompts!.modelAnswer(
          question,
          style: _state.responseStyle,
          interviewerContext: interviewerContext,
          history: _state.reviewItems,
          storyBank: _storyBank,
          fromSpeech: fromSpeech && pass == 0,
          refinement: refinement,
          previousAnswer: pass == 0 ? previous : answer,
          unsupported: unsupported,
        ),
        (delta) {
          buffer.write(delta);
          final split = PromptBuilder.splitHeard(tidyLengthCut('$buffer'));
          _set(
            _state.copyWith(
              modelAnswer: split.body,
              heardQuestion: split.heard == null
                  ? _state.heardQuestion
                  : heardIfDifferent(split.heard, question),
            ),
          );
        },
        retry: () => _generateModelAnswer(refinement: refinement),
      );
      if (_ended || ok == null) return;
      if (!ok) {
        _set(_state.copyWith(phase: SessionPhase.modelAnswerReady));
        return;
      }
      final text = PromptBuilder.splitHeard(
        tidyLengthCut(buffer.toString()),
      ).body.trim();
      // A rewrite that came back empty keeps the first answer.
      if (pass == 1 && text.isEmpty) break;
      answer = text;
      if (pass == 1) break;
      // Only strict mode checks figures against the CV. Otherwise inventing
      // is the point, and small talk may always improvise.
      unsupported = !config.cvOnly || PromptBuilder.isSmallTalk(question)
          ? const []
          : Grounding.unsupported(
              answer,
              known: '$_materials\n$question\n${interviewerContext ?? ''}',
            );
      if (unsupported.isEmpty) break;
    }
    final attemptNo = _state.attemptNo + 1;
    final write = db.addAttempt(
      questionId: _questionId!,
      attemptNo: attemptNo,
      modelAnswer: answer,
    );
    _writes.add(write);
    unawaited(write.whenComplete(() => _writes.remove(write)));
    await write;
    if (_ended) return;
    final updatedItems = withReviewItem(
      _state.reviewItems,
      QuestionReviewItem(question: question, modelAnswer: answer),
      attemptNo: attemptNo,
    );
    _set(
      _state.copyWith(
        phase: SessionPhase.modelAnswerReady,
        attemptNo: attemptNo,
        modelAnswer: answer,
        reviewItems: updatedItems,
      ),
    );
    _track(Events.answerReceived, {
      'mode': config.mode.name,
      'kind': refinement == null ? 'answer' : 'refined',
      'grounded': config.cvOnly ? 1 : 0,
      'qtype': QuestionType.of(question).name,
    });
  }

  @override
  Future<void> refineModelAnswer(AnswerRefinement refinement) async {
    if (config.mode != PracticeMode.model ||
        _state.phase != SessionPhase.modelAnswerReady ||
        _state.modelAnswer.trim().isEmpty) {
      return;
    }
    await _generateModelAnswer(refinement: refinement);
  }

  @override
  Future<void> saveModelAnswer() async {
    final question = _state.heardQuestion ?? _state.question;
    final answer = _state.modelAnswer.trim();
    if (question == null || answer.isEmpty || _state.answerSaved) return;
    await db.addSavedAnswer(
      profileId: config.profileId,
      jobDescriptionId: config.jobId,
      question: question,
      answer: answer,
    );
    _set(_state.copyWith(answerSaved: true));
  }

  @override
  void toggleModelAnswer() =>
      _set(_state.copyWith(modelAnswerVisible: !_state.modelAnswerVisible));

  @override
  void setResponseStyle(ResponseStyle style) =>
      _set(_state.copyWith(responseStyle: style));

  // ------------------------------------------------------------ answering

  Future<void> _beginAnswer() async {
    _answer.clear();
    _set(
      _state.copyWith(
        phase: SessionPhase.userTurn,
        attemptNo: _state.attemptNo + 1,
        answerText: '',
        output: '',
        feedbackWarnings: const [],
        turnElapsed: Duration.zero,
        clearError: true,
        canRetryLlm: false,
      ),
    );
    final pipeline = _pipeline;
    if (pipeline != null) {
      const guard = Duration(milliseconds: 150);
      pipeline
        ..suppressFor(ChimeCue.duration + guard)
        ..transcribing = true;
      _turns.beginUserTurn(pipeline.now + ChimeCue.duration + guard);
      await cue?.play();
    } else {
      _typedClock
        ..reset()
        ..start();
      await cue?.play();
    }
  }

  /// Manual "I'm done" while answering by voice.
  @override
  Future<void> finishAnswer() => _endTurn(TurnEndReason.silence);

  Future<void> _endTurn(TurnEndReason reason) async {
    if (_state.phase != SessionPhase.userTurn) return;
    _set(_state.copyWith(phase: SessionPhase.finishing));
    final pipeline = _pipeline;
    if (pipeline != null) {
      // Flush words still in progress. The turn must stay open until they
      // arrive, or they would be attributed to the interviewer.
      await pipeline.finalizeNow();
      // Let queued transcript events reach _onTranscript.
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      pipeline.transcribing = false;
    }
    _turns.endUserTurn();
    if (_ended) return;
    final answer = _answer.text.trim();
    if (answer.isEmpty) {
      _set(
        _state.copyWith(
          phase: SessionPhase.review,
          attemptNo: _state.attemptNo - 1,
          error: reason == TurnEndReason.noAnswer
              ? "I didn't hear an answer. Tap Retry when you're ready."
              : "I couldn't make out your answer. Tap Retry to try again.",
        ),
      );
      return;
    }
    await _finalizeAnswer(answer, _answer.duration);
  }

  /// Typed answer (text practice or fallback when audio is unavailable).
  @override
  Future<void> submitTypedAnswer(String text) async {
    if (_state.phase != SessionPhase.userTurn || text.trim().isEmpty) return;
    _turns.endUserTurn();
    _typedClock.stop();
    _set(_state.copyWith(answerText: text.trim()));
    await _finalizeAnswer(text.trim(), Duration.zero);
  }

  SpeechMetrics? _lastMetrics;
  int? _attemptId;

  Future<void> _finalizeAnswer(String answer, Duration duration) async {
    final metrics = SpeechMetrics.analyze(answer, duration);
    _lastMetrics = metrics;
    _lastDuration = duration;
    _previousForAttempt = _previousAnswer;
    _attemptId = await db.addAttempt(
      questionId: _questionId!,
      attemptNo: _state.attemptNo,
      transcript: answer,
      modelAnswer: config.mode == PracticeMode.model
          ? _state.modelAnswer
          : null,
      durationMs: duration.inMilliseconds,
      wordCount: metrics.wordCount,
      fillerCount: metrics.fillerCount,
    );
    final echo =
        config.input == InputKind.mic &&
        soundsLikeInterviewer(answer, _state.question ?? '');
    _set(
      _state.copyWith(
        answerText: answer,
        attempts: [
          ..._state.attempts,
          AttemptSummary(_state.attemptNo, metrics),
        ],
        notice: echo ? interviewerEchoNotice : null,
      ),
    );
    if (metrics.wordCount < minAnswerWords) {
      // Too little to coach: say so, and let the user answer again or ask
      // for feedback anyway, instead of spending a call on it.
      _retryLlm = _generateFeedback;
      _set(
        _state.copyWith(
          phase: SessionPhase.review,
          error:
              'That answer was only ${metrics.wordCount} '
              '${metrics.wordCount == 1 ? 'word' : 'words'}. Tap Retry '
              'question to answer again, or Try again for feedback anyway.',
          canRetryLlm: true,
        ),
      );
      return;
    }
    await _generateFeedback();
  }

  /// Answers shorter than this are not sent for feedback automatically.
  static const minAnswerWords = 5;

  Duration _lastDuration = Duration.zero;

  /// Mode 1: the user fixed words speech recognition got wrong. The attempt
  /// is updated and coached again; it is not a new attempt.
  @override
  Future<void> correctAnswer(String text) async {
    final corrected = text.trim();
    if (_state.phase != SessionPhase.review ||
        corrected.isEmpty ||
        corrected == _state.answerText.trim() ||
        _attemptId == null) {
      return;
    }
    final metrics = SpeechMetrics.analyze(corrected, _lastDuration);
    _lastMetrics = metrics;
    await db.updateAttempt(
      _attemptId!,
      transcript: corrected,
      wordCount: metrics.wordCount,
      fillerCount: metrics.fillerCount,
    );
    final attempts = [..._state.attempts];
    if (attempts.isNotEmpty && attempts.last.attemptNo == _state.attemptNo) {
      attempts[attempts.length - 1] = AttemptSummary(
        _state.attemptNo,
        metrics,
      );
    }
    _set(
      _state.copyWith(
        answerText: corrected,
        attempts: attempts,
        clearNotice: true,
      ),
    );
    _track(Events.answerCorrected, {'mode': config.mode.name});
    await _generateFeedback();
  }

  Future<void> _generateFeedback() async {
    final question = _state.question;
    final metrics = _lastMetrics;
    if (question == null || metrics == null) return;
    final answer = _state.answerText;
    final request = config.mode == PracticeMode.coach
        ? _prompts!.coachFeedback(
            question: question,
            answer: answer,
            metrics: metrics,
            previousAnswer: _previousForAttempt,
          )
        : _prompts!.deliveryComparison(
            question: question,
            modelAnswer: _state.modelAnswer,
            delivery: answer,
            metrics: metrics,
          );
    _set(
      _state.copyWith(
        phase: SessionPhase.generatingFeedback,
        output: '',
        feedbackWarnings: const [],
        clearError: true,
        canRetryLlm: false,
      ),
    );
    final buffer = StringBuffer();
    final ok = await _runLlm(request, (delta) {
      buffer.write(delta);
      _set(_state.copyWith(output: tidyLengthCut(buffer.toString())));
    }, retry: _generateFeedback);
    if (_ended || ok == null) return;
    if (ok && _attemptId != null) {
      await db.updateAttempt(
        _attemptId!,
        feedback: tidyLengthCut(buffer.toString()),
      );
      _previousAnswer = answer;
      if (config.mode == PracticeMode.coach) {
        _readFeedback(CoachFeedback.parse(buffer.toString()), question, answer);
      }
      _track(Events.answerReceived, {
        'mode': config.mode.name,
        'kind': 'feedback',
        'grounded': config.cvOnly ? 1 : 0,
        'qtype': QuestionType.of(question).name,
      });
    }
    _set(_state.copyWith(phase: SessionPhase.review));
  }

  // -------------------------------------------------------- review actions

  /// Answer or generate for the same question again.
  @override
  Future<void> retry() async {
    if (_state.question == null) return;
    if (config.mode == PracticeMode.model) {
      if (_state.phase != SessionPhase.modelAnswerReady &&
          _state.phase != SessionPhase.review) {
        return;
      }
      await _generateModelAnswer();
      return;
    }
    if (_state.phase != SessionPhase.review) return;
    await _beginAnswer();
  }

  /// Re-run the last failed LLM call.
  @override
  Future<void> retryLlm() async {
    final action = _retryLlm;
    if (action == null || !_state.canRetryLlm) return;
    await action();
  }

  /// Back to listening for the next interviewer question.
  @override
  Future<void> nextQuestion() async {
    await _cancelLlm();
    _turns.endUserTurn();
    _pipeline?.resetListening();
    _fallback.clear();
    _listeningLineStart = _state.lines.length;
    final nextCap = (_state.mode == PracticeMode.model && _state.capReached)
        ? _state.questionCap + 10
        : _state.questionCap;
    _set(
      SessionViewState(
        mode: _state.mode,
        input: _state.input,
        questionCap: nextCap,
        responseStyle: _state.responseStyle,
        phase: SessionPhase.listening,
        lines: _state.lines,
        llmCalls: _state.llmCalls,
        questionsAsked: _state.questionsAsked,
        reviewItems: _state.reviewItems,
        audioUnavailable: _state.audioUnavailable,
        levelDb: _state.levelDb,
        freeSecondsLeft: _state.freeSecondsLeft,
        premium: _state.premium,
        paywall: _state.paywall,
      ),
    );
  }

  /// End-of-session review (Mode 2).
  @override
  Future<void> finishSessionReview() async {
    await _cancelLlm();
    _turns.endUserTurn();
    _pipeline?.transcribing = false;
    _set(
      _state.copyWith(
        phase: SessionPhase.review,
        clearError: true,
        canRetryLlm: false,
      ),
    );
  }

  @override
  void dismissNotice() => _set(_state.copyWith(clearNotice: true));

  void _onMeter(MeterState m) {
    if (_ended) return;
    _set(
      _state.copyWith(
        freeSecondsLeft: m.secondsLeft,
        clearFreeSeconds: m.secondsLeft == null,
        premium: m.premium,
        paywall: m.exhausted && !m.premium,
      ),
    );
  }

  @override
  void setForeground({required bool foreground}) =>
      _meter?.setForeground(foreground: foreground);

  @override
  Future<void> paywallClosed({required bool premium}) async {
    if (!premium) return;
    await _meter?.resumeAfterPurchase();
    if (_ended) return;
    _set(_state.copyWith(paywall: false, premium: true, clearFreeSeconds: true));
  }

  @override
  Future<void> end() async {
    if (_ended) return;
    _ended = true;
    _track(Events.sessionFinished, {
      'mode': config.mode.name,
      'questions': _state.questionsAsked,
      'llm_calls': _state.llmCalls,
    });
    _meter?.dispose();
    await _cancelLlm();
    await _pipelineSub?.cancel();
    await _pipeline?.dispose();
    _pipeline = null;
    await Future.wait([..._writes].map((w) => w.catchError((Object _) {})));
    await setWakelock?.call(enabled: false);
    if (_sessionId != null) await db.endSession(_sessionId!);
    _set(_state.copyWith(phase: SessionPhase.ended));
  }

  // ------------------------------------------------------------------ LLM

  /// Returns true on success, false on error, null if cancelled (the caller
  /// must then stop, since the session has moved on).
  Future<bool?> _runLlm(
    LlmRequest request,
    void Function(String delta) onDelta, {
    required Future<void> Function() retry,
  }) async {
    await _meterReady;
    await _cancelLlm();
    final calls = _state.llmCalls + 1;
    _set(_state.copyWith(llmCalls: calls));
    await db.setSessionLlmCalls(_sessionId!, calls);
    final done = Completer<bool?>();
    _llmDone = done;
    _llmSub = _llm
        .stream(request)
        .listen(
          onDelta,
          onError: (Object e) {
            if (e is LlmException && e.kind == LlmErrorKind.paywall) {
              // The backend says today's free time is gone.
              _meter?.markExhausted();
              _set(_state.copyWith(paywall: true, freeSecondsLeft: 0));
            }
            _track(Events.llmError, {
              'kind': e is LlmException ? e.kind.name : 'unknown',
            });
            _retryLlm = retry;
            _set(
              _state.copyWith(
                error: e is LlmException ? e.userMessage : 'LLM error: $e',
                canRetryLlm: true,
              ),
            );
            if (!done.isCompleted) done.complete(false);
          },
          onDone: () {
            if (!done.isCompleted) done.complete(true);
          },
          cancelOnError: true,
        );
    final result = await done.future;
    return result;
  }

  Future<void> _cancelLlm() async {
    final done = _llmDone;
    _llmDone = null;
    if (done != null && !done.isCompleted) done.complete(null);
    await _llmSub?.cancel();
    _llmSub = null;
  }

  Completer<bool?>? _llmDone;

  /// Keeps the coach's scores with this attempt, and flags a rewrite that
  /// states figures the user's own materials do not (grounded mode only).
  void _readFeedback(CoachFeedback feedback, String question, String answer) {
    final attempts = [..._state.attempts];
    if (attempts.isNotEmpty && attempts.last.attemptNo == _state.attemptNo) {
      attempts[attempts.length - 1] = attempts.last.scored(feedback.overall, {
        for (final e in feedback.dimensions.entries) e.key: e.value.score,
      });
    }
    final rewrite = feedback.rewrite;
    final unsupported = config.cvOnly && rewrite != null
        ? Grounding.unsupported(
            rewrite,
            known: '$_materials\n$question\n$answer',
          )
        : const <String>[];
    _set(
      _state.copyWith(
        attempts: attempts,
        feedbackWarnings: [for (final u in unsupported) _unsupportedWarning(u)],
      ),
    );
  }

  static String _unsupportedWarning(String figure) =>
      '"$figure" in the suggested rewrite is not in your CV or your answer. '
      'Only say it if it is true.';

  /// Analytics must never break a session.
  void _track(String name, Map<String, Object> parameters) {
    try {
      telemetry.event(name, parameters);
    } on Object {
      // Ignored on purpose.
    }
  }

  void _set(SessionViewState next) {
    _state = next;
    onChange(next);
  }
}
