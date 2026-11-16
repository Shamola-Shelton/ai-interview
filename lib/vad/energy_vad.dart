import 'dart:typed_data';

import 'package:ai_interview/audio/pcm.dart';
import 'package:ai_interview/vad/vad.dart';

/// Energy-based VAD with an adaptive noise floor.
///
/// A frame counts as speech when its level is at least [marginDb] above the
/// running noise floor and above the absolute [minSpeechDb]. Cheap and
/// dependency-free, but cannot tell speech from other loud sounds.
class EnergyVad implements Vad {
  new({this.minSpeechDb = -45, this.marginDb = 10});

  final double minSpeechDb;
  final double marginDb;

  static const _initialFloor = -65.0;
  double _noiseFloor = _initialFloor;

  double get noiseFloorDb => _noiseFloor;

  @override
  double speechProbability(Float32List frame) {
    final db = rmsDb(frame);
    final threshold = _threshold;
    final p = ((db - threshold) / 6 + 0.5).clamp(0.0, 1.0);
    // Track the floor quickly while quiet, very slowly during speech, so a
    // long answer does not raise the floor into the speech range.
    final alpha = p < 0.5 ? 0.05 : 0.002;
    _noiseFloor += alpha * (db - _noiseFloor);
    if (_noiseFloor < -90) _noiseFloor = -90;
    return p;
  }

  double get _threshold {
    final adaptive = _noiseFloor + marginDb;
    return adaptive > minSpeechDb ? adaptive : minSpeechDb;
  }

  @override
  void reset() => _noiseFloor = _initialFloor;

  @override
  void dispose() {}
}
