import 'dart:async';

import 'package:ai_interview/audio/chime.dart';
import 'package:ai_interview/audio/mic_audio_source.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/llm/backend_llm_client.dart';
import 'package:ai_interview/session/listening_pipeline.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:ai_interview/transcription/model_store.dart';
import 'package:ai_interview/transcription/sherpa_recognizer.dart';
import 'package:ai_interview/transcription/speech_models.dart';
import 'package:ai_interview/vad/energy_vad.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

final modelStoreProvider = Provider<ModelStore>((ref) => ModelStore());

final llmFactoryProvider = Provider<LlmClientFactory>((ref) {
  final auth = ref.watch(deviceAuthProvider);
  return (onFallback) => BackendLlmClient(
    baseUrl: auth.baseUrl,
    auth: auth,
    onFallback: onFallback,
  );
});

final turnCueProvider = Provider<TurnCue>((ref) {
  final cue = ChimeCue();
  ref.onDispose(cue.dispose);
  return cue;
});

final wakelockProvider = Provider<WakelockSetter>(
  (ref) =>
      ({required enabled}) => WakelockPlus.toggle(enable: enabled),
);

/// Builds the live listening pipeline: ensures the speech model is downloaded
/// (checksum-verified), then wires mic -> streaming recognizer.
final pipelineFactoryProvider = Provider<PipelineFactory>((ref) {
  final store = ref.watch(modelStoreProvider);
  final settings = ref.watch(settingsProvider).value ?? const AppSettings();
  return (onStatus) async {
    final model = speechModelById(settings.speechModelId);
    final paths = await store.ensure(
      model,
      onProgress: (p) => onStatus(
        'Downloading speech model (${formatBytes(model.totalBytes)}): '
        '${(p.fraction * 100).toStringAsFixed(0)}%',
      ),
    );
    onStatus('Starting…');
    return ListeningPipeline(
      source: MicAudioSource(),
      vad: EnergyVad(minSpeechDb: settings.energyThresholdDb.toDouble()),
      recognizer: SherpaRecognizer(
        paths: paths,
        endpointSilenceSeconds: settings.silenceWindowMs / 1000,
      ),
      selfHeal: true,
    );
  };
});

class SessionController extends Notifier<SessionViewState> {
  new(this.config);

  final SessionConfig config;
  late final SessionEngine engine;

  @override
  SessionViewState build() {
    engine = SessionEngine(
      config: config,
      db: ref.watch(databaseProvider),
      llmFactory: ref.read(llmFactoryProvider),
      cue: ref.read(turnCueProvider),
      pipelineFactory: config.input == InputKind.mic
          ? ref.read(pipelineFactoryProvider)
          : null,
      setWakelock: ref.read(wakelockProvider),
      usage: ref.read(usageClientProvider),
      telemetry: ref.read(telemetryProvider),
      onChange: (s) {
        if (ref.mounted) state = s;
      },
    );
    ref.onDispose(() => unawaited(engine.end()));
    unawaited(
      Future.microtask(() async {
        try {
          await engine.start();
        } on Object catch (e) {
          if (ref.mounted) {
            state = state.copyWith(
              phase: SessionPhase.listening,
              error: 'Could not start the session: $e',
            );
          }
        }
      }),
    );
    return engine.state;
  }
}

final sessionControllerProvider = NotifierProvider.autoDispose
    .family<SessionController, SessionViewState, SessionConfig>(
      SessionController.new,
    );
