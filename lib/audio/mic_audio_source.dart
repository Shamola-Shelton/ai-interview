import 'dart:async';
import 'dart:typed_data';

import 'package:ai_interview/audio/audio_source.dart';
import 'package:ai_interview/audio/pcm.dart';
import 'package:record/record.dart';

/// Live microphone capture at 16 kHz mono PCM16, converted to float32.
///
/// Echo cancellation and noise suppression are off: the interviewer's voice
/// comes from PC speakers, and voice-call processing tends to suppress it.
/// The Android `voiceRecognition` source is tuned for speech recognition
/// (no call processing), and auto gain helps when the phone sits a little
/// away from the speaker.
class MicAudioSource implements AudioSource {
  new([AudioRecorder? recorder]) : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;

  @override
  Future<Stream<Float32List>> start() async {
    if (!await _recorder.hasPermission()) {
      throw const MicrophonePermissionDenied();
    }
    if (await _recorder.isRecording()) await _recorder.stop();
    final decoder = Pcm16Decoder();
    final bytes = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: AudioSource.sampleRate,
        numChannels: 1,
        autoGain: true,
        androidConfig: AndroidRecordConfig(
          audioSource: AndroidAudioSource.voiceRecognition,
        ),
      ),
    );
    return bytes.map(decoder.convert);
  }

  @override
  Future<void> stop() async {
    if (await _recorder.isRecording()) await _recorder.stop();
  }

  Future<void> dispose() => _recorder.dispose();
}
