import 'dart:async';

import 'package:ai_interview/audio/wav.dart';
import 'package:ai_interview/audio/wav_audio_source.dart';
import 'package:ai_interview/detection/question_detector.dart';
import 'package:ai_interview/session/listening_pipeline.dart';
import 'package:ai_interview/session/session_providers.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/transcription/sherpa_recognizer.dart';
import 'package:ai_interview/transcription/speech_models.dart';
import 'package:ai_interview/vad/energy_vad.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Runs a WAV recording through the same speech recognition → detection path as a
/// live session, without the microphone or the LLM.
class TranscriptionTestScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<TranscriptionTestScreen> createState() =>
      _TranscriptionTestScreenState();
}

class _Row {
  new(this.text, this.start, this.end, this.question);
  final String text;
  final Duration start;
  final Duration end;
  final DetectedQuestion? question;
}

class _TranscriptionTestScreenState
    extends ConsumerState<TranscriptionTestScreen> {
  final _rows = <_Row>[];
  String _status = 'Pick a 16-bit PCM or float WAV file.';
  bool _running = false;
  ListeningPipeline? _pipeline;
  final _clock = Stopwatch();

  @override
  void dispose() {
    unawaited(_pipeline?.dispose());
    super.dispose();
  }

  Future<void> _run() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['wav'],
    );
    if (file == null) return;
    setState(() {
      _running = true;
      _rows.clear();
      _status = 'Decoding…';
    });
    try {
      final samples = Wav.decodeTo16kMono(await file.xFile.readAsBytes());
      final settings = ref.read(settingsProvider).value ?? const AppSettings();
      final store = ref.read(modelStoreProvider);
      final model = speechModelById(settings.speechModelId);
      final paths = await store.ensure(
        model,
        onProgress: (p) => setState(
          () => _status =
              'Downloading ${model.id}: '
              '${(p.fraction * 100).toStringAsFixed(0)}%',
        ),
      );
      setState(() => _status = 'Loading ${model.id}…');
      const detector = RuleBasedQuestionDetector();
      final pipeline = ListeningPipeline(
        source: SamplesAudioSource(samples),
        vad: EnergyVad(minSpeechDb: settings.energyThresholdDb.toDouble()),
        recognizer: SherpaRecognizer(
          paths: paths,
          endpointSilenceSeconds: settings.silenceWindowMs / 1000,
        ),
      );
      _pipeline = pipeline;
      final audioSecs = samples.length / 16000;
      setState(
        () => _status = 'Transcribing ${audioSecs.toStringAsFixed(1)} s…',
      );
      _clock
        ..reset()
        ..start();
      final done = Completer<void>();
      pipeline.events.listen((e) {
        if (!mounted) return;
        switch (e) {
          case PipelineTranscript(:final text, :final start, :final end):
            setState(
              () => _rows.add(_Row(text, start, end, detector.detect(text))),
            );
          case PipelineFailure(:final error):
            setState(() => _status = 'Error: $error');
          case PipelineFinished():
            if (!done.isCompleted) done.complete();
          case PipelineTick() ||
              PipelineSpeechStarted() ||
              PipelinePartial() ||
              PipelineRecovered():
            break;
        }
      });
      await pipeline.start();
      await done.future;
      _clock.stop();
      await pipeline.dispose();
      _pipeline = null;
      final rtf = _clock.elapsedMilliseconds / 1000 / audioSecs;
      setState(
        () => _status =
            'Done: ${_rows.length} segments, '
            '${_rows.where((r) => r.question != null).length} questions. '
            'Took ${(_clock.elapsedMilliseconds / 1000).toStringAsFixed(1)} s '
            '(${rtf.toStringAsFixed(2)}× real time).',
      );
    } on Object catch (e) {
      setState(() => _status = 'Failed: $e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(Duration d) => (d.inMilliseconds / 1000).toStringAsFixed(1);
    return Scaffold(
      appBar: AppBar(title: const Text('Transcription test')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _running ? null : _run,
        icon: const Icon(Icons.audio_file_outlined),
        label: const Text('Pick WAV'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                if (_running)
                  const Padding(
                    padding: EdgeInsets.only(right: 12),
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                Expanded(child: Text(_status)),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                for (final r in _rows)
                  ListTile(
                    leading: Icon(
                      r.question != null
                          ? Icons.help
                          : Icons.short_text_outlined,
                      color: r.question != null
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                    title: Text(r.text),
                    subtitle: Text(
                      '${t(r.start)}–${t(r.end)} s'
                      '${r.question == null ? '' : ' · question (${r.question!.rule.name})'}',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
