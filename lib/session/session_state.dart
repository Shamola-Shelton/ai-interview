import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/session/speech_metrics.dart';
import 'package:ai_interview/session/turn_assigner.dart';

enum PracticeMode {
  /// Mode 1: answer, then get coaching.
  coach,

  /// Mode 2: get a model answer for each question, then review at the end.
  model;

  String get label => switch (this) {
    coach => 'Answer, then coach',
    model => 'Question, then model answer',
  };

  /// Name on the home screen and the mode's own setup screen.
  String get title => switch (this) {
    coach => 'Practice & get coached',
    model => 'See model answers',
  };

  String get pitch => switch (this) {
    coach =>
      'Answer each question out loud. Get feedback on content, structure '
          'and delivery, then retry.',
    model =>
      'Hear a question, get a strong answer built from your CV, then '
          'practise saying it.',
  };

  static PracticeMode fromName(String? name) =>
      values.where((m) => m.name == name).firstOrNull ?? coach;
}

/// How the model formats its answers.
enum ResponseStyle {
  brief,
  short,
  longParagraphs,
  bullets,
  star,
  outline;

  String get label => switch (this) {
    brief => 'Brief',
    short => 'Short',
    longParagraphs => 'Long paragraphs',
    bullets => 'Bullets',
    star => 'STAR format',
    outline => 'Outline',
  };

  String get description => switch (this) {
    brief => '1–2 crisp sentences (under 35 words)',
    short => '1 short paragraph of 3–4 sentences (50–65 words)',
    longParagraphs =>
      'Full flowing paragraphs with deep detail (220–300 words)',
    bullets => 'Scannable "-" bullet points for quick reading',
    star => 'Labelled Situation, Task, Action, and Result sections',
    outline => 'Key talking points with an opening hook and closing takeaway',
  };

  /// Safety cap, roughly twice the word limit in [promptInstruction]. The
  /// prompt controls length; a cap close to the limit cuts answers
  /// mid-sentence whenever the model runs a little long.
  int get maxOutputTokens => switch (this) {
    brief => 160,
    short => 260,
    longParagraphs => 800,
    bullets => 400,
    star => 520,
    outline => 440,
  };

  /// The word limit stated in [promptInstruction], used by the answer
  /// evaluation.
  int get maxWords => switch (this) {
    brief => 35,
    short => 65,
    longParagraphs => 300,
    bullets => 110,
    star => 160,
    outline => 140,
  };

  /// Longer structured answers benefit from more thinking: matching the best
  /// CV story to the question matters more than a second of latency.
  ReasoningEffort get reasoningEffort => switch (this) {
    longParagraphs || star => ReasoningEffort.medium,
    _ => ReasoningEffort.low,
  };

  String get promptInstruction => switch (this) {
    brief =>
      'Response format: Brief. '
          'STRICT LENGTH LIMIT: Write ONLY 1–2 short, natural spoken sentences '
          '(maximum 35 words total) in a single compact paragraph. Answer the '
          'exact question in your very first words and back it with one concrete '
          'decision, fact, or metric. Do NOT write multiple paragraphs, bullet '
          'points, or a STAR breakdown.',
    short =>
      'Response format: Short. '
          'STRICT LENGTH LIMIT: Write ONLY 1 short paragraph of 3–4 natural '
          'spoken sentences (50–65 words maximum, about 25 seconds aloud). '
          'Sentence 1 must directly answer the specific question asked; the '
          'middle sentence(s) explain what you specifically did or why; the last '
          'sentence lands the concrete outcome. Do NOT write a second paragraph '
          'or use bullet points.',
    longParagraphs =>
      'Response format: Long paragraphs. Write 2–3 flowing, natural spoken '
          'paragraphs (about 200–280 words) that answer the specific question '
          'with senior-level depth. Explain the concrete context or trade-off, '
          'the exact decisions and actions you took, why you chose that approach '
          'over alternatives, and the measurable result. Use flowing paragraphs '
          'only, with no bullet points.',
    bullets =>
      'Response format: Bullets. Write 3–5 crisp "-" bullet points (at '
          'most 110 words total) that directly answer the specific question and '
          'are easy to glance at while speaking. Each bullet must be one natural '
          'spoken sentence with a concrete point, action, or outcome.',
    star =>
      'Response format: STAR. Structure the response into four labelled '
          'spoken parts ("Situation:", "Task:", "Action:", "Result:") in first '
          'person (1–2 natural sentences per part, at most 160 words total), '
          'tailored directly to the specific question asked.',
    outline =>
      'Response format: Outline. Start with a 1-sentence "Opening:" that '
          'directly answers the specific question, then 3–4 short "-" bullet '
          'talking points with concrete evidence, and finish with a 1-sentence '
          '"Takeaway:" (at most 140 words total).',
  };

