import 'dart:async';
import 'dart:typed_data';

import 'package:ai_interview/audio/pcm.dart';
import 'package:ai_interview/audio/wav.dart';
import 'package:ai_interview/audio/wav_audio_source.dart';
import 'package:ai_interview/session/listening_pipeline.dart';
import 'package:ai_interview/vad/energy_vad.dart';
import 'package:ai_interview/vad/speech_activity.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';
import '../support/tone.dart';

SpeechActivityTracker track(Float32List audio, {List<Duration>? starts}) {
  final t = SpeechActivityTracker(EnergyVad());
  for (var i = 0; i < audio.length; i += 1600) {
    final s = t.add(
      Float32List.sublistView(audio, i, (i + 1600).clamp(0, audio.length)),
    );
    starts?.addAll(s);
  }
  return t;
}

void main() {
  group('PCM', () {
    test('Pcm16Decoder converts and handles odd chunk boundaries', () {
      final bytes = Uint8List.fromList([0x00, 0x40, 0x00, 0xC0]); // 0.5, -0.5
      final d = Pcm16Decoder();
      final a = d.convert(Uint8List.sublistView(bytes, 0, 3));
      final b = d.convert(Uint8List.sublistView(bytes, 3));
      final all = [...a, ...b];
      expect(all, hasLength(2));
      expect(all[0], closeTo(0.5, 1e-4));
      expect(all[1], closeTo(-0.5, 1e-4));
    });

    test('resampleLinear changes length proportionally', () {
      final out = resampleLinear(tone(1, freq: 100), 8000 * 2, 16000);
      expect(out.length, 16000);
      expect(resampleLinear(Float32List(4), 16000, 16000).length, 4);
    });

    test('rmsDb of silence and full-scale', () {
      expect(rmsDb(silence(0.1)), -120);
      expect(rmsDb(tone(0.1, amp: 1)), closeTo(-3, 0.3));
    });
  });

  group('WAV', () {
    test('encode/decode roundtrip at 16 kHz', () {
      final src = tone(0.5, amp: 0.4);
      final back = Wav.decodeTo16kMono(Wav.encodePcm16(src));
      expect(back.length, src.length);
      expect(back[1000], closeTo(src[1000], 1e-3));
    });

    test('resamples other rates to 16 kHz', () {
      final src = tone(1);
      final wav8k = Wav.encodePcm16(src, sampleRate: 8000);
      expect(Wav.decodeTo16kMono(wav8k).length, 32000);
    });

    test('rejects non-WAV and truncated data', () {
      expect(
        () => Wav.decodeTo16kMono(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
      final bad = Wav.encodePcm16(tone(0.1)).sublist(0, 30);
      expect(() => Wav.decodeTo16kMono(bad), throwsFormatException);
    });
  });

  group('SpeechActivityTracker', () {
    test('detects speech start and stop', () {
      final starts = <Duration>[];
      final t = track(concat([silence(0.5), tone(1)]), starts: starts);
      expect(t.inSpeech, isTrue);
      expect(starts, hasLength(1));
      expect(starts.single.inMilliseconds, closeTo(500, 150));

      final stopped = track(concat([silence(0.5), tone(1), silence(1)]));
      expect(stopped.inSpeech, isFalse);
      expect(stopped.lastSpeechEnd.inMilliseconds, closeTo(1500, 100));
    });

    test('short pauses stay inside one speech burst', () {
      final starts = <Duration>[];
      final t = track(
        concat([tone(1), silence(0.2), tone(1), silence(1)]),
        starts: starts,
      );
      expect(starts, hasLength(1));
      expect(t.inSpeech, isFalse);
    });

    test('long pauses start a new burst', () {
      final starts = <Duration>[];
      track(concat([tone(1), silence(1.5), tone(1)]), starts: starts);
      expect(starts, hasLength(2));
    });

    test('silence and quiet noise are not speech', () {
      expect(track(silence(3)).inSpeech, isFalse);
      expect(track(tone(3, amp: 0.001)).inSpeech, isFalse);
    });

    test('suppressUntil treats audio as silence (e.g. the chime)', () {
      final t = SpeechActivityTracker(EnergyVad())
        ..suppressUntil(const Duration(seconds: 2));
      final starts = [...t.add(tone(1.5)), ...t.add(silence(1))];
      expect(starts, isEmpty);
      expect(t.inSpeech, isFalse);
    });

    test('same result regardless of chunk size', () {
      final audio = concat([silence(0.5), tone(1), silence(2)]);
      final small = track(audio);
      final big = SpeechActivityTracker(EnergyVad())..add(audio);
      expect(big.lastSpeechEnd, small.lastSpeechEnd);
      expect(big.now, small.now);
    });

    test('reports the current level', () {
      expect(track(tone(0.5)).levelDb, closeTo(-13.5, 1));
    });
  });

  group('ListeningPipeline', () {
    Future<List<PipelineEvent>> run(
      Float32List audio,
      ScriptedRecognizer recognizer,
    ) async {
      final pipeline = ListeningPipeline(
        source: SamplesAudioSource(audio),
        vad: EnergyVad(),
        recognizer: recognizer,
      );
      final events = <PipelineEvent>[];
      final done = Completer<void>();
      pipeline.events.listen((e) {
        events.add(e);
        if (e is PipelineFinished) done.complete();
      });
      await pipeline.start();
      await done.future.timeout(const Duration(seconds: 10));
      await pipeline.dispose();
      return events;
    }

    test('audio -> partials -> formatted finals, in order', () async {
      final events = await run(
        concat([silence(0.5), tone(1), silence(2), tone(1), silence(2)]),
        ScriptedRecognizer(['TELL ME ABOUT YOURSELF', "I'M SAM"]),
      );
      final finals = events.whereType<PipelineTranscript>().toList();
      expect(finals.map((e) => e.text), ['Tell me about yourself', "I'm sam"]);
      expect(finals.first.start.inMilliseconds, closeTo(500, 200));
      expect(finals.first.end, greaterThan(finals.first.start));
      expect(events.whereType<PipelinePartial>().map((e) => e.text), [
        'Tell',
        "I'm",
      ]);
      expect(events.whereType<PipelineSpeechStarted>(), hasLength(2));
      expect(events.whereType<PipelineTick>(), isNotEmpty);
    });

    test('the chime suppression window is fed as silence', () async {
      final rec = ScriptedRecognizer(['IGNORED']);
      final pipeline = ListeningPipeline(
        source: ManualAudioSource(),
        vad: EnergyVad(),
        recognizer: rec,
      )..suppressFor(const Duration(seconds: 2));
      final source = pipeline.source as ManualAudioSource;
      await pipeline.start();
      await source.feed(tone(1.5));
      await source.feed(silence(1));
      expect(rec.finals, 0, reason: 'a suppressed tone is not speech');
      await pipeline.dispose();
    });

    test('transcribing=false stops feeding and drops text', () async {
      final rec = ScriptedRecognizer(['NOPE']);
      final pipeline = ListeningPipeline(
        source: ManualAudioSource(),
        vad: EnergyVad(),
        recognizer: rec,
      )..transcribing = false;
      final source = pipeline.source as ManualAudioSource;
      final events = <PipelineEvent>[];
      pipeline.events.listen(events.add);
      await pipeline.start();
      await source.feed(concat([tone(1), silence(2)]));
      expect(rec.accepted, 0);
      expect(events.whereType<PipelineTranscript>(), isEmpty);
      pipeline.transcribing = true;
      expect(rec.resets, 1, reason: 'stale state is cleared when resuming');
      await pipeline.dispose();
    });

    test('finalizeNow flushes words still in progress', () async {
      final rec = ScriptedRecognizer(['STILL TALKING']);
      final source = ManualAudioSource();
      final pipeline = ListeningPipeline(
        source: source,
        vad: EnergyVad(),
        recognizer: rec,
      );
      final events = <PipelineEvent>[];
      pipeline.events.listen(events.add);
      await pipeline.start();
      await source.feed(tone(1));
      expect(events.whereType<PipelineTranscript>(), isEmpty);
      await pipeline.finalizeNow();
      await pumpEventQueue();
      expect(
        events.whereType<PipelineTranscript>().single.text,
        'Still talking',
      );
      await pipeline.dispose();
    });

    test('empty and noise-only finals are dropped', () async {
      final events = await run(
        concat([tone(1), silence(2)]),
        ScriptedRecognizer(['   ']),
      );
      expect(events.whereType<PipelineTranscript>(), isEmpty);
    });
  });
}
