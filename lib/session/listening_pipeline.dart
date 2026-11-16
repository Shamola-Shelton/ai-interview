import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ai_interview/audio/audio_source.dart';
import 'package:ai_interview/audio/pcm.dart';
import 'package:ai_interview/transcription/speech_recognizer.dart';
import 'package:ai_interview/transcription/transcript_formatter.dart';
import 'package:ai_interview/vad/speech_activity.dart';
import 'package:ai_interview/vad/vad.dart';

sealed class PipelineEvent {
  const PipelineEvent();
}

class PipelineSpeechStarted extends PipelineEvent {
  const PipelineSpeechStarted(this.at);
  final Duration at;
}

/// Live text for the sentence being spoken (changes as more is heard).
class PipelinePartial extends PipelineEvent {
  const PipelinePartial(this.text);
  final String text;
}

/// A finished sentence.
class PipelineTranscript extends PipelineEvent {
  const PipelineTranscript(this.text, this.start, this.end);
  final String text;
  final Duration start;
  final Duration end;
}

/// Emitted after every audio chunk with the current speech state.
class PipelineTick extends PipelineEvent {
  const PipelineTick({
    required this.now,
    required this.inSpeech,
    required this.lastSpeechEnd,
    required this.levelDb,
  });
  final Duration now;
  final bool inSpeech;
  final Duration lastSpeechEnd;
  final double levelDb;
}

class PipelineFailure extends PipelineEvent {
  const PipelineFailure(this.error);
  final Object error;
}

/// The audio source ended and the last sentence was finalized.
class PipelineFinished extends PipelineEvent {
  const PipelineFinished();
}

/// A stalled mic or recognizer was restarted automatically (or manually).
class PipelineRecovered extends PipelineEvent {
  const PipelineRecovered(this.reason);
  final String reason;
}

/// Audio capture -> streaming recognition, with speech-activity tracking for
/// turn-taking. Shared by Mode 1 and Mode 2. Each stage is injected so it can
/// be swapped (mic vs WAV file, sherpa vs a scripted fake in tests).
class ListeningPipeline {
  ListeningPipeline({
    required this.source,
    required Vad vad,
    required this.recognizer,
    this.selfHeal = false,
  }) : _activity = SpeechActivityTracker(vad);

  final AudioSource source;
  final SpeechRecognizer recognizer;
  final SpeechActivityTracker _activity;
  final _events = StreamController<PipelineEvent>.broadcast();
  StreamSubscription<Float32List>? _sub;
  StreamSubscription<RecognizerEvent>? _recognizerSub;
  var _transcribing = true;
  var _suppressUntil = Duration.zero;
  Duration? _vadStart;
  Duration? _segmentStart;

  Stream<PipelineEvent> get events => _events.stream;
  Duration get now => _activity.now;

  /// When false, audio is not fed to the recognizer and finals are dropped
  /// (e.g. while the LLM is generating or the user is studying an answer).
  // ignore: avoid_setters_without_getters
  set transcribing(bool value) {
    if (value && !_transcribing) {
      recognizer.reset();
      _segmentStart = null;
      _vadStart = null;
    }
    _transcribing = value;
  }

  /// Resets the recognizer stream and resumes listening cleanly for the next
  /// question, even if [transcribing] was already true.
  void resetListening() {
    recognizer.reset();
    _segmentStart = null;
    _vadStart = null;
    _transcribing = true;
  }

  /// Ignore audio for [duration] from now (e.g. while the chime plays).
  void suppressFor(Duration duration) {
    _suppressUntil = _activity.now + duration;
    _activity.suppressUntil(_suppressUntil);
  }

  Future<void> start() async {
    _recognizerSub = recognizer.events.listen(_onRecognizer);
    await recognizer.start();
    await _startAudio();
    if (selfHeal) {
      _clock.start();
      _lastAudioMs = _clock.elapsedMilliseconds;
      _watchdog = Timer.periodic(const Duration(seconds: 1), (_) {
        unawaited(_checkHealth());
      });
    }
  }

  Future<void> _startAudio() async {
    final stream = await source.start();
    _sub = stream.listen(
      _onAudio,
      onError: (Object e) {
        if (selfHeal && !_stopping) {
          unawaited(_recover(restartAudio: true, reason: 'microphone error'));
        } else {
          _emit(PipelineFailure(e));
        }
      },
      onDone: () async {
        if (selfHeal && !_stopping) {
          // The OS stopped the mic (audio focus, screen lock, another app).
          await _recover(restartAudio: true, reason: 'microphone stopped');
          return;
        }
        await recognizer.finalizeCurrent();
        _emit(const PipelineFinished());
      },
    );
  }

  // ------------------------------------------------------------ self-heal

  /// When true (live mic), the pipeline restarts the mic if audio stops
  /// arriving and restarts the recognizer if speech is heard but no text
  /// comes back, and boosts quiet input before recognition.
  final bool selfHeal;

  final _clock = Stopwatch();
  Timer? _watchdog;
  var _stopping = false;
  var _recovering = false;
  var _lastAudioMs = 0;
  var _lastRecoveryMs = -100000;
  var _speechSinceTextMs = 0;
  double _gain = 1;
  double _speechLevelDb = -30;

