import 'dart:async';
import 'dart:typed_data';

import 'package:ai_interview/audio/audio_source.dart';

/// Plays decoded samples through the pipeline in fixed-size chunks.
///
/// With [realtime] false (tests, the in-app file test), chunks are emitted as
/// fast as the consumer reads them. Timing in the pipeline is derived from
/// sample counts, so results are the same either way.
class SamplesAudioSource implements AudioSource {
  new(this.samples, {this.chunkSamples = 1600, this.realtime = false});

  final Float32List samples;
  final int chunkSamples;
  final bool realtime;
  bool _stopped = false;

  @override
  Future<Stream<Float32List>> start() async {
    _stopped = false;
    return _emit();
  }

  Stream<Float32List> _emit() async* {
    for (var i = 0; i < samples.length && !_stopped; i += chunkSamples) {
      final end = (i + chunkSamples).clamp(0, samples.length);
      yield Float32List.sublistView(samples, i, end);
      if (realtime) {
        await Future<void>.delayed(
          Duration(microseconds: (end - i) * 1000000 ~/ AudioSource.sampleRate),
        );
      } else {
        // Yield to the event loop so stop() and UI updates can run.
        await Future<void>.delayed(Duration.zero);
      }
    }
  }

  @override
  Future<void> stop() async => _stopped = true;
}
