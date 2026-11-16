import 'dart:async';

import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/billing/usage_client.dart';

/// What the meter knows right now.
class MeterState {
  const new({
    this.secondsLeft,
    this.premium = false,
    this.exhausted = false,
  });

  /// Free seconds left today; null for premium users or while unknown.
  final int? secondsLeft;
  final bool premium;

  /// A free user whose daily time has run out.
  final bool exhausted;
}

/// Counts the free practice time while a practice screen is open and in the
/// foreground. It counts down locally every second and checks in with the
/// backend every [beatEvery], which is the authority; the backend only
/// answers while heartbeats keep coming, so skipping them gains nothing.
class PracticeMeter {
  PracticeMeter(
    this._usage, {
    required this.onChange,
    this.beatEvery = const Duration(seconds: 15),
  });

  final UsageClient _usage;
  final void Function(MeterState state) onChange;
  final Duration beatEvery;

  MeterState _state = const MeterState();
  Timer? _timer;
  int _sinceBeat = 0;
  bool _foreground = true;
  bool _disposed = false;

  MeterState get state => _state;

  /// Opens the session with the backend and starts counting.
  Future<void> start() => _sync(_usage.start);

  /// The app went to the background or came back. Time is not counted while
  /// it is away; coming back opens a fresh heartbeat.
  void setForeground({required bool foreground}) {
    if (_disposed || foreground == _foreground) return;
    _foreground = foreground;
    if (foreground) {
      unawaited(start());
    } else {
      _stopTimer();
    }
  }

  /// After a purchase: reads the status and carries on if premium.
  Future<void> resumeAfterPurchase() => _sync(_usage.status);

  /// The backend refused an answer because the free time is used up.
  void markExhausted() {
    if (_disposed || _state.premium) return;
    _publish(const MeterState(secondsLeft: 0, exhausted: true));
  }

  void dispose() {
    _disposed = true;
    _stopTimer();
  }

  Future<void> _sync(Future<Entitlement> Function() call) async {
    try {
      final e = await call();
      if (_disposed) return;
      _publish(
        MeterState(
          secondsLeft: e.premium ? null : e.freeSecondsLeft,
          premium: e.premium,
          exhausted: e.exhausted,
        ),
      );
    } on Object {
      // Offline or a hiccup: keep counting from what is already known.
    }
    _sinceBeat = 0;
    _restartTimer();
  }

  void _publish(MeterState next) {
    _state = next;
    onChange(next);
    if (next.premium || next.exhausted) _stopTimer();
  }

  void _restartTimer() {
    _stopTimer();
    if (_disposed || !_foreground || _state.premium || _state.exhausted) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _tick() {
    final left = _state.secondsLeft;
    if (left != null) {
      final next = left - 1;
      if (next <= 0) {
        // Confirm with the backend before ending the session.
        _stopTimer();
        unawaited(_confirmEmpty());
        return;
      }
      _publish(MeterState(secondsLeft: next));
    }
    _sinceBeat++;
    if (_sinceBeat >= beatEvery.inSeconds) {
      _sinceBeat = 0;
      unawaited(_sync(_usage.beat));
    }
  }

  Future<void> _confirmEmpty() async {
    try {
      final e = await _usage.beat();
      if (_disposed) return;
      _publish(
        MeterState(
          secondsLeft: e.premium ? null : e.freeSecondsLeft,
          premium: e.premium,
          exhausted: e.exhausted,
        ),
      );
      if (!e.exhausted) _restartTimer();
    } on Object {
      if (!_disposed) markExhausted();
    }
  }
}
