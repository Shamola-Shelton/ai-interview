import 'dart:async';

import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/features/live_session/widgets/status_widgets.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The question being answered, with the attempt number and what was heard.
class QuestionCard extends StatelessWidget {
  const QuestionCard({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) {
    final palette = ModePalette.of(context, s.mode);
    return Card(
      key: const Key('questionCard'),
      color: palette.container,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.border.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.format_quote, size: 18, color: palette.onContainer),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.attemptNo > 1
                        ? 'Question · attempt ${s.attemptNo}'
                        : 'Question',
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: palette.onContainer),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              s.question!,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(color: palette.onContainer, height: 1.25),
            ),
            if (s.heardQuestion != null) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.spellcheck, size: 16, color: palette.onContainer),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Understood as: ${s.heardQuestion}',
                      key: const Key('heardQuestion'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: palette.onContainer,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Mode 2: the streamed model answer, with save, copy and hide.
class ModelAnswerCard extends StatelessWidget {
  const ModelAnswerCard({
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
    final generating = s.phase == SessionPhase.generatingModelAnswer;
    if (s.modelAnswer.isEmpty && !generating) return const SizedBox.shrink();
    final palette = ModePalette.of(context, s.mode);
    final theme = Theme.of(context);
    return Card(
      key: const Key('modelAnswerCard'),
      color: palette.container.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.border.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: palette.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Model answer',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (!generating && s.modelAnswer.isNotEmpty)
                  IconButton(
                    key: const Key('saveAnswerButton'),
                    tooltip: s.answerSaved
                        ? 'Saved to this job'
                        : 'Save to answer library',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      s.answerSaved ? Icons.bookmark : Icons.bookmark_outline,
                      size: 18,
                    ),
                    onPressed: s.answerSaved
                        ? null
                        : () async {
                            await a.saveModelAnswer();
                            if (context.mounted) {
                              showSnack(context, 'Saved to answer library');
                            }
                          },
                  ),
                if (!generating && s.modelAnswer.isNotEmpty)
                  IconButton(
                    tooltip: 'Copy answer',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    onPressed: () {
                      unawaited(
                        Clipboard.setData(ClipboardData(text: s.modelAnswer)),
                      );
                      showSnack(context, 'Model answer copied');
                    },
                  ),
                if (!generating)
                  TextButton(
                    onPressed: a.toggleModelAnswer,
                    child: Text(s.modelAnswerVisible ? 'Hide' : 'Show'),
                  ),
              ],
            ),
            if (s.modelAnswerVisible || generating) ...[
              const SizedBox(height: 6),
              SelectableText(
                s.modelAnswer.isEmpty ? '…' : s.modelAnswer,
                key: const Key('modelAnswerText'),
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Mode 2: next, retry, review and the refine chips.
class ModelAnswerActions extends StatelessWidget {
  const ModelAnswerActions({
    required this.state,
    required this.actions,
    super.key,
  });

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
        FilledButton.icon(
          key: const Key('nextButton'),
          icon: const Icon(Icons.skip_next),
          label: const Text('Next question'),
          onPressed: a.nextQuestion,
        ),
        if (s.question != null)
          FilledButton.tonalIcon(
            key: const Key('retryButton'),
            icon: const Icon(Icons.replay),
            label: const Text('Retry question'),
            onPressed: a.retry,
          ),
        OutlinedButton.icon(
          key: const Key('reviewSessionButton'),
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Review session'),
          onPressed: a.finishSessionReview,
        ),
        if (s.modelAnswer.trim().isNotEmpty)
          Wrap(
            key: const Key('refineBar'),
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final r in AnswerRefinement.values)
                ActionChip(
                  key: Key('refine_${r.name}'),
                  avatar: const Icon(Icons.tune, size: 16),
                  label: Text(r.label),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => a.refineModelAnswer(r),
                ),
            ],
          ),
      ],
    ),
  );
}

/// Mode 1: the "your turn" card, spoken or typed.
class AnswerInputCard extends StatelessWidget {
  const AnswerInputCard({
    required this.state,
    required this.actions,
    required this.answerController,
    super.key,
  });

  final SessionViewState state;
  final SessionActions actions;
  final TextEditingController answerController;

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = ModePalette.of(context, s.mode);
    if (s.usesMic) {
      final secs = s.turnElapsed.inSeconds;
      final live = [
        s.answerText,
        s.livePartial,
      ].where((t) => t.isNotEmpty).join(' ');
      return Card(
        key: const Key('yourTurnCard'),
        color: palette.primary,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              PulseIcon(
                icon: Icons.mic,
                active: true,
                color: palette.onPrimary,
                background: palette.onPrimary.withValues(alpha: 0.18),
              ),
              const SizedBox(height: 12),
              Text(
                s.mode == PracticeMode.model
                    ? 'Your turn. Say the answer aloud.'
                    : 'Your turn. Pause the video and answer.',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: palette.onPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: palette.onPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 8),
              LevelMeter(levelDb: s.levelDb, color: palette.onPrimary),
              if (live.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.onPrimary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    live,
                    key: const Key('liveAnswer'),
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: palette.onPrimary,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.tonal(
                key: const Key('doneButton'),
                onPressed: a.finishAnswer,
                child: const Text("I'm done"),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      key: const Key('yourTurnCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Your answer', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            TextField(
              key: const Key('answerField'),
              controller: answerController,
              minLines: 4,
              maxLines: 12,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Type your answer as you would say it',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => a.submitTypedAnswer(answerController.text),
              child: const Text('Submit answer'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mode 1: what the user said, with measured words, pace and fillers.
class AnswerCard extends StatelessWidget {
  const AnswerCard({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) {
    final last = s.attempts.isEmpty ? null : s.attempts.last.metrics;
    return Card(
      key: const Key('answerCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.person_outline, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.mode == PracticeMode.model
                        ? 'Your delivery'
                        : 'Your answer',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              s.answerText.isEmpty ? '…' : s.answerText,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(height: 1.4),
            ),
            if (last != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  Chip(
                    avatar: const Icon(Icons.notes, size: 16),
                    label: Text('${last.wordCount} words'),
                  ),
                  if (last.wordsPerMinute != null)
                    Chip(
                      avatar: const Icon(Icons.speed, size: 16),
                      label: Text('${last.wordsPerMinute} wpm'),
                    ),
                  Chip(
                    avatar: const Icon(Icons.graphic_eq, size: 16),
                    label: Text('${last.fillerCount} fillers'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
