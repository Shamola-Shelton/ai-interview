import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/practice_language.dart';
import 'package:ai_interview/session/listening_pipeline.dart';
import 'package:ai_interview/session/session_state.dart';

class SessionConfig {
  const new({
    required this.profileId,
    required this.jobId,
    required this.mode,
    required this.input,
    required this.questionCap,
    this.responseStyle = ResponseStyle.short,
    this.customInstructions = '',
    this.cvOnly = true,
    this.startFullScreen = false,
    this.buildStoryBank = false,
    this.silenceWindow = const Duration(milliseconds: 1200),
    this.answerEndSilence = const Duration(seconds: 3),
    this.firstQuestion,
    this.questionFallback = true,
    this.language = PracticeLanguage.english,
  });

  final int profileId;
  final int? jobId;
  final PracticeMode mode;
  final InputKind input;
  final int questionCap;
  final ResponseStyle responseStyle;
  final String customInstructions;

  /// Every claim must come from the CV and notes (the default). False is the
  /// opt-in "creative examples" mode, where the AI may invent believable
  /// details to fill gaps in the CV.
  final bool cvOnly;
  final bool startFullScreen;

  /// Mode 2: extract a story bank from the CV in the background at start
  /// (cached per CV + job description, so usually free after the first
  /// session).
  final bool buildStoryBank;

  /// Silence that closes one utterance (VAD segmentation).
  final Duration silenceWindow;

  /// Silence that ends the user's answer turn.
  final Duration answerEndSilence;

  /// A question to start with, without waiting to hear one: "practise
  /// again" on the home screen.
  final String? firstQuestion;

  /// Ask the LLM about interviewer lines the keyword rules did not
  /// recognise as a question (mic input only).
  final bool questionFallback;

  /// Language of model answers and coaching.
  final PracticeLanguage language;
}

typedef PipelineFactory = Future<ListeningPipeline> Function(
  void Function(String status) onStatus,
);

typedef WakelockSetter = Future<void> Function({required bool enabled});

typedef LlmClientFactory = LlmClient Function(
  void Function(String model) onFallback,
);

/// Runs one practice session. Mode 1 and Mode 2 share the listening
