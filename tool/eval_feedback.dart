// Runs the Mode 1 coach on sample answers of known quality and scores the
// feedback: does it follow the format, are its quotes real, does the rewrite
// stay inside the candidate's facts, and does it grade weak answers lower than
// strong ones? Calls go through the backend, exactly like the app.
//
//   cd backend && npx wrangler dev                    # in one terminal
//   dart run tool/eval_feedback.dart [options]
//
// Options
//   --style=NAME     a ResponseStyle name (default: short)
//   --creative       the opt-in "creative examples" mode (default: grounded)
//   --case=ID        only this case (repeatable), see tool/eval/feedback_cases.dart
//   --out=PATH       JSON summary (default build/eval/feedback_summary.json)
//   --baseline=PATH  compare with an earlier summary; exit code 1 when a rate
//                    drops by more than --tolerance points (default 5)
//   --tolerance=N
//
// BACKEND_URL (environment or .env) overrides http://127.0.0.1:8787. A run is
// 8 candidates' stories plus 8 coaching calls.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/eval/feedback_scorer.dart';
import 'package:ai_interview/llm/backend_llm_client.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/llm/prompt_builder.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/speech_metrics.dart';

import 'eval/dataset.dart';
import 'eval/feedback_cases.dart';
import 'eval_answers.dart' show ask, parseArgs, readKey, regressions;
import 'file_secret_store.dart';

const feedbackRateKeys = [
  'followsFormat',
  'quoteAccuracy',
  'rewriteGrounded',
  'dimensionsDiffer',
  'separatesQuality',
];

Future<void> main(List<String> args) async {
  final opts = parseArgs(args);
  String? one(String k) => opts[k]?.last;
  final style = ResponseStyle.fromName(one('style') ?? 'short');
  final cvOnly = !opts.containsKey('creative');
  final wanted = opts['case']?.toSet();
  final tolerance = double.tryParse(one('tolerance') ?? '') ?? 5;
  final outPath = one('out') ?? 'build/eval/feedback_summary.json';
  final cases = [
    for (final c in feedbackCases)
      if (wanted == null || wanted.contains(c.id)) c,
  ];
  if (cases.isEmpty) {
    stderr.writeln('No cases match those filters.');
    exit(2);
  }

  final fromConfig = readKey('BACKEND_URL');
  final url = fromConfig.isEmpty ? 'http://127.0.0.1:8787' : fromConfig;
  final llm = BackendLlmClient(
    baseUrl: url,
    auth: DeviceAuth(baseUrl: url, store: FileSecretStore()),
    onFallback: (_) {},
  );
  const scorer = FeedbackScorer();
  final mode = cvOnly ? 'grounded' : 'creative';
  print('Backend $url · ${style.name} · $mode · ${cases.length} cases\n');
  final report = StringBuffer(
    '# Feedback eval: $url · ${style.name} · $mode\n',
  );

  var format = 0;
  var grounded = 0;
  var differ = 0;
  var quotes = 0;
  var verified = 0;
  final results = <({AnswerQuality quality, double? overall})>[];

  for (final c in cases) {
    final who = evalCandidates.firstWhere((p) => p.id == c.candidateId);
    final context = const ContextBudget().apply(
      documents: [
        if (who.cv.trim().isNotEmpty)
          SourceDocument(title: 'CV', kind: 'cv', body: who.cv),
      ],
      jobDescription: who.job,
    );
    final prompts = PromptBuilder(
      candidateName: who.name,
      targetRole: who.role,
      context: context,
      responseStyle: style,
      cvOnly: cvOnly,
    );
    final words = c.answer.split(RegExp(r'\s+')).length;
    final metrics = SpeechMetrics.analyze(
      c.answer,
      Duration(seconds: (words / 2.4).round()),
    );
    final reply = await ask(
      llm,
      prompts.coachFeedback(
        question: c.question,
        answer: c.answer,
        metrics: metrics,
      ),
    );
    final s = scorer.score(
      reply: reply,
      answer: c.answer,
      known: '${who.cv}\n${who.job}\n${c.question}\n${c.answer}',
    );
    results.add((quality: c.quality, overall: s.overall));
    if (s.followsFormat) format++;
    if (s.rewriteGrounded) grounded++;
    if (s.dimensionsDiffer) differ++;
    quotes += s.quotes;
    verified += s.verifiedQuotes;
    final flags = [
      if (!s.followsFormat) 'format not followed',
      if (s.quotes > s.verifiedQuotes)
        '${s.quotes - s.verifiedQuotes} quote(s) not in the answer',
      if (!s.rewriteGrounded)
        'rewrite figures not in CV: ${s.ungroundedInRewrite.join(', ')}',
      if (!s.dimensionsDiffer) 'all dimensions scored the same',
    ];
    print('${s.overall ?? '-'}/10  ${c.quality.name.padRight(6)} ${c.id}');
    if (flags.isNotEmpty) print('      ! ${flags.join(' · ')}');
    report
      ..writeln('\n## ${c.id} (${c.quality.name}) · ${s.overall ?? '-'}/10')
      ..writeln(flags.isEmpty ? '' : '\n_${flags.join(' · ')}_')
      ..writeln('\n$reply');
  }

  final n = cases.length;
  double mean(AnswerQuality q) {
    final v = [
      for (final r in results)
        if (r.quality == q && r.overall != null) r.overall!,
    ];
    return v.isEmpty ? 0 : v.reduce((a, b) => a + b) / v.length;
  }

  final separates = separatesQuality(results);
  final rates = <String, double>{
    'followsFormat': (100 * format / n).roundToDouble(),
    'quoteAccuracy': quotes == 0
        ? 100
        : (100 * verified / quotes).roundToDouble(),
    'rewriteGrounded': (100 * grounded / n).roundToDouble(),
    'dimensionsDiffer': (100 * differ / n).roundToDouble(),
    'separatesQuality': separates ? 100 : 0,
  };
  final summary =
      'format followed ${rates['followsFormat']!.round()}% · '
      'quotes real ${rates['quoteAccuracy']!.round()}% · '
      'rewrite grounded ${rates['rewriteGrounded']!.round()}% · '
      'dimensions differ ${rates['dimensionsDiffer']!.round()}%\n'
      'average score: strong ${mean(AnswerQuality.strong).toStringAsFixed(1)}'
      ' vs weak ${mean(AnswerQuality.weak).toStringAsFixed(1)}'
      ' (${separates ? 'separated' : 'NOT separated by 2 points'})';
  print('\n$summary');

  final result = <String, Object?>{
    'style': style.name,
    'mode': mode,
    'cases': n,
    'rates': rates,
    'averageStrong': mean(AnswerQuality.strong),
    'averageWeak': mean(AnswerQuality.weak),
  };
  File(outPath)
    ..createSync(recursive: true)
    ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(result));
  File('build/eval/feedback_${style.name}_$mode.md')
    ..createSync(recursive: true)
    ..writeAsStringSync('$report\n## Summary\n\n$summary\n');
  print('Summary: $outPath');

  final baselinePath = one('baseline');
  if (baselinePath != null) {
    final baseline = jsonDecode(
      File(baselinePath).readAsStringSync(),
    ) as Map<String, Object?>;
    final bad = regressions(
      result,
      baseline,
      tolerance,
      keys: feedbackRateKeys,
    );
    if (bad.isEmpty) {
      print('No regression against $baselinePath (tolerance $tolerance).');
    } else {
      print('REGRESSION against $baselinePath:');
      for (final b in bad) {
        print('  - $b');
      }
      exit(1);
    }
  }
}
