import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

/// Asks for the microphone permission and reports whether it was granted.
/// A provider so screens can ask without touching the plugin in tests.
typedef MicPermissionRequest = Future<bool> Function();

/// Whether the microphone is already allowed. Never shows a prompt.
typedef MicPermissionCheck = Future<bool> Function();

final micPermissionCheckProvider = Provider<MicPermissionCheck>(
  (ref) => () async {
    final recorder = AudioRecorder();
    try {
      return await recorder.hasPermission(request: false);
    } on Object {
      return false;
    } finally {
      await recorder.dispose();
    }
  },
);

final micPermissionRequestProvider = Provider<MicPermissionRequest>(
  (ref) => () async {
    final recorder = AudioRecorder();
    try {
      return await recorder.hasPermission();
    } finally {
      await recorder.dispose();
    }
  },
);
