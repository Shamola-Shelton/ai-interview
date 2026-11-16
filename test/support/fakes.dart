import 'dart:async';
import 'dart:typed_data';

import 'package:ai_interview/audio/audio_source.dart';
import 'package:ai_interview/audio/chime.dart';
import 'package:ai_interview/audio/pcm.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/transcription/speech_recognizer.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mocked LLM: no network. Records every request.
class FakeLlm implements LlmClient {
  final requests = <LlmRequest>[];
  final responses = <List<String>>[];
  LlmException? failNext;

  void respond(String text) =>
      responses.add([for (final w in text.split(' ')) '$w ']);

  @override
  Stream<String> stream(LlmRequest request) async* {
    requests.add(request);
    final error = failNext;
    if (error != null) {
      failNext = null;
      throw error;
    }
    final chunks = responses.isEmpty ? ['ok'] : responses.removeAt(0);
    for (final c in chunks) {
      await Future<void>.delayed(Duration.zero);
      yield c;
    }
  }
}

/// Audio source the test feeds by hand, so timing is fully deterministic.
class ManualAudioSource implements AudioSource {
  final _controller = StreamController<Float32List>();
  bool stopped = false;

  @override
  Future<Stream<Float32List>> start() async => _controller.stream;

  /// Feeds [samples] in 100 ms chunks, letting async work settle after each.
  Future<void> feed(Float32List samples) async {
    for (var i = 0; i < samples.length; i += 1600) {
      _controller.add(
        Float32List.sublistView(
          samples,
          i,
          (i + 1600).clamp(0, samples.length),
        ),
      );
      await pumpEventQueue(times: 30);
    }
  }

  @override
  Future<void> stop() async {
    stopped = true;
    if (!_controller.isClosed) await _controller.close();
  }
}

/// A fake streaming recognizer that endpoints from the audio itself, like the
/// real one: a partial appears when loud audio starts, and a final (the next
/// scripted line) once [endpointSilence] of quiet follows.
class ScriptedRecognizer implements SpeechRecognizer {
  ScriptedRecognizer(
    this.lines, {
    this.endpointSilence = const Duration(milliseconds: 700),
  });

  /// Raw recognizer output, one per sentence (the real models emit CAPS).
  final List<String> lines;
  final Duration endpointSilence;
  var finals = 0;
  var resets = 0;
  var accepted = 0;
  final _events = StreamController<RecognizerEvent>.broadcast();
  var _inSegment = false;
  var _quietSamples = 0;

  @override
  Stream<RecognizerEvent> get events => _events.stream;

  @override
  Future<void> start() async {}

  @override
  void accept(Float32List samples) {
    accepted += samples.length;
    final loud = rmsDb(samples) > -45;
    if (loud) {
      _quietSamples = 0;
      if (!_inSegment) {
        _inSegment = true;
        final next = finals < lines.length ? lines[finals] : '';
        final first = next.split(' ').first;
        if (first.isNotEmpty) _events.add(RecognizerPartial(first));
      }
      return;
    }
    if (!_inSegment) return;
    _quietSamples += samples.length;
    if (_quietSamples >= endpointSilence.inMicroseconds * 16000 ~/ 1000000) {
      _emitFinal();
    }
  }

  void _emitFinal() {
    _inSegment = false;
    _quietSamples = 0;
    final text = finals < lines.length ? lines[finals] : '';
    finals++;
    _events.add(RecognizerFinal(text));
  }

  @override
  Future<void> finalizeCurrent() async {
    if (_inSegment) _emitFinal();
  }

  @override
  void reset() {
    resets++;
    _inSegment = false;
    _quietSamples = 0;
  }

  var restarts = 0;

  @override
  Future<void> restart() async {
    restarts++;
    reset();
  }

  @override
  Future<void> dispose() async => _events.close();
}

class CountingCue implements TurnCue {
  var plays = 0;

  @override
  Future<void> play() async => plays++;

  @override
  Future<void> dispose() async {}
}

AppDatabase memoryDb() => AppDatabase(NativeDatabase.memory());

/// A profile with a CV and a job description.
Future<({int profileId, int jobId})> seedProfile(AppDatabase db) async {
  final profileId = await db.createProfile(
    name: 'Sam',
    targetRole: 'Backend Engineer',
  );
  await db.addDocument(
    profileId: profileId,
    title: 'CV',
    kind: 'cv',
    sourceFormat: 'txt',
    body: 'Led a migration to Postgres at Acme.',
  );
  final jobId = await db.addJob(
    profileId: profileId,
    title: 'Acme',
    body: 'Senior backend engineer',
  );
  return (profileId: profileId, jobId: jobId);
}
