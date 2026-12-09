// Runs the evaluation set (tool/eval/dataset.dart: 200 questions, 6 fictional
// candidates) against the model and scores every answer, so prompt and model
// changes can be compared with numbers instead of by eye.
//
// Calls go through the backend, exactly like the app. Start it locally first
// (cd backend && npx wrangler dev), then:
//   dart run tool/eval_answers.dart [options]
//
// Options
//   --style=NAME       a ResponseStyle name (default: short)
//   --creative         the opt-in "creative examples" mode (default: grounded)
//   --sample=N         N questions per candidate, spread across categories
//                      (default 12; --full runs all 200)
//   --full             every question for every selected candidate
//   --candidate=ID     only this candidate (repeatable), e.g. jordan, nocv
//   --category=NAME    only this category (repeatable), e.g. setback
//   --out=PATH         write a JSON summary (default build/eval/summary.json)
//   --baseline=PATH    compare with an earlier summary; exit code 1 when a
//                      rate drops by more than --tolerance (default 5 points)
//   --tolerance=N
//   --judge            also ask a model to rate each answer for relevance
//                      and naturalness (1-5 each; one extra call per answer).
//                      The judge can share the answering model's blind spots:
//                      read its notes, and compare judged runs only with
//                      judged runs.
//
// BACKEND_URL (environment or .env) overrides http://127.0.0.1:8787. A full
// run is 200 x 6 calls: use the default sample for everyday changes. Full
// answers are written to build/eval/ for reading.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/eval/answer_judge.dart';
import 'package:ai_interview/eval/answer_scorer.dart';
import 'package:ai_interview/llm/backend_llm_client.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/llm/grounding.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/prompt_builder.dart';
import 'package:ai_interview/session/session_state.dart';

import 'eval/dataset.dart';
import 'file_secret_store.dart';

/// The key from the environment, or else from a `.env` file in the project
/// root (KEY=value lines; surrounding quotes are stripped).
String readKey(String name) {
  final fromEnv = Platform.environment[name];
  if (fromEnv != null && fromEnv.trim().isNotEmpty) return fromEnv.trim();
  final file = File('.env');
  if (!file.existsSync()) return '';
  for (final line in file.readAsLinesSync()) {
    final i = line.indexOf('=');
    if (i <= 0 || line.substring(0, i).trim() != name) continue;
    var value = line.substring(i + 1).trim();
    if (value.length >= 2 &&
        (value.startsWith('"') || value.startsWith("'")) &&
        value.endsWith(value[0])) {
      value = value.substring(1, value.length - 1);
    }
    return value;
  }
  return '';
}

Future<String> ask(LlmClient llm, LlmRequest request) async {
  for (var attempt = 0; ; attempt++) {
    try {
      return tidyLengthCut(await llm.stream(request).join());
    } on LlmException catch (e) {
      final transient =
          e.kind == LlmErrorKind.rateLimited ||
          e.kind == LlmErrorKind.network ||
          e.kind == LlmErrorKind.server;
      if (!transient || attempt >= 5) rethrow;
      final wait = e.retryAfter ?? Duration(seconds: 15 * (attempt + 1));
      stderr.writeln('  rate limited, waiting ${wait.inSeconds}s');
      await Future<void>.delayed(wait + const Duration(seconds: 1));
    }
  }
}

/// `--name=value` options, repeatable ones collected into lists.
Map<String, List<String>> parseArgs(List<String> args) {
  final out = <String, List<String>>{};
  for (final a in args) {
    if (!a.startsWith('--')) continue;
    final i = a.indexOf('=');
    final key = i < 0 ? a.substring(2) : a.substring(2, i);
    out.putIfAbsent(key, () => []).add(i < 0 ? 'true' : a.substring(i + 1));
  }
  return out;
}

/// [n] questions taken in turn from each category (the first of every
/// category, then the second of each, and so on), so a sample touches every
/// category and is the same on every run.
List<EvalQuestion> spread(List<EvalQuestion> all, int n) {
  if (n >= all.length) return all;
  final groups = <String, List<EvalQuestion>>{};
  for (final q in all) {
    groups.putIfAbsent(q.category, () => []).add(q);
  }
  final out = <EvalQuestion>[];
  for (var round = 0; out.length < n; round++) {
    for (final g in groups.values) {
      if (round < g.length && out.length < n) out.add(g[round]);
    }
  }
  return out;
}

/// The rates in a summary that a run is compared on.
const rateKeys = [
  'withinLimit',
  'namesCv',
  'noInventedNumbers',
  'noBuzzwords',
  'directOpening',
  'judgedRelevant',
  'judgedNatural',
];