  static ResponseStyle fromName(String? name) =>
      ResponseStyle.values.where((s) => s.name == name).firstOrNull ??
      ResponseStyle.short;
}

/// One-tap adjustments to a model answer (Mode 2).
enum AnswerRefinement {
  differentExample,
  shorter,
  moreTechnical,
  moreSpecific;

  String get label => switch (this) {
    differentExample => 'Different example',
    shorter => 'Shorter',
    moreTechnical => 'More technical',
    moreSpecific => 'More specific',
  };

  String get instruction => switch (this) {
    differentExample =>
      'Rewrite it using a DIFFERENT role, project, or story from the '
          'candidate materials than the previous answer used.',
    shorter =>
      'Rewrite it about 40% shorter. Keep the direct answer and the single '
          'strongest piece of evidence; cut everything else.',
    moreTechnical =>
      'Rewrite it with more technical depth: name the specific tools, '
          'design choices, trade-offs, and failure modes involved.',
    moreSpecific =>
      'Rewrite it to be more concrete: name the employer or project, the '
          'exact action the candidate took, and any number or outcome from the '
          'materials. Remove every vague phrase.',
  };
}

enum InputKind { mic, typed }

enum SessionPhase {
  /// Loading or downloading models, starting the mic.
  preparing,

  /// Waiting for an interviewer question.
  listening,

  /// Mode 2: streaming the model answer.
  generatingModelAnswer,

  /// Mode 2: model answer shown; ready for the next question.
  modelAnswerReady,

  /// Recording (or typing) the user's answer (Mode 1).
  userTurn,

  /// Turn ended; transcribing the last of the answer (Mode 1).
  finishing,

  /// Streaming feedback (Mode 1).
  generatingFeedback,

  /// Feedback shown (Mode 1) or end-of-session review (Mode 2).
  review,

  ended,
}

class TranscriptLine {
  const new(this.speaker, this.text, this.start);
  final Speaker speaker;
  final String text;
  final Duration start;
}

class AttemptSummary {
  const new(
    this.attemptNo,
    this.metrics, {
    this.score,
    this.dimensions = const {},
  });
  final int attemptNo;
  final SpeechMetrics metrics;

  /// The coach's overall score out of 10, once the feedback has arrived.
  final double? score;

  /// The coach's score for each dimension (structure, specificity...).
  final Map<FeedbackDimension, double> dimensions;

  /// This attempt with the coach's scores filled in.
  AttemptSummary scored(double? score, Map<FeedbackDimension, double> dims) =>
      AttemptSummary(attemptNo, metrics, score: score, dimensions: dims);
}

class QuestionReviewItem {
  const new({required this.question, required this.modelAnswer});
  final String question;
  final String modelAnswer;
}

class SessionViewState {
  const new({
    required this.mode,
    required this.input,
    required this.questionCap,
    this.responseStyle = ResponseStyle.short,
    this.phase = SessionPhase.preparing,
    this.status = '',
    this.lines = const [],
    this.question,
    this.heardQuestion,
    this.modelAnswer = '',
    this.answerSaved = false,
    this.modelAnswerVisible = false,
    this.answerText = '',
    this.output = '',
    this.llmCalls = 0,
    this.questionsAsked = 0,
    this.attemptNo = 0,
    this.attempts = const [],
    this.feedbackWarnings = const [],
    this.reviewItems = const [],
    this.error,
    this.notice,
    this.audioUnavailable,
    this.levelDb = -120,
    this.livePartial = '',
    this.turnElapsed = Duration.zero,
    this.canRetryLlm = false,
    this.freeSecondsLeft,
    this.premium = false,
    this.paywall = false,
  });

  final PracticeMode mode;
  final InputKind input;
  final int questionCap;
  final ResponseStyle responseStyle;
  final SessionPhase phase;

  /// Short progress text (e.g. model download percentage).
  final String status;

  /// Recent finalized transcript lines (newest last).
  final List<TranscriptLine> lines;
  final String? question;

  /// Mode 2: the question as the model understood it, with speech
  /// recognition errors fixed. Null when it matches [question] or was typed.
  final String? heardQuestion;
  final String modelAnswer;

  /// Mode 2: the current model answer was saved to the answer library.
  final bool answerSaved;
  final bool modelAnswerVisible;

  /// The user's answer so far (live transcript or typed).
  final String answerText;

  /// Feedback text being streamed.
  final String output;
  final int llmCalls;
  final int questionsAsked;
  final int attemptNo;

  /// Attempts at the current question, for improvement tracking.
  final List<AttemptSummary> attempts;

  /// Things to double-check in the feedback just shown, for example figures
  /// in the suggested rewrite that are not in the user's CV.
  final List<String> feedbackWarnings;

