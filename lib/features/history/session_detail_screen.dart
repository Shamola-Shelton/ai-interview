import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/features/live_session/widgets/feedback_view.dart';
import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SessionDetailScreen extends ConsumerWidget {
  const new({required this.sessionId, super.key});

  final int sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Session'),
        actions: [
          IconButton(
            tooltip: 'Delete session',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await confirm(
                context,
                title: 'Delete session?',
                message: 'Deletes its questions, transcript and attempts.',
              );
              if (!ok) return;
              await ref.read(databaseProvider).deleteSession(sessionId);
              if (context.mounted) context.pop();
            },
          ),
        ],
      ),
      body: AsyncView(
        value: ref.watch(questionsProvider(sessionId)),
        builder: (questions) => questions.isEmpty
            ? const EmptyState(
                icon: Icons.question_mark,
                message: 'No questions were asked in this session.',
              )
            : ListView(
                padding: const EdgeInsets.all(8),
                children: [for (final q in questions) _QuestionTile(q)],
              ),
      ),
    );
  }
}

class _QuestionTile extends ConsumerWidget {
  const new(this.question);

  final Question question;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attempts = ref.watch(attemptsProvider(question.id)).value ?? const [];
    final theme = Theme.of(context);
    return Card(
      child: ExpansionTile(
        title: Text(question.body),
        subtitle: Text(
          '${attempts.length} attempt${attempts.length == 1 ? '' : 's'}'
          '${question.source == 'detected'
              ? ' · detected'
              : question.source == 'manual'
              ? ' · marked manually'
              : ' · typed'}',
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (attempts.length > 1) _Trend(attempts),
          for (final a in attempts) ...[
            const Divider(),
            Text('Attempt ${a.attemptNo}', style: theme.textTheme.titleSmall),
            if (a.transcript.isNotEmpty)
              Text(
                '${a.wordCount} words'
                '${a.durationMs > 0 ? ' · ${(a.durationMs / 1000).round()} s' : ''}'
                ' · ${a.fillerCount} fillers',
                style: theme.textTheme.bodySmall,
              ),
            if (a.modelAnswer != null && a.modelAnswer!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Model answer', style: theme.textTheme.labelLarge),
              SelectableText(a.modelAnswer!),
            ],
            if (a.transcript.isNotEmpty ||
                a.modelAnswer == null ||
                a.modelAnswer!.isEmpty) ...[
              const SizedBox(height: 8),
              Text('Your answer', style: theme.textTheme.labelLarge),
              SelectableText(a.transcript.isEmpty ? '(none)' : a.transcript),
            ],
            if (a.feedback.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Feedback', style: theme.textTheme.labelLarge),
              if (CoachFeedback.parse(a.feedback) case final f
                  when f.isStructured)
                FeedbackView(feedback: f, answer: a.transcript)
              else
                SelectableText(a.feedback),
            ],
          ],
        ],
      ),
    );
  }
}

/// Simple per-attempt progression: words and filler counts.
class _Trend extends StatelessWidget {
  const new(this.attempts);
  final List<Attempt> attempts;

  @override
  Widget build(BuildContext context) {
    final first = attempts.first;
    final last = attempts.last;
    final fillerDelta = last.fillerCount - first.fillerCount;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        'Since attempt 1: filler words '
        '${fillerDelta == 0
            ? 'unchanged'
            : fillerDelta < 0
            ? 'down ${-fillerDelta}'
            : 'up $fillerDelta'}'
        ', length ${first.wordCount} → ${last.wordCount} words.',
      ),
    );
  }
}
