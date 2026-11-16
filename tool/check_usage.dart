// End-to-end check of the free-time limit, with the app's own client code
// against a Worker that enforces it. Start one first with a short allowance:
//
//   cd backend && npx wrangler dev --port 8788 \
//     --var ENFORCE_USAGE:true --var FREE_DAILY_SECONDS:20
//   dart run tool/check_usage.dart http://127.0.0.1:8788
//
// Prints PASS or FAIL for each step and exits non-zero on a failure.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/billing/usage_client.dart';
import 'package:ai_interview/llm/backend_llm_client.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/session/practice_meter.dart';

import 'file_secret_store.dart';

int failures = 0;

void check(String name, {required bool ok, String detail = ''}) {
  print('${ok ? 'PASS' : 'FAIL'}  $name${detail.isEmpty ? '' : '  ($detail)'}');
  if (!ok) failures++;
}

Future<String> ask(LlmClient llm) async {
  try {
    return tidyLengthCut(
      await llm
          .stream(
            const LlmRequest(
              cachedPrefix: 'You are brief.',
              userTurn: 'Say hello in five words.',
              maxOutputTokens: 60,
            ),
          )
          .join(),
    ).trim();
  } on LlmException catch (e) {
    return 'ERROR:${e.kind.name}';
  }
}

Future<void> main(List<String> args) async {
  final url = args.isEmpty ? 'http://127.0.0.1:8788' : args[0];
  final store = FileSecretStore('build/eval/.usage_check.json');
  // A fresh install each run, so the allowance starts full.
  for (final key in [DeviceAuth.installIdKey, DeviceAuth.tokenKey]) {
    await store.delete(key);
  }
  final auth = DeviceAuth(baseUrl: url, store: store);
  final usage = BackendUsageClient(auth: auth);
  final llm = BackendLlmClient(baseUrl: url, auth: auth);

  final before = await ask(llm);
  check('no AI answer before a practice session starts',
      ok: before == 'ERROR:paywall', detail: before);

  final states = <MeterState>[];
  final meter = PracticeMeter(usage, onChange: states.add);
  await meter.start();
  check('a session starts with the full allowance',
      ok: states.isNotEmpty && states.last.secondsLeft == 20,
      detail: '${states.lastOrNull?.secondsLeft}');

  final during = await ask(llm);
  check('answers while the session is open',
      ok: !during.startsWith('ERROR'), detail: during);

  print('... practising until the free time runs out (about 20 s)');
  final done = Completer<void>();
  final watch = Timer.periodic(const Duration(milliseconds: 300), (_) {
    if (states.isNotEmpty && states.last.exhausted && !done.isCompleted) {
      done.complete();
    }
  });
  await done.future.timeout(
    const Duration(seconds: 60),
    onTimeout: () {},
  );
  watch.cancel();
  check('the meter reports the time as used up',
      ok: states.isNotEmpty && states.last.exhausted,
      detail: 'left ${states.lastOrNull?.secondsLeft}');

  final after = await ask(llm);
  check('no AI answer once the free time is used', ok: after == 'ERROR:paywall', detail: after);

  final status = await usage.status();
  check('the backend agrees: nothing left, not premium',
      ok: !status.premium && status.freeSecondsLeft == 0,
      detail: '${status.freeSecondsLeft}s left');

  // Skipping heartbeats must not get anything extra.
  final started = await usage.start();
  check('a new session today gets no extra time',
      ok: started.freeSecondsLeft == 0, detail: '${started.freeSecondsLeft}s');
  final again = await ask(llm);
  check('and still no AI answer', ok: again == 'ERROR:paywall', detail: again);

  meter.dispose();
  print(failures == 0 ? '\nAll checks passed.' : '\n$failures check(s) failed.');
  exit(failures == 0 ? 0 : 1);
}
