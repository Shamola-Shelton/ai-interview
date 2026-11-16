import 'dart:typed_data';

/// Pipeline stage 1: audio capture.
///
/// Emits mono 16 kHz float32 PCM in the range [-1, 1], which is the format
/// the speech recognizer expects. Implementations: live microphone and WAV file
/// playback (tests and the in-app transcription test). Audio stays in memory
/// and is never persisted.
abstract interface class AudioSource {
  static const int sampleRate = 16000;

  /// Chunks of samples. The stream ends when [stop] is called or the source
  /// is exhausted.
  Future<Stream<Float32List>> start();

  Future<void> stop();
}

class MicrophonePermissionDenied implements Exception {
  const new();

  @override
  String toString() =>
      'Microphone permission was denied. Allow it in system settings to '
      'practice by voice, or use typed practice.';
}
