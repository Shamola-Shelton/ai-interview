// Prints model answers for hand-picked situations, to read them with your own
// eyes. Calls go through the backend like the app does:
//   dart run tool/probe_answers.dart [backend-url] [style] [cv-only]
// The backend URL defaults to BACKEND_URL (environment or .env), then to
// http://127.0.0.1:8787.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/llm/backend_llm_client.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/llm/grounding.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/prompt_builder.dart';
import 'package:ai_interview/session/session_state.dart';

import 'file_secret_store.dart';

const job =
    'Image Reviewer, e-commerce team. Review product images, flag '
    'inconsistencies, make sure labelling is correct, and keep the catalogue '
    'organised. Work with the content team and meet daily review targets.';

const questions = [
  'How was your day?',
  'Did you find us okay?',
  'How was your weekend?',
  'Tell me about yourself.',
  'Why do you want this role?',
  'Tell me about a time you failed.',
  'What is your biggest weakness?',
  'How do you handle tight deadlines?',
  'What would you do if you disagreed with a teammate?',
];

String backendUrl(List<String> args) {
  if (args.isNotEmpty && args[0].startsWith('http')) return args[0];
  final fromEnv = Platform.environment['BACKEND_URL'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  final file = File('.env');
  if (file.existsSync()) {
    for (final line in file.readAsLinesSync()) {
      if (line.startsWith('BACKEND_URL=')) {
        return line.substring('BACKEND_URL='.length).trim();
      }
    }
  }
  return 'http://127.0.0.1:8787';
}

/// One answer, retrying when the backend says the AI is busy.
Future<String> ask(LlmClient llm, LlmRequest request) async {
  for (var attempt = 0; ; attempt++) {
    try {
      return tidyLengthCut(await llm.stream(request).join());
    } on LlmException catch (e) {
      final transient =
          e.kind == LlmErrorKind.rateLimited || e.kind == LlmErrorKind.server;
      if (!transient || attempt >= 5) rethrow;
      final wait = e.retryAfter ?? Duration(seconds: 15 * (attempt + 1));
      stderr.writeln('  busy, waiting ${wait.inSeconds}s');
      await Future<void>.delayed(wait + const Duration(seconds: 1));
    }
  }
}

Future<void> main(List<String> args) async {
  final url = backendUrl(args);
  final style = ResponseStyle.fromName(args.length > 1 ? args[1] : 'short');
  final cvOnly = args.contains('cv-only');
  final llm = BackendLlmClient(
    baseUrl: url,
    auth: DeviceAuth(baseUrl: url, store: FileSecretStore()),
  );
  print('Backend $url · style ${style.name}\n');
  for (final (label, docs) in [
    ('NO CV (name and role only)', <SourceDocument>[]),
    (
      'WITH CV',
      [
        const SourceDocument(
          title: 'CV',
          kind: 'cv',
          body:
              'Shelton Juma\n'
              'Quality Assistant, Kilimani Supplies, 2022 - present\n'
              '- Checked about 300 product listings a week for wrong photos '
              'and labels.\n'
              '- Built a simple spreadsheet checklist the team now uses.\n'
              'Customer support agent, Mombasa Telecom, 2020 - 2022\n'
              '- Answered 60 chats a day; held a 95% satisfaction score.\n',
        ),
      ],
    ),
  ]) {
    print('=== $label');
    final prompts = PromptBuilder(
      candidateName: 'Shelton',
      targetRole: 'Generalist',
      context: const ContextBudget().apply(
        documents: docs,
        jobDescription: job,
      ),
      responseStyle: style,
      fullDocuments: docs,
      cvOnly: cvOnly,
    );
    // The app builds a story bank once per session when there is a CV.
    final stories = docs.isEmpty && cvOnly
        ? ''
        : await ask(llm, prompts.storyBank());
    if (stories.isNotEmpty) print('Story bank:\n$stories');
    for (final q in questions) {
      // Same loop as the app: one rewrite when figures are not in the CV.
      final known = '$job\n$q\n${docs.map((d) => d.body).join('\n')}';
      var text = await ask(llm, prompts.modelAnswer(q, storyBank: stories));
      final bad = !cvOnly || PromptBuilder.isSmallTalk(q)
          ? <String>[]
          : Grounding.unsupported(text, known: known);
      var note = '';
      if (bad.isNotEmpty) {
        final first = text;
        text = await ask(
          llm,
          prompts.modelAnswer(
            q,
            storyBank: stories,
            previousAnswer: first,
            unsupported: bad,
          ),
        );
        final left = Grounding.unsupported(text, known: known);
        note =
            '   [rewrote: removed ${bad.join(', ')}'
            '${left.isEmpty ? '' : '; STILL has ${left.join(', ')}'}]';
      }
      print('\nQ: $q$note\n$text');
    }
    print('');
  }
}
