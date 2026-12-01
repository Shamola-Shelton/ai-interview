import 'dart:async';

import 'package:ai_interview/firebase_options.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Crash reports and a few anonymous usage events (Firebase Crashlytics and
/// Analytics). Kept behind this interface so the rest of the app, and every
/// test, never touches Firebase.
///
/// Never pass anything the user typed or said: no CV text, questions or
/// answers. Events carry only short labels such as the practice mode.
abstract interface class Telemetry {
  /// Turns collection on or off (the user's choice in Settings). Reports are
  /// only ever sent from release builds.
  Future<void> setEnabled({required bool enabled});

  /// Records an error. A [fatal] one is a crash.
  void recordError(Object error, StackTrace? stack, {bool fatal = false});

  /// Records a named event with a few short labels.
  void event(String name, [Map<String, Object>? parameters]);
}

/// Does nothing. The default, used in tests and when Firebase is not ready.
class NoopTelemetry implements Telemetry {
  const NoopTelemetry();

  @override
  Future<void> setEnabled({required bool enabled}) async {}

  @override
  void recordError(Object error, StackTrace? stack, {bool fatal = false}) {}

  @override
  void event(String name, [Map<String, Object>? parameters]) {}
}

class FirebaseTelemetry implements Telemetry {
  const FirebaseTelemetry(this._crashlytics, this._analytics);

  final FirebaseCrashlytics _crashlytics;
  final FirebaseAnalytics _analytics;

  @override
  Future<void> setEnabled({required bool enabled}) async {
    final on = enabled && kReleaseMode;
    await _crashlytics.setCrashlyticsCollectionEnabled(on);
    await _analytics.setAnalyticsCollectionEnabled(on);
  }

  @override
  void recordError(Object error, StackTrace? stack, {bool fatal = false}) {
    unawaited(_crashlytics.recordError(error, stack, fatal: fatal));
  }

  @override
  void event(String name, [Map<String, Object>? parameters]) {
    unawaited(_logEvent(name, parameters));
  }

  // An analytics problem (such as a name Firebase reserves, like
  // "session_start") must never take the app down: report it as non-fatal.
  Future<void> _logEvent(String name, Map<String, Object>? parameters) async {
    try {
      await _analytics.logEvent(name: name, parameters: parameters);
    } on Object catch (e, s) {
      recordError(e, s);
    }
  }
}

/// Starts Firebase and sends every uncaught error to Crashlytics. If
/// Firebase cannot start (for example, a build without its config), the app
/// carries on without it.
Future<Telemetry> startTelemetry() async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } on Object catch (e) {
    debugPrint('Firebase did not start: $e');
    return const NoopTelemetry();
  }
  final telemetry = FirebaseTelemetry(
    FirebaseCrashlytics.instance,
    FirebaseAnalytics.instance,
  );
  // Errors inside Flutter, and errors that escape it (async code, platform
  // callbacks), are both crashes worth knowing about.
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    telemetry.recordError(details.exception, details.stack, fatal: true);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    telemetry.recordError(error, stack, fatal: true);
    return true;
  };
  return telemetry;
}

/// The running [Telemetry]; replaced with the Firebase one in `main`.
final telemetryProvider = Provider<Telemetry>((ref) => const NoopTelemetry());

/// Applies the user's crash-report choice (Settings) as soon as it is known
/// and whenever it changes. Collection stays off until then.
final telemetryBootstrapProvider = Provider<void>((ref) {
  final telemetry = ref.watch(telemetryProvider);
  ref.listen(settingsProvider, (_, next) {
    final settings = next.value;
    if (settings != null) {
      unawaited(telemetry.setEnabled(enabled: settings.crashReports));
    }
  }, fireImmediately: true);
});
