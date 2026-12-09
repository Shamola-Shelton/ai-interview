import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/features/live_session/widgets/feedback_view.dart';
import 'package:ai_interview/features/live_session/widgets/status_widgets.dart';
import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:ai_interview/session/attempt_progress.dart';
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

/// Mode 1 feedback as scores, quotes and a rewrite. Falls back to
/// [OutputCard] when the reply does not follow the format.
class FeedbackCard extends StatelessWidget {
  const FeedbackCard({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  /// Whether [output] is in the structured format, so this card applies.
  static bool applies(SessionViewState s) =>
      s.mode == PracticeMode.coach && CoachFeedback.parse(s.output).isStructured;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final feedback = CoachFeedback.parse(state.output);
    return Card(
      key: const Key('outputCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.insights, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Feedback', style: theme.textTheme.labelLarge),
                ),
                if (feedback.overall != null)
                  ScoreBadge(score: feedback.overall!),
              ],
            ),
            const SizedBox(height: 10),
            FeedbackView(
              feedback: feedback,
              answer: state.answerText,
              warnings: state.feedbackWarnings,
            ),
          ],
        ),
      ),
    );
  }
}

/// Scores, words, pace and fillers for every attempt at the question, and how
/// the scores moved since the first scored attempt.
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
              '#${at.attemptNo}: '
              '${at.score == null ? '' : '${_fmt(at.score!)}/10, '}'
              '${at.metrics.wordCount} words'
              '${at.metrics.wordsPerMinute == null ? '' : ', ${at.metrics.wordsPerMinute} wpm'}'
              ', ${at.metrics.fillerCount} fillers',
            ),
          if (AttemptProgress.of(s.attempts) case final progress?)
            _ProgressSummary(progress: progress),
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
        if (s.mode == PracticeMode.coach &&
            s.phase == SessionPhase.review &&
            s.answerText.trim().isNotEmpty)
          OutlinedButton.icon(
            key: const Key('editAnswer'),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit what I said'),
            onPressed: () => _editAnswer(context),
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

/// Fix words speech recognition got wrong, then coach the answer again.
extension on ReviewActions {
  Future<void> _editAnswer(BuildContext context) async {
    final corrected = await showDialog<String>(
      context: context,
      builder: (_) => _EditAnswerDialog(initial: s.answerText),
    );
    if (corrected != null) await a.correctAnswer(corrected);
  }
}

class _EditAnswerDialog extends StatefulWidget {
  const _EditAnswerDialog({required this.initial});

  final String initial;

  @override
  State<_EditAnswerDialog> createState() => _EditAnswerDialogState();
}

class _EditAnswerDialogState extends State<_EditAnswerDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit what I said'),
    content: TextField(
      key: const Key('editAnswerField'),
      controller: _controller,
      maxLines: 8,
      minLines: 3,
      autofocus: true,
      decoration: const InputDecoration(
        helperText: 'Fix misheard words; the coach will score it again.',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('saveAnswerEdit'),
        onPressed: () => Navigator.pop(context, _controller.text),
        child: const Text('Coach again'),
      ),
    ],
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

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);

String _signed(double v) => '${v > 0 ? '+' : v < 0 ? '−' : '±'}${_fmt(v.abs())}';

class _ProgressSummary extends StatelessWidget {
  const _ProgressSummary({required this.progress});

  final AttemptProgress progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const Key('attemptProgress'),
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Attempt ${progress.fromAttempt} to ${progress.toAttempt}: '
            '${_fmt(progress.from)} → ${_fmt(progress.to)} '
            '(${_signed(progress.change)})',
            style: theme.textTheme.labelLarge,
          ),
          if (progress.dimensions.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final e in progress.dimensions.entries)
                  Chip(
                    key: Key('progress_${e.key.name}'),
                    label: Text('${e.key.label} ${_signed(e.value)}'),
                    side: BorderSide(
                      color: SemanticColors.forScore(
                        context,
                        e.value > 0 ? 8 : (e.value < 0 ? 2 : 6),
                      ).accent,
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
