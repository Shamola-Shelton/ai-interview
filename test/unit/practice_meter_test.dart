import 'dart:async';

import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/session/practice_meter.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/billing_fakes.dart';

void main() {
  late FakeUsage usage;
  late List<MeterState> states;

  PracticeMeter make() => PracticeMeter(usage, onChange: states.add);

  setUp(() {
    usage = FakeUsage(free(300));
    states = [];
  });

  test('counts down every second and syncs with the backend every 15', () {
    fakeAsync((async) {
      final meter = make();
      unawaited(meter.start());
      async.flushMicrotasks();
      expect(states.last.secondsLeft, 300);

      async.elapse(const Duration(seconds: 10));
      expect(states.last.secondsLeft, 290);
      expect(usage.calls, ['start']);

      // The backend's count wins at the 15 second check-in.
      usage.current = free(284);
      async.elapse(const Duration(seconds: 5));
      async.flushMicrotasks();
      expect(usage.calls, ['start', 'beat']);
      expect(states.last.secondsLeft, 284);

      // And counting carries on from there.
      async.elapse(const Duration(seconds: 4));
      expect(states.last.secondsLeft, 280);
      meter.dispose();
    });
  });

  test('confirms with the backend before ending, then asks for the paywall', () {
    fakeAsync((async) {
      final meter = make();
      unawaited(meter.start());
      async.flushMicrotasks();
      usage.current = free(3);
      unawaited(meter.start());
      async.flushMicrotasks();
      usage.current = free(0);
      async.elapse(const Duration(seconds: 3));
      async.flushMicrotasks();
      expect(states.last.exhausted, isTrue);
      expect(states.last.secondsLeft, 0);
      expect(usage.calls.last, 'beat');

      // No more ticking once it is over.
      final before = states.length;
      async.elapse(const Duration(seconds: 30));
      expect(states.length, before);
      meter.dispose();
    });
  });

  test('keeps going if the backend says time is left after all', () {
    fakeAsync((async) {
      usage.current = free(2);
      final meter = make();
      unawaited(meter.start());
      async.flushMicrotasks();
      usage.current = free(40);
      async.elapse(const Duration(seconds: 2));
      async.flushMicrotasks();
      expect(states.last.exhausted, isFalse);
      expect(states.last.secondsLeft, 40);
      async.elapse(const Duration(seconds: 5));
      expect(states.last.secondsLeft, 35);
      meter.dispose();
    });
  });

  test('premium is never counted down', () {
    fakeAsync((async) {
      usage.current = premium();
      final meter = make();
      unawaited(meter.start());
      async.flushMicrotasks();
      expect(states.last.premium, isTrue);
      expect(states.last.secondsLeft, isNull);
      async.elapse(const Duration(minutes: 2));
      expect(usage.calls, ['start'], reason: 'no heartbeats needed');
      meter.dispose();
    });
  });

  test('does not count time while the app is in the background', () {
    fakeAsync((async) {
      final meter = make();
      unawaited(meter.start());
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 5));
      expect(states.last.secondsLeft, 295);

      meter.setForeground(foreground: false);
      async.elapse(const Duration(minutes: 5));
      expect(states.last.secondsLeft, 295);
      expect(usage.calls, ['start']);

      // Coming back opens a fresh heartbeat and carries on from the backend's count.
      usage.current = free(295);
      meter.setForeground(foreground: true);
      async.flushMicrotasks();
      expect(usage.calls, ['start', 'start']);
      async.elapse(const Duration(seconds: 3));
      expect(states.last.secondsLeft, 292);
      meter.dispose();
    });
  });

  test('keeps counting locally when the backend cannot be reached', () {
    fakeAsync((async) {
      usage.failWith = const LlmException(LlmErrorKind.network, 'offline');
      final meter = make();
      unawaited(meter.start());
      async.flushMicrotasks();
      expect(states, isEmpty, reason: 'nothing known yet');
      meter.dispose();

      // Reachable at start, then a hiccup at a check-in: counting continues.
      usage.failWith = null;
      final second = make();
      unawaited(second.start());
      async.flushMicrotasks();
      usage.failWith = const LlmException(LlmErrorKind.server, 'oops');
      async.elapse(const Duration(seconds: 16));
      async.flushMicrotasks();
      expect(states.last.secondsLeft, 284);
      second.dispose();
    });
  });

  test('the backend refusing an answer marks the time as used up', () {
    fakeAsync((async) {
      final meter = make();
      unawaited(meter.start());
      async.flushMicrotasks();
      meter.markExhausted();
      expect(states.last.exhausted, isTrue);
      async.elapse(const Duration(seconds: 20));
      expect(usage.calls, ['start']);
      meter.dispose();
    });
  });

  test('a purchase while the paywall is up resumes as premium', () {
    fakeAsync((async) {
      final meter = make();
      unawaited(meter.start());
      async.flushMicrotasks();
      meter.markExhausted();
      usage.current = premium();
      unawaited(meter.resumeAfterPurchase());
      async.flushMicrotasks();
      expect(states.last.premium, isTrue);
      expect(states.last.exhausted, isFalse);
      meter.dispose();
    });
  });
}
