import 'package:ai_interview/features/live_session/widgets/status_widgets.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:flutter/material.dart';

/// Streamed feedback (Mode 1) or delivery check, with the score badge.
class OutputCard extends StatelessWidget {
  const OutputCard({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  static final _scorePattern = RegExp(
    r'Score:\s*(\d+(?:\.\d+)?)\s*/\s*10',
    caseSensitive: false,
  );

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final match = _scorePattern.firstMatch(s.output);
    final score = match == null ? null : double.tryParse(match.group(1)!);
    final body = match == null
        ? s.output
        : s.output.replaceFirst(match.group(0)!, '').trimLeft();
    return Card(
      key: const Key('outputCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.insights, size: 18, color: scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.mode == PracticeMode.coach
                        ? 'Feedback'
                        : 'Delivery check',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (score != null) ScoreBadge(score: score),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(
              body.isEmpty ? '…' : body,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
            ),
          ],
        ),
      ),
    );
  }
}

/// Words, pace and fillers for every attempt at the question.
class AttemptsCard extends StatelessWidget {
  const AttemptsCard({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Attempts', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 4),
          for (final at in s.attempts)
            Text(
              '#${at.attemptNo}: ${at.metrics.wordCount} words'
              '${at.metrics.wordsPerMinute == null ? '' : ', ${at.metrics.wordsPerMinute} wpm'}'
              ', ${at.metrics.fillerCount} fillers',
            ),
        ],
      ),
    ),
  );
}

/// Try again, retry the question, or go to the next one.
class ReviewActions extends StatelessWidget {
  const ReviewActions({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (s.canRetryLlm)
          FilledButton.icon(
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
            onPressed: a.retryLlm,
          ),
        if (s.question != null)
          FilledButton.tonalIcon(
            key: const Key('retryButton'),
            icon: const Icon(Icons.replay),
            label: const Text('Retry question'),
            onPressed: a.retry,
          ),
        OutlinedButton.icon(
          key: const Key('nextButton'),
          icon: const Icon(Icons.skip_next),
          label: const Text('Next question'),
          onPressed: a.nextQuestion,
        ),
      ],
    ),
  );
}

/// Mode 2: every question of the session with its model answer.
class SessionReviewSection extends StatelessWidget {
  const SessionReviewSection({
    required this.state,
    required this.actions,
    super.key,
  });

  final SessionViewState state;
  final SessionActions actions;

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) {
    final items = s.reviewItems.isNotEmpty
        ? s.reviewItems
        : [
            if (s.question != null)
              QuestionReviewItem(
                question: s.question!,
                modelAnswer: s.modelAnswer,
              ),
          ];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'No questions answered in this session yet.',
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    return Column(
      key: const Key('sessionReviewSection'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(
            'Session review (${items.length} '
            '${items.length == 1 ? 'question' : 'questions'})',
            style: theme.textTheme.titleMedium,
          ),
        ),
        for (var i = 0; i < items.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.format_quote, size: 18, color: scheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Question ${i + 1}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(items[i].question, style: theme.textTheme.titleMedium),
                  if (items[i].modelAnswer.isNotEmpty) ...[
                    const Divider(height: 20),
                    Row(
                      children: [
                        Icon(
                          Icons.auto_awesome,
                          size: 16,
                          color: scheme.tertiary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Model answer',
                            style: theme.textTheme.labelLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      items[i].modelAnswer,
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}
