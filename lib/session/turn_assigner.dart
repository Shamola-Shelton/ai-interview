/// Time-based turn-taking (pipeline stage 4).
///
/// Known limitation: there is no speaker diarization. After a question is
/// detected, any speech that *starts* after the user's turn begins is
/// assigned to the user, until [answerEndSilence] of silence. The user should
/// pause the interview video while answering.
library;

enum Speaker { interviewer, user }

enum TurnEndReason {
  /// The user spoke, then was silent for the configured window.
  silence,

  /// The user never started speaking.
  noAnswer,

  /// The answer exceeded [TurnAssigner.maxAnswer].
  maxLength,
}

class TurnAssigner {
  new({
    required this.answerEndSilence,
    this.noAnswerTimeout = const Duration(seconds: 15),
    this.maxAnswer = const Duration(minutes: 4),
  });

  final Duration answerEndSilence;
  final Duration noAnswerTimeout;
  final Duration maxAnswer;

  Duration? _turnStart;
  Duration? _lastUserSpeechEnd;
  bool _userSpeaking = false;

  bool get isUserTurn => _turnStart != null;
  Duration? get turnStart => _turnStart;

  /// Whether the user has started speaking during this turn.
  bool get userHasSpoken => _lastUserSpeechEnd != null || _userSpeaking;

  void beginUserTurn(Duration now) {
    _turnStart = now;
    _lastUserSpeechEnd = null;
    _userSpeaking = false;
  }

  void endUserTurn() {
    _turnStart = null;
    _userSpeaking = false;
  }

  /// Speaker for an utterance that started at [utteranceStart].
  Speaker assign(Duration utteranceStart) {
    final start = _turnStart;
    if (start != null && utteranceStart >= start) return Speaker.user;
    return Speaker.interviewer;
  }

  void onSpeechStarted(Duration at) {
    final start = _turnStart;
    if (start != null && at >= start) _userSpeaking = true;
  }

  /// Called with the latest VAD state. Returns why the turn should end, or
  /// null to keep listening.
  TurnEndReason? tick({
    required Duration now,
    required bool inSpeech,
    required Duration lastSpeechEnd,
  }) {
    final start = _turnStart;
    if (start == null) return null;
    if (inSpeech) {
      _userSpeaking = true;
    } else if (_userSpeaking && lastSpeechEnd >= start) {
      _userSpeaking = false;
      _lastUserSpeechEnd = lastSpeechEnd;
    }
    if (now - start >= maxAnswer) return TurnEndReason.maxLength;
    if (inSpeech) return null;
    final lastEnd = _lastUserSpeechEnd;
    if (lastEnd == null) {
      return now - start >= noAnswerTimeout ? TurnEndReason.noAnswer : null;
    }
    return now - lastEnd >= answerEndSilence ? TurnEndReason.silence : null;
  }
}
