import 'dart:typed_data';

/// Pipeline stage 3: streaming on-device speech recognition.
///
/// Audio goes in as it is captured; partial text comes out while the speaker
/// is still talking, and a final result is emitted when the recognizer's
/// endpoint detection decides the sentence is over. Implementation:
/// `SherpaRecognizer` (sherpa-onnx streaming zipformer, runs in a background
/// isolate). Tests use a scripted fake.
sealed class RecognizerEvent {
  const RecognizerEvent();
}

/// Best guess so far for the sentence being spoken (may still change).
class RecognizerPartial extends RecognizerEvent {
  const RecognizerPartial(this.text);
  final String text;
}

/// The sentence is finished; [text] will not change.
class RecognizerFinal extends RecognizerEvent {
  const RecognizerFinal(this.text);
  final String text;
}

class RecognizerError extends RecognizerEvent {
  const RecognizerError(this.error);
  final Object error;
}

abstract interface class SpeechRecognizer {
  Stream<RecognizerEvent> get events;

  /// Loads the model. Throws [RecognizerUnavailable] if that is not possible.
  Future<void> start();

  /// Feeds mono 16 kHz float32 samples. Returns immediately.
  void accept(Float32List samples);

  /// Forces the pending text out as a [RecognizerFinal] and resets. The
  /// future completes once that final (if any) has been emitted.
  Future<void> finalizeCurrent();

  /// Discards any pending text.
  void reset();

  /// Tears down and reloads the recognizer (used when it stops producing
  /// text). Events keep flowing on the same [events] stream.
  Future<void> restart();

  Future<void> dispose();
}

class RecognizerUnavailable implements Exception {
  const RecognizerUnavailable(this.reason);
  final String reason;

  @override
  String toString() =>
      'On-device speech recognition is not available ($reason). '
      'You can still practice with typed questions and answers.';
}