  /// Questions and model answers collected during the session for end-of-session review.
  final List<QuestionReviewItem> reviewItems;

  /// Error for the current step (shown inline, session continues).
  final String? error;

  /// Non-error information (e.g. switched to fallback model).
  final String? notice;

  /// Set when audio could not start; the session continues as typed.
  final String? audioUnavailable;
  final double levelDb;

  /// Words heard so far in the sentence being spoken (not yet final).
  final String livePartial;
  final Duration turnElapsed;

  /// True when the last LLM call failed and can be retried.
  final bool canRetryLlm;

  /// Free practice time left today, counting down while the screen is open.
  /// Null for premium users, and while it is not yet known.
  final int? freeSecondsLeft;
  final bool premium;

  /// The free time is used up: the paywall is due.
  final bool paywall;

  bool get capReached => questionsAsked >= questionCap;
  bool get usesMic => input == InputKind.mic && audioUnavailable == null;

  SessionViewState copyWith({
    ResponseStyle? responseStyle,
    SessionPhase? phase,
    String? status,
    List<TranscriptLine>? lines,
    String? question,
    String? heardQuestion,
    bool clearHeardQuestion = false,
    String? modelAnswer,
    bool? answerSaved,
    bool? modelAnswerVisible,
    String? answerText,
    String? output,
    int? llmCalls,
    int? questionsAsked,
    int? attemptNo,
    List<AttemptSummary>? attempts,
    List<String>? feedbackWarnings,
    List<QuestionReviewItem>? reviewItems,
    String? error,
    bool clearError = false,
    String? notice,
    bool clearNotice = false,
    String? audioUnavailable,
    double? levelDb,
    String? livePartial,
    Duration? turnElapsed,
    bool? canRetryLlm,
    int? freeSecondsLeft,
    bool clearFreeSeconds = false,
    bool? premium,
    bool? paywall,
  }) => SessionViewState(
    mode: mode,
    input: input,
    questionCap: questionCap,
    responseStyle: responseStyle ?? this.responseStyle,
    phase: phase ?? this.phase,
    status: status ?? this.status,
    lines: lines ?? this.lines,
    question: question ?? this.question,
    heardQuestion: clearHeardQuestion
        ? null
        : heardQuestion ?? this.heardQuestion,
    modelAnswer: modelAnswer ?? this.modelAnswer,
    answerSaved: answerSaved ?? this.answerSaved,
    modelAnswerVisible: modelAnswerVisible ?? this.modelAnswerVisible,
    answerText: answerText ?? this.answerText,
    output: output ?? this.output,
    llmCalls: llmCalls ?? this.llmCalls,
    questionsAsked: questionsAsked ?? this.questionsAsked,
    attemptNo: attemptNo ?? this.attemptNo,
    attempts: attempts ?? this.attempts,
    feedbackWarnings: feedbackWarnings ?? this.feedbackWarnings,
    reviewItems: reviewItems ?? this.reviewItems,
    error: clearError ? null : error ?? this.error,
    notice: clearNotice ? null : notice ?? this.notice,
    audioUnavailable: audioUnavailable ?? this.audioUnavailable,
    levelDb: levelDb ?? this.levelDb,
    livePartial: livePartial ?? this.livePartial,
    turnElapsed: turnElapsed ?? this.turnElapsed,
    canRetryLlm: canRetryLlm ?? this.canRetryLlm,
    freeSecondsLeft: clearFreeSeconds
        ? null
        : freeSecondsLeft ?? this.freeSecondsLeft,
    premium: premium ?? this.premium,
    paywall: paywall ?? this.paywall,
  );
}

/// User actions available on the live session screen. Implemented by
/// `SessionEngine`; widget tests use a fake.
abstract interface class SessionActions {
  Future<void> submitTypedQuestion(String text);
  Future<void> treatAsQuestion([String? text]);
  void toggleModelAnswer();
  Future<void> refineModelAnswer(AnswerRefinement refinement);
  Future<void> saveModelAnswer();
  void setResponseStyle(ResponseStyle style);
  Future<void> finishAnswer();
  Future<void> submitTypedAnswer(String text);

  /// Replaces the transcript of the answer just coached and coaches it again.
  Future<void> correctAnswer(String text);
  Future<void> retry();
  Future<void> retryLlm();
  Future<void> nextQuestion();
  Future<void> finishSessionReview();
  Future<void> restartListening();
  void dismissNotice();
  Future<void> end();

  /// The app went to the background or came back. Free practice time is
  /// only counted while it is in the foreground.
  void setForeground({required bool foreground});

  /// The paywall was closed; [premium] is true if the user subscribed.
  Future<void> paywallClosed({required bool premium});
}
