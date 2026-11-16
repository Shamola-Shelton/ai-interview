import 'dart:typed_data';

import 'package:ai_interview/audio/audio_source.dart';
import 'package:ai_interview/audio/pcm.dart';
import 'package:ai_interview/vad/vad.dart';

/// Tracks whether someone is speaking, from a [Vad], using the number of
/// samples consumed as the clock (so results are deterministic regardless of
/// chunking).
class SpeechActivityTracker {
  SpeechActivityTracker(
    this.vad, {
    this.threshold = 0.5,
    this.startFrames = 3,
    this.hangover = const Duration(milliseconds: 400),
  });

  final Vad vad;
  final double threshold;

  /// Consecutive speech frames needed before speech is considered started.
  final int startFrames;

  /// Silence tolerated inside speech before it counts as stopped.
  final Duration hangover;

  static const _frame = Vad.frameSamples;
  static const _rate = AudioSource.sampleRate;

  final _pending = <double>[];
  var _samples = 0;
  var _run = 0;
  var _inSpeech = false;
  var _lastSpeechEndSample = 0;
  var _suppressUntilSample = 0;
  var _levelDb = -120.0;

  Duration get now => _at(_samples);

  /// End of the most recent speech frame (zero if none yet).
  Duration get lastSpeechEnd => _at(_lastSpeechEndSample);
  bool get inSpeech => _inSpeech;
  double get levelDb => _levelDb;

  /// Treats audio as silence until [until] (e.g. while the chime plays).
  void suppressUntil(Duration until) {
    _suppressUntilSample = (until.inMicroseconds * _rate / 1e6).round();
  }

  /// Consumes [samples]; returns the times at which speech started.
  List<Duration> add(Float32List samples) {
    final starts = <Duration>[];
    _pending.addAll(samples);
    var offset = 0;
    while (_pending.length - offset >= _frame) {
      final frame = Float32List.fromList(
        _pending.sublist(offset, offset + _frame),
      );
      offset += _frame;
      _process(frame, starts);
    }
    _pending.removeRange(0, offset);
    return starts;
  }

  void reset() {
    _pending.clear();
    _run = 0;
    _inSpeech = false;
    vad.reset();
  }

  void _process(Float32List frame, List<Duration> starts) {
    final frameStart = _samples;
    _samples += frame.length;
    _levelDb = rmsDb(frame);
    final suppressed = frameStart < _suppressUntilSample;
    final isSpeech = !suppressed && vad.speechProbability(frame) >= threshold;
    _run = isSpeech ? _run + 1 : 0;
    if (isSpeech) _lastSpeechEndSample = _samples;
    if (!_inSpeech && _run >= startFrames) {
      _inSpeech = true;
      starts.add(_at(_samples - _run * _frame));
    } else if (_inSpeech && _at(_samples - _lastSpeechEndSample) >= hangover) {
      _inSpeech = false;
    }
  }

  static Duration _at(int samples) =>
      Duration(microseconds: samples * 1000000 ~/ _rate);
}
