import 'dart:io';

import 'package:ai_interview/telemetry/events.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('every event name is one Firebase accepts, and none repeats', () {
    expect(Events.all.toSet(), hasLength(Events.all.length));
    for (final name in Events.all) {
      expect(Events.problemWith(name), isNull, reason: name);
    }
  });

  test('the checker refuses what Firebase refuses', () {
    expect(Events.problemWith('session_start'), isNotNull);
    expect(Events.problemWith('first_open'), isNotNull);
    expect(Events.problemWith('firebase_thing'), isNotNull);
    expect(Events.problemWith('1st_event'), isNotNull);
    expect(Events.problemWith('has space'), isNotNull);
    expect(Events.problemWith('a' * 41), isNotNull);
    expect(Events.problemWith('ok_name', {'bad key': 1}), isNotNull);
    expect(Events.problemWith('ok_name', {'text': 'x' * 101}), isNotNull);
    expect(
      Events.problemWith('ok_name', {
        'list': [1],
      }),
      isNotNull,
    );
    expect(
      Events.problemWith('ok_name', {for (var i = 0; i < 26; i++) 'p$i': 1}),
      isNotNull,
    );
    expect(Events.problemWith('ok_name', {'mode': 'model', 'n': 3}), isNull);
  });

  test('the funnel document describes every event', () {
    final doc = File('docs/analytics-funnel.md').readAsStringSync();
    for (final name in Events.all) {
      expect(doc, contains('`$name`'), reason: '$name is not documented');
    }
  });
}