/// Rates (0-100) that fell by more than [tolerance] points against [baseline].
List<String> regressions(
  Map<String, Object?> now,
  Map<String, Object?> baseline,
  double tolerance, {
  List<String> keys = rateKeys,
}) {
  final a = now['rates']! as Map<String, Object?>;
  final b = baseline['rates']! as Map<String, Object?>;
  return [
    for (final k in keys)
      if (b[k] != null &&
          a[k] != null &&
          (b[k]! as num) - (a[k]! as num) > tolerance)
        '$k fell from ${b[k]} to ${a[k]}',
  ];
}

Future<void> main(List<String> args) async {
  final opts = parseArgs(args);
  String? one(String k) => opts[k]?.last;
  final style = ResponseStyle.fromName(one('style') ?? 'short');
  final cvOnly = !opts.containsKey('creative');
  final full = opts.containsKey('full');
  final sample = int.tryParse(one('sample') ?? '') ?? 12;
  final wantedCandidates = opts['candidate']?.toSet();
  final wantedCategories = opts['category']?.toSet();
  final tolerance = double.tryParse(one('tolerance') ?? '') ?? 5;
  final outPath = one('out') ?? 'build/eval/summary.json';
  final judge = opts.containsKey('judge');

  final people = [
    for (final c in evalCandidates)
      if (wantedCandidates == null || wantedCandidates.contains(c.id)) c,
  ];
  final pool = [
    for (final q in evalQuestions)
      if (wantedCategories == null || wantedCategories.contains(q.category)) q,
  ];
  if (people.isEmpty || pool.isEmpty) {
    stderr.writeln('No candidates or questions match those filters.');
    exit(2);
  }
  final questions = full ? pool : spread(pool, sample);

  final fromConfig = readKey('BACKEND_URL');
  final url = fromConfig.isEmpty ? 'http://127.0.0.1:8787' : fromConfig;
  var model = '';
  final llm = BackendLlmClient(
    baseUrl: url,
    auth: DeviceAuth(baseUrl: url, store: FileSecretStore()),
    onFallback: (m) => model = m,
  );
  const scorer = AnswerScorer();
  final mode = cvOnly ? 'grounded' : 'creative';
  final report = StringBuffer('# Eval: $url · ${style.name} · $mode\n\n');
  print(
    'Backend $url · style ${style.name} · $mode · '
    '${people.length} candidates x ${questions.length} questions\n',
  );

  final totals = <int>[];
  final byCategory = <String, List<int>>{};
  var withinLimit = 0;
  var namesCv = 0;
  var cvQuestions = 0;
  var grounded = 0;
  var clean = 0;
  var direct = 0;
  var rewrites = 0;
  var judged = 0;
  var relevant = 0;
  var natural = 0;
  for (final c in people) {
    final context = const ContextBudget().apply(
      documents: [
        if (c.cv.trim().isNotEmpty)
          SourceDocument(title: 'CV', kind: 'cv', body: c.cv),
      ],
      jobDescription: c.job,
    );
    final prompts = PromptBuilder(
      candidateName: c.name,
      targetRole: c.role,
      context: context,
      responseStyle: style,
      cvOnly: cvOnly,
    );
    final stories = await ask(llm, prompts.storyBank());
    print('== ${c.name} (${c.role}, ${c.richness.name} CV)');
    report.writeln('## ${c.name} (${c.role})\n\n### Story bank\n\n$stories\n');
    for (final eq in questions) {
      final q = eq.text;
      // A candidate with no CV has nothing to name, so CV specifics are
      // not expected of them.
      final cv = eq.usesCv && c.cv.trim().isNotEmpty;
      model = '';
      var answer = await ask(llm, prompts.modelAnswer(q, storyBank: stories));
      // Same safety net as the app: one rewrite when a figure is not in the
      // candidate's materials.
      final known = '${c.cv}\n${c.job}\n$q';
      final unsupported = Grounding.unsupported(answer, known: known);
      var rewrote = false;
      if (cvOnly && unsupported.isNotEmpty) {
        rewrote = true;
        answer = await ask(
          llm,
          prompts.modelAnswer(
            q,
            storyBank: stories,
            previousAnswer: answer,
            unsupported: unsupported,
          ),
        );
        rewrites++;
      }
      final s = scorer.score(
        answer: answer,
        cv: c.cv,
        maxWords: style.maxWords,
        cvExpected: cv,
        question: q,
      );
      totals.add(s.total);
      byCategory.putIfAbsent(eq.category, () => []).add(s.total);
      if (s.withinLimit) withinLimit++;
      if (cv) {
        cvQuestions++;
        if (s.namesCv) namesCv++;
      }
      if (s.ungroundedNumbers.isEmpty) grounded++;
      if (s.bannedPhrases.isEmpty) clean++;
      if (s.directOpening) direct++;
      final flags = [
        if (!s.withinLimit) 'over limit (${s.words}/${style.maxWords})',
        if (!s.namesCv && cv) 'no CV specifics',
        if (s.ungroundedNumbers.isNotEmpty)
          'numbers not in CV: ${s.ungroundedNumbers.join(', ')}',
        if (s.bannedPhrases.isNotEmpty)
          'buzzwords: ${s.bannedPhrases.join(', ')}',
        if (!s.directOpening) 'filler opening',
      ];
      if (judge) {
        final verdict = AnswerJudgement.parse(
          await ask(
            llm,
            const AnswerJudge().request(question: q, answer: answer),
          ),
        );
        if (verdict != null) {
          judged++;
          if (verdict.relevant) relevant++;
          if (verdict.soundsNatural) natural++;
          if (!verdict.relevant) {
            flags.add('judge: off the question (${verdict.relevance}/5)');
          }
          if (!verdict.soundsNatural) {
            flags.add('judge: not natural (${verdict.natural}/5)');
          }
          if (verdict.note.isNotEmpty && verdict.note.toLowerCase() != 'none') {
            flags.add('judge note: ${verdict.note}');
          }
        }
      }
      final tag = cv ? '' : ' [off-CV]';
      final via = model.isEmpty ? '' : ' (via $model)';
      final fixed = rewrote ? ' (rewritten)' : '';
      print(
        '${s.total}/${AnswerScore.maxTotal}  ${s.words}w  '
        '[${eq.id}] $q$tag$via$fixed',
      );
      if (flags.isNotEmpty) print('      ! ${flags.join(' · ')}');
      report
        ..writeln('### ${s.total}/${AnswerScore.maxTotal} · [${eq.id}] $q$tag')
        ..writeln(flags.isEmpty ? '' : '\n_${flags.join(' · ')}_')
        ..writeln('\n$answer\n');
    }
    print('');
  }
  final n = totals.length;
  double pctNum(int x, [int? of]) => 100 * x / (of ?? n);
  String pct(int x, [int? of]) => '${pctNum(x, of).round()}%';
  final average = totals.reduce((a, b) => a + b) / n;
  final summary =
      'Average ${average.toStringAsFixed(2)}'
      '/${AnswerScore.maxTotal} over $n answers\n'
      'within limit ${pct(withinLimit)} · names CV ${pct(namesCv, cvQuestions)}'
      ' (of CV questions) · no invented numbers ${pct(grounded)} · '
      'no buzzwords ${pct(clean)} · direct opening ${pct(direct)}\n'
      '$rewrites of $n answers needed the figure-check rewrite'
      '${judge && judged > 0 ? '\njudge: relevant ${pct(relevant, judged)} · natural '
                '${pct(natural, judged)} (of $judged judged)' : ''}';
  print(summary);
  print('\nAverage by category:');
  for (final e in byCategory.entries) {
    final avg = e.value.reduce((a, b) => a + b) / e.value.length;
    print('  ${e.key.padRight(15)} ${avg.toStringAsFixed(2)}');
  }

  final result = <String, Object?>{
    'style': style.name,
    'mode': mode,
    'answers': n,
    'average': double.parse(average.toStringAsFixed(3)),
    'rewrites': rewrites,
    'rates': {
      'withinLimit': pctNum(withinLimit).roundToDouble(),
      'namesCv': cvQuestions == 0
          ? 100.0
          : pctNum(namesCv, cvQuestions).roundToDouble(),
      'noInventedNumbers': pctNum(grounded).roundToDouble(),
      'noBuzzwords': pctNum(clean).roundToDouble(),
      'directOpening': pctNum(direct).roundToDouble(),
      if (judge && judged > 0) ...{
        'judgedRelevant': pctNum(relevant, judged).roundToDouble(),
        'judgedNatural': pctNum(natural, judged).roundToDouble(),
      },
    },
    'byCategory': {
      for (final e in byCategory.entries)
        e.key: double.parse(
          (e.value.reduce((a, b) => a + b) / e.value.length).toStringAsFixed(3),
        ),
    },
  };
  File(outPath)
    ..createSync(recursive: true)
    ..writeAsStringSync(const JsonEncoder.withIndent('  ').convert(result));
  final out = File('build/eval/backend_${style.name}_$mode.md')
    ..createSync(recursive: true)
    ..writeAsStringSync('$report\n## Summary\n\n$summary\n');
  print('\nSummary: $outPath\nFull answers: ${out.path}');

  final baselinePath = one('baseline');
  if (baselinePath != null) {
    final baseline = jsonDecode(
      File(baselinePath).readAsStringSync(),
    ) as Map<String, Object?>;
    final bad = regressions(result, baseline, tolerance);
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
