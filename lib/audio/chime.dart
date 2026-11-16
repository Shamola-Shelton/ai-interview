import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ai_interview/audio/wav.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

/// Signals "your turn". The tone is synthesised in memory (no asset file).
abstract interface class TurnCue {
  Future<void> play();
  Future<void> dispose();
}

class ChimeCue implements TurnCue {
  new() : _player = AudioPlayer();

  final AudioPlayer _player;
  static final Uint8List _wav = buildChimeWav();

  /// Approximate length; the pipeline ignores audio for this long after
  /// playing so the chime is not mistaken for speech.
  static const duration = Duration(milliseconds: 450);

  @override
  Future<void> play() async {
    await HapticFeedback.mediumImpact();
    try {
      await _player.play(BytesSource(_wav, mimeType: 'audio/wav'), volume: 0.6);
    } on Object {
      // A missing chime should never break the session; the visual cue and
      // haptic still fire.
    }
  }

  @override
  Future<void> dispose() => _player.dispose();

  /// Two short rising tones with a soft envelope.
  static Uint8List buildChimeWav() {
    const rate = 16000;
    final samples = Float32List((rate * 0.42).round());
    void tone(double freq, double start, double length) {
      final s0 = (start * rate).round();
      final n = (length * rate).round();
      for (var i = 0; i < n && s0 + i < samples.length; i++) {
        final t = i / rate;
        final env = math.sin(math.pi * i / n);
        samples[s0 + i] += 0.35 * env * math.sin(2 * math.pi * freq * t);
      }
    }

    tone(880, 0, 0.18);
    tone(1318.5, 0.2, 0.22);
    return Wav.encodePcm16(samples);
  }
}

class SilentCue implements TurnCue {
  @override
  Future<void> play() async {}

  @override
  Future<void> dispose() async {}
}
