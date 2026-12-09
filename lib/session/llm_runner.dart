import 'dart:async';

import 'package:ai_interview/llm/llm_client.dart';

/// Runs one streamed LLM request at a time for a session: starting a new
/// one, or [cancel], stops the one before it, so a late reply can never land
/// in the wrong question.
class LlmRunner {
  new(this._llm);

  final LlmClient _llm;
  // Cancelled in [cancel], which every new [run] calls first.
  // ignore: cancel_subscriptions
  StreamSubscription<String>? _sub;
  Completer<bool?>? _done;

  /// Whether a request is streaming.
  bool get busy => _done != null && !_done!.isCompleted;

  /// Streams [request] into [onDelta]. Returns true when it finished, false
  /// when it failed (after calling [onError]), and null when it was
  /// cancelled: the caller must then stop, since the session has moved on.
  Future<bool?> run(
    LlmRequest request,
    void Function(String delta) onDelta, {
    required void Function(Object error) onError,
  }) async {
    await cancel();
    final done = Completer<bool?>();
    _done = done;
    _sub = _llm
        .stream(request)
        .listen(
          (delta) {
            if (!done.isCompleted) onDelta(delta);
          },
          onError: (Object e) {
            if (done.isCompleted) return;
            onError(e);
            done.complete(false);
          },
          onDone: () {
            if (!done.isCompleted) done.complete(true);
          },
          cancelOnError: true,
        );
    return done.future;
  }

  /// Stops the request in flight, if any; its [run] returns null.
  Future<void> cancel() async {
    final done = _done;
    _done = null;
    if (done != null && !done.isCompleted) done.complete(null);
    final sub = _sub;
    _sub = null;
    await sub?.cancel();
  }
}
