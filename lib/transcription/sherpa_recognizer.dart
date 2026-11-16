import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ai_interview/audio/audio_source.dart';
import 'package:ai_interview/transcription/speech_models.dart';
import 'package:ai_interview/transcription/speech_recognizer.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Streaming recognition with sherpa-onnx (Apache-2.0), fully on-device.
///
/// The recognizer lives in its own isolate: audio goes in as transferable
/// buffers and partial/final text comes back as messages, so decoding never
/// blocks the UI thread.
class SherpaRecognizer implements SpeechRecognizer {
  SherpaRecognizer({
    required this.paths,
    this.endpointSilenceSeconds = 0.7,
    this.threads = 2,
  });

  final SpeechModelPaths paths;

  /// Trailing silence after speech that closes a sentence. Lower is faster
  /// but may cut a sentence at a thinking pause.
  final double endpointSilenceSeconds;
  final int threads;

  final _events = StreamController<RecognizerEvent>.broadcast();
  final _acks = <int, Completer<void>>{};
  var _nextAck = 0;
  Isolate? _isolate;
  SendPort? _worker;
  ReceivePort? _inbox;
  Completer<void>? _ready;

  @override
  Stream<RecognizerEvent> get events => _events.stream;

  @override
  Future<void> start() => _spawn();

  Future<void> _spawn() async {
    final inbox = ReceivePort();
    _inbox = inbox;
    final ready = Completer<void>();
    _ready = ready;
    inbox.listen(_onMessage);
    try {
      _isolate = await Isolate.spawn(
        _workerMain,
        _WorkerConfig(
          reply: inbox.sendPort,
          encoder: paths.encoder,
          decoder: paths.decoder,
          joiner: paths.joiner,
          tokens: paths.tokens,
          threads: threads,
          endpointSilence: endpointSilenceSeconds,
        ),
      );
    } on Object catch (e) {
      throw RecognizerUnavailable('$e');
    }
    await ready.future.timeout(
      const Duration(seconds: 60),
      onTimeout: () =>
          throw const RecognizerUnavailable('model load timed out'),
    );
  }

  /// Kills the current worker isolate (even if it is hung) and loads a
  /// fresh one. Audio sent meanwhile is dropped.
  @override
  Future<void> restart() async {
    if (_events.isClosed) return;
    _teardownWorker();
    await _spawn();
  }

  void _teardownWorker() {
    _worker?.send(['dispose']);
    _worker = null;
    for (final a in _acks.values) {
      if (!a.isCompleted) a.complete();
    }
    _acks.clear();
    final isolate = _isolate;
    _isolate = null;
    if (isolate != null) {
      unawaited(
        Future<void>.delayed(
          const Duration(seconds: 2),
          () => isolate.kill(priority: Isolate.immediate),
        ),
      );
    }
    _inbox?.close();
    _inbox = null;
  }

  void _onMessage(Object? message) {
    if (message is! List<Object?> || message.isEmpty) return;
    if (_events.isClosed) return;
    switch (message[0]) {
      case 'ready':
        _worker = message[1]! as SendPort;
        _ready?.complete();
      case 'partial':
        _events.add(RecognizerPartial(message[1]! as String));
      case 'final':
        _events.add(RecognizerFinal(message[1]! as String));
      case 'ack':
        _acks.remove(message[1])?.complete();
      case 'error':
        final error = message[1]! as String;
        if (_ready != null && !_ready!.isCompleted) {
          _ready!.completeError(RecognizerUnavailable(error));
        } else {
          _events.add(RecognizerError(error));
        }
    }
  }

  @override
  void accept(Float32List samples) {
    _worker?.send([
      'audio',
      TransferableTypedData.fromList([samples]),
    ]);
  }

  @override
  Future<void> finalizeCurrent() {
    final worker = _worker;
    if (worker == null) return Future.value();
    final id = _nextAck++;
    final done = Completer<void>();
    _acks[id] = done;
    worker.send(['finalize', id]);
    return done.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => _acks.remove(id)?.complete(),
    );
  }

  @override
  void reset() => _worker?.send(['reset']);

  @override
  Future<void> dispose() async {
    _teardownWorker();
    await _events.close();
  }
}

