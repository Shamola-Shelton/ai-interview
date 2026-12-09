/// Pipeline stage 6: LLM access. Only text is ever sent.
///
/// Calls go to the app's own backend, which holds the provider keys (Gemini,
/// with Groq as backup) and streams the answer back.
abstract interface class LlmClient {
  /// Streams the response text delta by delta. Errors are [LlmException]s.
  Stream<String> stream(LlmRequest request);
}

/// Appended to the stream by a client when the provider stopped at the token
/// cap. Callers pass the accumulated text through [tidyLengthCut] so the user
/// never sees it.
const llmLengthCutNotice = '\n\n[Cut off at the length limit.]';

/// Removes [llmLengthCutNotice] and the unfinished trailing sentence, so a
/// capped response still ends cleanly. Text that was not cut is unchanged.
String tidyLengthCut(String text) {
  if (!text.endsWith(llmLengthCutNotice)) return text;
  final body = text
      .substring(0, text.length - llmLengthCutNotice.length)
      .trimRight();
  final lastEnd = RegExp(r'''[.!?]["')\]]?(?=\s|$)''')
      .allMatches(body)
      .lastOrNull
      ?.end;
  // Keep the partial sentence if dropping it would lose most of the text.
  if (lastEnd == null || lastEnd < body.length * 0.5) {
    return body.isEmpty ? body : '$body…';
  }
  return body.substring(0, lastEnd);
}

class LlmRequest {
  const new({
    required this.cachedPrefix,
    required this.userTurn,
    required this.maxOutputTokens,
    this.reasoningEffort = ReasoningEffort.low,
    this.tier = LlmTier.fast,
  });

  /// CV, job description and session instructions. Kept byte-identical
  /// across calls in a session so the provider's prompt cache can reuse it.
  final String cachedPrefix;

  /// The task, question, and (when relevant) the user's transcribed answer.
  final String userTurn;

  /// Safety cap on visible output. The prompt's word limit controls the
  /// length; this is set well above it so a normal answer is never cut.
  final int maxOutputTokens;

  /// How hard a thinking model reasons before answering. Ignored by models
  /// that do not reason.
  final ReasoningEffort reasoningEffort;

  /// Which models the backend tries first.
  final LlmTier tier;
}

/// [fast]: the cheap, quick model (model answers). [quality]: a stronger
/// model first, for Mode 1 coaching; the backend falls back to [fast].
enum LlmTier { fast, quality }

/// How long a thinking model reasons; the backend sends it upstream as
/// `reasoning_effort`.
enum ReasoningEffort { low, medium }

enum LlmErrorKind {
  /// The app was built without a backend URL.
  notConfigured,

  /// The backend refused this install's token even after re-registering.
  unauthorized,

  /// Too many requests in a short time, or every model was busy.
  rateLimited,

  /// This install used its daily allowance.
  quota,

  /// The free practice time for today is used up.
  paywall,
  network,
  server,
  badRequest,
}

class LlmException implements Exception {
  const new(this.kind, this.message, {this.retryAfter});

  final LlmErrorKind kind;
  final String message;
  final Duration? retryAfter;

  /// Text suitable for showing to the user.
  String get userMessage => switch (kind) {
    LlmErrorKind.notConfigured =>
      'This build has no AI service configured. Reinstall the latest version.',
    LlmErrorKind.unauthorized =>
      'Could not verify this app with the AI service. Try again.',
    LlmErrorKind.rateLimited =>
      'The AI is busy right now.'
          '${retryAfter == null ? ' Try again in a moment.' : ' Try again in ${_wait(retryAfter!)}.'}',
    LlmErrorKind.quota =>
      "You've reached today's practice limit."
          '${retryAfter == null ? '' : ' It resets in ${_wait(retryAfter!)}.'}',
    LlmErrorKind.paywall => "Today's free practice time is used up.",
    LlmErrorKind.network =>
      'Could not reach the AI service. Check your internet connection.',
    LlmErrorKind.server => 'The AI service had an error. Try again.',
    LlmErrorKind.badRequest => 'The request was rejected: $message',
  };

  static String _wait(Duration d) => d.inMinutes >= 60
      ? '${(d.inMinutes / 60).ceil()} h'
      : d.inSeconds >= 60
      ? '${(d.inSeconds / 60).ceil()} min'
      : '${d.inSeconds}s';

  @override
  String toString() => 'LlmException($kind): $message';
}
