import 'package:ai_interview/telemetry/telemetry.dart';

/// Keeps every event with its parameters, so tests can check both.
class EventLog implements Telemetry {
  final events = <({String name, Map<String, Object> params})>[];
  final errors = <Object>[];

  Iterable<String> get names => events.map((e) => e.name);

  List<Map<String, Object>> named(String name) => [
    for (final e in events)
      if (e.name == name) e.params,
  ];

  @override
  Future<void> setEnabled({required bool enabled}) async {}

  @override
  void recordError(Object error, StackTrace? stack, {bool fatal = false}) =>
      errors.add(error);

  @override
  void event(String name, [Map<String, Object>? parameters]) =>
      events.add((name: name, params: {...?parameters}));
}

/// Throws on every event: analytics must never break the app.
class ThrowingTelemetry implements Telemetry {
  const ThrowingTelemetry();

  @override
  Future<void> setEnabled({required bool enabled}) async {}

  @override
  void recordError(Object error, StackTrace? stack, {bool fatal = false}) {}

  @override
  void event(String name, [Map<String, Object>? parameters]) =>
      throw StateError('analytics is down');
}
