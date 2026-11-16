import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

class RecordingTelemetry implements Telemetry {
  final enabledCalls = <bool>[];
  final events = <String>[];
  final errors = <Object>[];

  @override
  Future<void> setEnabled({required bool enabled}) async =>
      enabledCalls.add(enabled);

  @override
  void recordError(Object error, StackTrace? stack, {bool fatal = false}) =>
      errors.add(error);

  @override
  void event(String name, [Map<String, Object>? parameters]) =>
      events.add(name);
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('crash reports are on by default and the choice is remembered', () {
    expect(const AppSettings().crashReports, isTrue);
    expect(AppSettings.fromMap({}).crashReports, isTrue);
    final off = const AppSettings().copyWith(crashReports: false);
    expect(AppSettings.fromMap(off.toMap()).crashReports, isFalse);
    expect(AppSettings.fromMap({'crashReports': 'true'}).crashReports, isTrue);
  });

  test('the no-op telemetry accepts everything', () async {
    const t = NoopTelemetry();
    await t.setEnabled(enabled: true);
    t.recordError(StateError('x'), StackTrace.current, fatal: true);
    t.event('anything', {'a': 1});
  });

  test('the saved choice is applied at start and when it changes', () async {
    final db = memoryDb();
    addTearDown(db.close);
    final telemetry = RecordingTelemetry();
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        telemetryProvider.overrideWithValue(telemetry),
      ],
    );
    addTearDown(container.dispose);

    container.read(telemetryBootstrapProvider);
    await container.read(settingsProvider.future);
    await pumpEventQueue();
    expect(telemetry.enabledCalls, [true], reason: 'on by default');

    await container
        .read(settingsProvider.notifier)
        .edit((s) => s.copyWith(crashReports: false));
    await pumpEventQueue();
    expect(telemetry.enabledCalls, [true, false]);
  });
}
