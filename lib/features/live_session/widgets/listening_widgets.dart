import 'dart:async';

import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/turn_assigner.dart';
import 'package:flutter/material.dart';

/// Mode 2: the answer-length chips.
class ResponseStyleBar extends StatelessWidget {
  const ResponseStyleBar({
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
    final palette = ModePalette.of(context, s.mode);
    return SingleChildScrollView(
      key: const Key('responseStyleBar'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          for (final style in ResponseStyle.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: Key('style_${style.name}'),
                label: Text(style.label),
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                selected: s.responseStyle == style,
                selectedColor: palette.container,
                // Explicit, so the label stays readable on the mode colour
                // in every theme, high contrast included.
                labelStyle: TextStyle(
                  color: s.responseStyle == style
                      ? palette.onContainer
                      : Theme.of(context).colorScheme.onSurface,
                ),
                checkmarkColor: palette.onContainer,
                onSelected: (_) => a.setResponseStyle(style),
              ),
            ),
        ],
      ),
    );
  }
}

/// The words being heard right now.
class HearingCard extends StatelessWidget {
  const HearingCard({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) => Card(
    key: const Key('hearingCard'),
    child: ListTile(
      leading: const Icon(Icons.hearing),
      title: Text(s.livePartial, key: const Key('hearingText')),
      subtitle: const Text('Hearing…'),
    ),
  );
}

/// What to do while the app is listening.
class ListeningHelp extends StatelessWidget {
  const ListeningHelp({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                s.usesMic ? Icons.spatial_audio_off : Icons.keyboard_outlined,
                size: 20,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.usesMic
                        ? 'Play the interview. When a question is detected you '
                              'will hear a chime. Missed one? Tap "That\'s a '
                              'question" or type it below.'
                        : 'Type an interview question below to practise.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  if (s.usesMic)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const Key('restartMic'),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                        ),
                        icon: const Icon(Icons.restart_alt, size: 18),
                        label: const Text('Not transcribing? Restart mic'),
                        onPressed: a.restartListening,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The last lines of the conversation, each markable as a question.
class Transcript extends StatelessWidget {
  const Transcript({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  SessionViewState get s => state;
  SessionActions get a => actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text('Transcript', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        for (final line in s.lines.reversed.take(12))
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: line.speaker == Speaker.user
                  ? scheme.primaryContainer.withValues(alpha: 0.35)
                  : scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 2,
              ),
              leading: Icon(
                line.speaker == Speaker.user
                    ? Icons.person_outline
                    : Icons.record_voice_over_outlined,
                size: 20,
                color: line.speaker == Speaker.user
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              title: Text(line.text),
              trailing: line.speaker == Speaker.interviewer && !s.capReached
                  ? IconButton(
                      tooltip: 'Treat this as a question',
                      icon: const Icon(Icons.help_outline),
                      onPressed: () => a.treatAsQuestion(line.text),
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}

/// The bar at the bottom: "Treat as question" and a field to type one.
class QuestionBar extends StatefulWidget {
  const QuestionBar({required this.state, required this.actions, super.key});

  final SessionViewState state;
  final SessionActions actions;

  @override
  State<QuestionBar> createState() => _QuestionBarState();
}

class _QuestionBarState extends State<QuestionBar> {
  final _input = TextEditingController();

  SessionViewState get s => widget.state;
  SessionActions get a => widget.actions;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        children: [
          if (s.usesMic) ...[
            Flexible(
              flex: 5,
              child: FilledButton.tonal(
                key: const Key('treatAsQuestion'),
                onPressed: a.treatAsQuestion,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                ),
                child: const Text(
                  "That's a question",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            flex: 6,
            child: TextField(
              key: const Key('questionField'),
              controller: _input,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: _send,
              decoration: InputDecoration(
                hintText: 'Type a question',
                isDense: true,
                suffixIcon: IconButton(
                  tooltip: 'Ask',
                  icon: const Icon(Icons.send),
                  onPressed: () => _send(_input.text),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  void _send(String text) {
    if (text.trim().isEmpty) return;
    unawaited(a.submitTypedQuestion(text));
    _input.clear();
  }
}
