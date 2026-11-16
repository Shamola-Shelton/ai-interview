// Runs a fixed set of interview questions against two sample CVs and scores
// every model answer, so prompt changes can be compared with numbers.
//
// Calls go through the backend, exactly like the app. Start it locally first
// (cd backend && npx wrangler dev), then:
//   dart run tool/eval_answers.dart [style] [cv-only]
// BACKEND_URL (environment or .env) overrides http://127.0.0.1:8787.
//
// style is a ResponseStyle name (default: short). Each run makes 48 calls
// (plus 2 story-bank calls); the script waits and retries when the backend
// says it is busy. Full answers are written to build/eval/ for reading.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/eval/answer_scorer.dart';
import 'package:ai_interview/llm/backend_llm_client.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/llm/grounding.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/prompt_builder.dart';
import 'package:ai_interview/session/session_state.dart';

import 'file_secret_store.dart';

/// cv: whether a strong answer should draw on the candidate's background.
/// Off-CV questions are not marked down for skipping CV specifics.
const questions = [
  (q: 'Tell me about yourself.', cv: true),
  (q: 'Why do you want this role?', cv: true),
  (q: 'Tell me about a time you disagreed with a teammate.', cv: true),
  (q: 'Describe a project you are most proud of.', cv: true),
  (q: 'What is your biggest weakness?', cv: true),
  (q: 'Explain a time you failed and what you learned.', cv: true),
  (q: 'How do you prioritise when everything is urgent?', cv: true),
  (q: 'Tell me about a time you had to learn something quickly.', cv: true),
  (q: 'How would you handle a production incident at 2am?', cv: false),
  (q: 'Give me an example of influencing without authority.', cv: true),
  (q: 'What would your last manager say about you?', cv: true),
  (q: 'How do you make sure your work is high quality?', cv: true),
  (q: 'Tell me about a decision you made with incomplete data.', cv: true),
  (q: 'Why are you leaving your current job?', cv: true),
  (q: 'Describe a time you improved a process.', cv: true),
  (q: 'How do you handle tough feedback?', cv: true),
  (q: 'What does success look like in your first 90 days?', cv: false),
  (q: 'Tell me about a time you missed a deadline.', cv: true),
  (q: 'How do you explain technical work to non-technical people?', cv: true),
  (q: 'Do you have any questions for us?', cv: false),
  (q: 'Where do you see yourself in five years?', cv: false),
  (q: "What's a book or idea that changed how you work?", cv: false),
  (
    q: "What would you do if you disagreed with your manager's call?",
    cv: false,
  ),
  (
    q: 'How would you approach your first week if the team had no docs?',
    cv: false,
  ),
];

// Fictional candidates.
const candidates = [
  (
    name: 'Jordan',
    role: 'Senior Backend Engineer',
    cv: '''
SUMMARY
Backend engineer with 7 years building payment and data platforms.

EXPERIENCE
Northwind Payments, Senior Software Engineer, 2021 - present
- Moved the ledger service from MySQL to PostgreSQL with zero downtime, cutting p99 latency from 480ms to 120ms.
- Built an idempotent payouts API in Go handling 2M requests per day.
- Led on-call rotation of 6 engineers; reduced pages by 35% with better alerting in Grafana.

Brightlane Analytics, Software Engineer, 2018 - 2021
- Built Kafka ingestion pipelines processing 40k events per second.
- Mentored 3 junior engineers.

SKILLS
Go, Python, PostgreSQL, Kafka, Kubernetes, Terraform, AWS
''',
    job:
        'Senior Backend Engineer at a fintech. Own reliable, scalable '
        'payment APIs in Go on Kubernetes. Lead incident response, mentor '
        'engineers, work with product on roadmap trade-offs.',
  ),
  (
    name: 'Priya',
    role: 'Product Marketing Manager',
    cv: '''
SUMMARY
Product marketer with 5 years in B2B SaaS launches.

EXPERIENCE
Cobalt CRM, Product Marketing Manager, 2022 - present
- Ran the launch of Cobalt Insights, reaching 1,200 paying teams in 6 months.
- Rebuilt the pricing page with sales; trial-to-paid conversion rose from 9% to 14%.
- Interviewed 45 customers to build the first buyer personas.

Fernhill Software, Marketing Associate, 2020 - 2022
- Wrote the competitive battlecards used by a 20-person sales team.
- Grew the newsletter from 3k to 11k subscribers.

SKILLS
Positioning, pricing, customer research, HubSpot, Amplitude
''',
    job:
        'Product Marketing Manager for a B2B analytics product. Own '
        'positioning and launches, partner with sales enablement, run '
        'customer research, and drive adoption metrics.',
  ),
];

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

Future<void> main(List<String> args) async {
  final style = ResponseStyle.fromName(args.isEmpty ? 'short' : args[0]);
  final cvOnly = args.contains('cv-only');
  final fromConfig = readKey('BACKEND_URL');
  final url = fromConfig.isEmpty ? 'http://127.0.0.1:8787' : fromConfig;
  var model = '';
  final llm = BackendLlmClient(
    baseUrl: url,
    auth: DeviceAuth(baseUrl: url, store: FileSecretStore()),
    onFallback: (m) => model = m,
  );
  const scorer = AnswerScorer();
  final report = StringBuffer('# Eval: $url · ${style.name}\n\n');
  print('Backend $url · style ${style.name}\n');

  final totals = <int>[];
  var withinLimit = 0;
  var namesCv = 0;
  var cvQuestions = 0;
  var grounded = 0;
  var clean = 0;
  var direct = 0;
  var rewrites = 0;
  for (final c in candidates) {
    final context = const ContextBudget().apply(
      documents: [SourceDocument(title: 'CV', kind: 'cv', body: c.cv)],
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
    print('== ${c.name} (${c.role})');
    report.writeln('## ${c.name} (${c.role})\n\n### Story bank\n\n$stories\n');
    for (final (:q, :cv) in questions) {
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
      final tag = cv ? '' : ' [off-CV]';
      final via = model.isEmpty ? '' : ' (via $model)';
      final fixed = rewrote ? ' (rewritten)' : '';
      print('${s.total}/${AnswerScore.maxTotal}  ${s.words}w  $q$tag$via$fixed');
      if (flags.isNotEmpty) print('      ! ${flags.join(' · ')}');
      report
        ..writeln('### ${s.total}/${AnswerScore.maxTotal} · $q$tag')
        ..writeln(flags.isEmpty ? '' : '\n_${flags.join(' · ')}_')
        ..writeln('\n$answer\n');
    }
    print('');
  }
  final n = totals.length;
  String pct(int x, [int? of]) => '${(100 * x / (of ?? n)).round()}%';
  final summary =
      'Average ${(totals.reduce((a, b) => a + b) / n).toStringAsFixed(2)}'
      '/${AnswerScore.maxTotal} over $n answers\n'
      'within limit ${pct(withinLimit)} · names CV ${pct(namesCv, cvQuestions)}'
      ' (of CV questions) · no invented numbers ${pct(grounded)} · '
      'no buzzwords ${pct(clean)} · direct opening ${pct(direct)}\n'
      '$rewrites of $n answers needed the figure-check rewrite';
  print(summary);
  final out = File('build/eval/backend_${style.name}.md')
    ..createSync(recursive: true)
    ..writeAsStringSync('$report\n## Summary\n\n$summary\n');
  print('\nFull answers: ${out.path}');
}