class _WorkerConfig {
  const _WorkerConfig({
    required this.reply,
    required this.encoder,
    required this.decoder,
    required this.joiner,
    required this.tokens,
    required this.threads,
    required this.endpointSilence,
  });

  final SendPort reply;
  final String encoder;
  final String decoder;
  final String joiner;
  final String tokens;
  final int threads;
  final double endpointSilence;
}

/// Isolate entry point. Everything native lives here.
void _workerMain(_WorkerConfig c) {
  late final sherpa.OnlineRecognizer recognizer;
  late sherpa.OnlineStream stream;
  try {
    sherpa.initBindings();
    recognizer = sherpa.OnlineRecognizer(
      sherpa.OnlineRecognizerConfig(
        model: sherpa.OnlineModelConfig(
          transducer: sherpa.OnlineTransducerModelConfig(
            encoder: c.encoder,
            decoder: c.decoder,
            joiner: c.joiner,
          ),
          tokens: c.tokens,
          numThreads: c.threads,
          debug: false,
        ),
        // rule1: nothing decoded yet; rule2: trailing silence after speech
        // (the one that matters); rule3: hard cap on sentence length.
        rule2MinTrailingSilence: c.endpointSilence,
      ),
    );
    stream = recognizer.createStream();
  } on Object catch (e) {
    c.reply.send(['error', '$e']);
    return;
  }

  final inbox = ReceivePort();
  var lastPartial = '';
  var samplesSincePartialChange = 0;
  final maxStaleSamples = ((c.endpointSilence + 0.55) * AudioSource.sampleRate)
      .round();

  void resetStream() {
    stream.free();
    stream = recognizer.createStream();
    lastPartial = '';
    samplesSincePartialChange = 0;
  }

  void decodeAvailable() {
    final r = recognizer;
    final s = stream;
    while (r.isReady(s)) {
      r.decode(s);
    }
  }

  void emitPartial() {
    final text = recognizer.getResult(stream).text.trim();
    if (text.isNotEmpty && text != lastPartial) {
      lastPartial = text;
      samplesSincePartialChange = 0;
      c.reply.send(['partial', text]);
    }
  }

  void emitFinalAndReset() {
    final text = recognizer.getResult(stream).text.trim();
    if (text.isNotEmpty) c.reply.send(['final', text]);
    resetStream();
  }

  inbox.listen((Object? message) {
    if (message is! List<Object?>) return;
    try {
      switch (message[0]) {
        case 'audio':
          final bytes = (message[1]! as TransferableTypedData).materialize();
          final samples = bytes.asFloat32List();
          stream.acceptWaveform(
            samples: samples,
            sampleRate: AudioSource.sampleRate,
          );
          final prevPartial = lastPartial;
          decodeAvailable();
          emitPartial();
          if (lastPartial.isNotEmpty && lastPartial == prevPartial) {
            samplesSincePartialChange += samples.length;
          }
          if (recognizer.isEndpoint(stream) ||
              (lastPartial.isNotEmpty &&
                  samplesSincePartialChange >= maxStaleSamples)) {
            emitFinalAndReset();
          }
        case 'finalize':
          // Pad with silence so the last words are flushed through the
          // model's look-ahead, then force out whatever is pending.
          stream.acceptWaveform(
            samples: Float32List(AudioSource.sampleRate ~/ 2),
            sampleRate: AudioSource.sampleRate,
          );
          decodeAvailable();
          emitFinalAndReset();
          c.reply.send(['ack', message[1]]);
        case 'reset':
          resetStream();
        case 'dispose':
          stream.free();
          recognizer.free();
          inbox.close();
      }
    } on Object catch (e) {
      c.reply.send(['error', '$e']);
    }
  });
  c.reply.send(['ready', inbox.sendPort]);
}
