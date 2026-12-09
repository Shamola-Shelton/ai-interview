import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/live_session/widgets/status_widgets.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/turn_assigner.dart';
import 'package:flutter/material.dart';

/// Mode 2 full screen: only the status, the answer in large text and the
/// Next question button. [onExit] leaves full screen.
class FullScreenView extends StatefulWidget {
  const FullScreenView({
    required this.state,
    required this.actions,
    required this.onExit,
    super.key,
  });

  final SessionViewState state;
  final SessionActions actions;
  final VoidCallback onExit;

  @override
  State<FullScreenView> createState() => _FullScreenViewState();
}

class _FullScreenViewState extends State<FullScreenView> {
  double _teleprompterScale = 1;

  SessionViewState get s => widget.state;
  SessionActions get a => widget.actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ModePalette.of(context, s.mode);
    final hasModelAnswer =
        s.phase == SessionPhase.generatingModelAnswer ||
        s.phase == SessionPhase.modelAnswerReady ||
        s.modelAnswer.isNotEmpty;
    final baseFontSize = theme.textTheme.titleLarge?.fontSize ?? 22;
    return Scaffold(
      key: const Key('fullScreenView'),
      body: SafeArea(
        child: Column(
          children: [
            const RehearsalBanner(),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Expanded(child: StatusBar(state: s)),
                  // Narrow phones: the two size buttons go into one menu so
                  // the status keeps its room.
                  if (MediaQuery.sizeOf(context).width < 400)
                    PopupMenuButton<double>(
                      key: const Key('fontSizeMenu'),
                      tooltip: 'Text size',
                      icon: const Icon(Icons.format_size),
                      onSelected: (step) => setState(
                        () => _teleprompterScale = (_teleprompterScale + step)
                            .clamp(0.8, 1.5),
                      ),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: -0.1, child: Text('Smaller text')),
                        PopupMenuItem(value: 0.1, child: Text('Larger text')),
                      ],
                    )
                  else ...[
                    IconButton(
                      key: const Key('fontSmallerButton'),
                      tooltip: 'Smaller text',
                      icon: const Icon(Icons.text_decrease),
                      onPressed: _teleprompterScale <= 0.85
                          ? null
                          : () => setState(
                              () => _teleprompterScale =
                                  (_teleprompterScale - 0.1).clamp(0.8, 1.5),
                            ),
                    ),
                    IconButton(
                      key: const Key('fontLargerButton'),
                      tooltip: 'Larger text',
                      icon: const Icon(Icons.text_increase),
                      onPressed: _teleprompterScale >= 1.45
                          ? null
                          : () => setState(
                              () => _teleprompterScale =
                                  (_teleprompterScale + 0.1).clamp(0.8, 1.5),
                            ),
                    ),
                  ],
                  IconButton(
                    key: const Key('exitFullScreenButton'),
                    tooltip: 'Exit full screen',
                    icon: const Icon(Icons.fullscreen_exit),
                    onPressed: () => widget.onExit(),
                  ),
                ],
              ),
            ),
            if (s.notice != null)
              InfoStrip(
                icon: Icons.info_outline,
                text: s.notice!,
                color: scheme.secondaryContainer,
                onClose: a.dismissNotice,
              ),
            if (s.error != null)
              InfoStrip(
                key: const Key('error'),
                icon: Icons.error_outline,
                text: s.error!,
                color: scheme.errorContainer,
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: hasModelAnswer
                    ? Card(
                        key: const Key('modelAnswerCard'),
                        margin: EdgeInsets.zero,
                        color: palette.container.withValues(alpha: 0.4),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                          side: BorderSide(
                            color: palette.border.withValues(alpha: 0.6),
                          ),
                        ),
                        child: SizedBox.expand(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(22),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (s.question != null) ...[
                                  Text(
                                    s.question!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                SelectableText(
                                  s.modelAnswer.isEmpty ? '…' : s.modelAnswer,
                                  key: const Key('modelAnswerText'),
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontSize: baseFontSize * _teleprompterScale,
                                    height: 1.55,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PulseIcon(
                                icon: s.usesMic
                                    ? Icons.hearing
                                    : Icons.keyboard_outlined,
                                active: s.usesMic,
                                color: scheme.primary,
                                background: scheme.primaryContainer,
                              ),
                              const SizedBox(height: 16),
                              if (s.livePartial.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: Text(
                                    s.livePartial,
                                    key: const Key('hearingText'),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      height: 1.4,
                                    ),
                                  ),
                                )
                              else if (s.lines
                                  .where(
                                    (l) => l.speaker == Speaker.interviewer,
                                  )
                                  .isNotEmpty) ...[
                                Text(
                                  s.usesMic
                                      ? 'Listening for the next question…'
                                      : 'Waiting for a question…',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                  ),
                                  child: Text(
                                    '"${s.lines.where((l) => l.speaker == Speaker.interviewer).last.text}"',
                                    textAlign: TextAlign.center,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      color: scheme.onSurface,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                ),
                              ] else
                                Text(
                                  s.usesMic
                                      ? 'Listening for the next question…'
                                      : 'Waiting for a question…',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              if (s.usesMic && !s.capReached) ...[
                                const SizedBox(height: 20),
                                FilledButton.tonalIcon(
                                  key: const Key('treatAsQuestion'),
                                  icon: const Icon(Icons.help_outline),
                                  label: const Text('Treat as question'),
                                  onPressed: a.treatAsQuestion,
                                ),
                                const SizedBox(height: 8),
                                TextButton.icon(
                                  key: const Key('restartMicFullScreen'),
                                  icon: const Icon(Icons.restart_alt),
                                  label: const Text(
                                    'Not transcribing? Restart mic',
                                  ),
                                  onPressed: a.restartListening,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  if (s.canRetryLlm) ...[
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 56),
                      ),
                      onPressed: a.retryLlm,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('nextButton'),
                      icon: const Icon(Icons.skip_next),
                      label: const Text('Next question'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: a.nextQuestion,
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