  static const _audioStallMs = 3000;
  static const _speechWithoutTextMs = 7000;
  static const _minRecoveryGapMs = 15000;
  static const _targetDb = -20.0;
  static const _maxGain = 8.0;

  Future<void> _checkHealth() async {
    if (_stopping || _recovering) return;
    final now = _clock.elapsedMilliseconds;
    if (now - _lastAudioMs > _audioStallMs) {
      await _recover(restartAudio: true, reason: 'no audio from microphone');
      return;
    }
    if (_transcribing &&
        _speechSinceTextMs > _speechWithoutTextMs &&
        now - _lastRecoveryMs > _minRecoveryGapMs) {
      await _recover(restartAudio: false, reason: 'speech heard but no text');
    }
  }

  /// Restarts the stalled stage. Public so the user can force it.
  Future<void> restart() => _recover(restartAudio: true, reason: 'manual');

  Future<void> _recover({
    required bool restartAudio,
    required String reason,
    bool restartRecognizer = true,
  }) async {
    if (_stopping || _recovering) return;
    _recovering = true;
    _lastRecoveryMs = _clock.elapsedMilliseconds;
    try {
      if (restartAudio) {
        await _sub?.cancel();
        _sub = null;
        try {
          await source.stop();
        } on Object {
          // Ignore: we start again below.
        }
        await _startAudio();
      }
      if (restartRecognizer) {
        await recognizer.restart();
      }
      _segmentStart = null;
      _vadStart = null;
      _speechSinceTextMs = 0;
      _lastAudioMs = _clock.elapsedMilliseconds;
      _emit(PipelineRecovered(reason));
    } on Object catch (e) {
      _emit(PipelineFailure(e));
    } finally {
      _recovering = false;
    }
  }

  /// Boosts quiet input (phone far from the speaker) toward [_targetDb]
  /// for the recognizer only; VAD and levels still see the raw audio.
  Float32List _applyGain(Float32List chunk) {
    final db = rmsDb(chunk);
    if (db > -55) {
      // Track the loudness of speech-like audio, rising fast, falling slowly.
      final alpha = db > _speechLevelDb ? 0.3 : 0.02;
      _speechLevelDb += alpha * (db - _speechLevelDb);
      final wanted = math.pow(10, (_targetDb - _speechLevelDb) / 20).toDouble();
      _gain = wanted.clamp(1.0, _maxGain);
    }
    if (_gain <= 1.01) return chunk;
    final out = Float32List(chunk.length);
    for (var i = 0; i < chunk.length; i++) {
      out[i] = (chunk[i] * _gain).clamp(-1.0, 1.0);
    }
    return out;
  }

  void _onAudio(Float32List chunk) {
    if (selfHeal) {
      _lastAudioMs = _clock.elapsedMilliseconds;
    }
    final starts = _activity.add(chunk);
    for (final at in starts) {
      _vadStart = at;
      _emit(PipelineSpeechStarted(at));
    }
    if (selfHeal && _transcribing && _activity.inSpeech) {
      _speechSinceTextMs += chunk.length * 1000 ~/ AudioSource.sampleRate;
    }
    if (_transcribing) {
      // While the chime plays, feed silence so it is not "heard".
      final input = _activity.now <= _suppressUntil
          ? Float32List(chunk.length)
          : (selfHeal ? _applyGain(chunk) : chunk);
      recognizer.accept(input);
    }
    _emit(
      PipelineTick(
        now: _activity.now,
        inSpeech: _activity.inSpeech,
        lastSpeechEnd: _activity.lastSpeechEnd,
        levelDb: _activity.levelDb,
      ),
    );
  }

  void _onRecognizer(RecognizerEvent e) {
    if (e is! RecognizerError && selfHeal) {
      _speechSinceTextMs = 0;
    }
    switch (e) {
      case RecognizerPartial(:final text):
        if (!_transcribing) return;
        final formatted = TranscriptFormatter.format(text);
        if (formatted.isEmpty) return;
        _segmentStart ??= _vadStart ?? _activity.now;
        _emit(PipelinePartial(formatted));
      case RecognizerFinal(:final text):
        final start = _segmentStart ?? _vadStart ?? _activity.now;
        _segmentStart = null;
        _vadStart = null;
        if (!_transcribing) return;
        final formatted = TranscriptFormatter.format(text);
        if (formatted.isNotEmpty) {
          _emit(PipelineTranscript(formatted, start, _activity.now));
        }
      case RecognizerError(:final error):
        if (selfHeal && !_stopping) {
          unawaited(
            _recover(restartAudio: false, reason: 'recognizer error: $error'),
          );
        } else {
          _emit(PipelineFailure(error));
        }
    }
  }

  /// Forces the pending words out as a final transcript now (end of turn).
  Future<void> finalizeNow() => recognizer.finalizeCurrent();

  Future<void> stop() async {
    _stopping = true;
    _watchdog?.cancel();
    _watchdog = null;
    await _sub?.cancel();
    _sub = null;
    await source.stop();
  }

  void _emit(PipelineEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  Future<void> dispose() async {
    await stop();
    await _recognizerSub?.cancel();
    await recognizer.dispose();
    await _events.close();
  }
}
