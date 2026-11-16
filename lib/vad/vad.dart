import 'dart:typed_data';

/// Pipeline stage 2: voice activity detection.
///
/// Text and sentence endpoints come from the streaming recognizer; the VAD
/// only drives the level meter and turn-taking (when did the user start and
/// stop speaking). `EnergyVad` is the implementation.
abstract interface class Vad {
  /// Samples per frame this VAD expects (32 ms at 16 kHz).
  static const frameSamples = 512;

  /// Returns the probability (0..1) that [frame] contains speech.
  double speechProbability(Float32List frame);

  void reset();

  void dispose();
}
