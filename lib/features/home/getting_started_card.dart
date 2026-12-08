import 'dart:async';

import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/audio/mic_permission.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Whether the microphone is already allowed (read without a prompt).
final micAllowedProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.watch(micPermissionCheckProvider)(),
);

/// The first things a new user should do, in order, with progress: add a CV,
/// add the job, allow the microphone, then practise. Steps tick off by
/// themselves when the user actually does them, and the card disappears once
/// the essentials are done or the user hides it.
class GettingStartedCard extends ConsumerWidget {
  const new({super.key});

  /// The step ids, in order.
  static const cv = 'cv';
  static const job = 'job';
  static const mic = 'mic';
  static const practice = 'practice';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider).value;
    if (settings == null || settings.guideDismissed) {
      return const SizedBox.shrink();
    }
    final profile = ref.watch(activeProfileProvider).value;
    final docs = profile == null
        ? const <Document>[]
        : ref.watch(documentsProvider(profile.id)).value ?? const <Document>[];
    final jobs = profile == null
        ? const <JobDescription>[]
        : ref.watch(jobsProvider(profile.id)).value ??
              const <JobDescription>[];
    final sessions = profile == null
        ? const <PracticeSession>[]
        : ref.watch(sessionsProvider(profile.id)).value ??
              const <PracticeSession>[];
    final micAllowed = ref.watch(micAllowedProvider).value ?? false;

    final done = {
      cv: docs.any((d) => d.kind == 'cv'),
      job: jobs.isNotEmpty,
      mic: micAllowed,
      practice: sessions.isNotEmpty,
    };
    // The microphone is optional (questions can be typed), so the card is
    // finished without it.
    if (done[cv]! && done[job]! && done[practice]!) {
      return const SizedBox.shrink();
    }
    final current = [cv, job, mic, practice].firstWhere((id) => !done[id]!);

    void go(String path) => unawaited(context.push<void>(path));

    final steps = [
      _Step(
        id: cv,
        icon: Icons.description_outlined,
        title: 'Add your CV',
        hint:
            'So answers are about you. Paste it or import a file. Without '
            'one, answers stay general.',
        action: 'Add CV',
        onTap: () => go(
          profile == null ? Routes.profiles : Routes.profile(profile.id),
        ),
      ),
      _Step(
        id: job,
        icon: Icons.work_outline,
        title: 'Add the job you want',
        hint: 'Paste the job description so answers fit the role.',
        action: 'Add job',
        onTap: () => go(profile == null ? Routes.profiles : Routes.jobs),
      ),
      _Step(
        id: mic,
        icon: Icons.mic_none_rounded,
        title: 'Allow the microphone',
        hint:
            'So the app can hear the questions. Audio stays on your phone. '
            'Skip this to type the questions instead.',
        action: 'Allow',
        onTap: () async {
          await ref.read(micPermissionRequestProvider)();
          ref.invalidate(micAllowedProvider);
        },
      ),
      _Step(
        id: practice,
        icon: Icons.play_circle_outline,
        title: 'Try your first practice',
        hint:
            'Start with model answers: you get a question and a strong answer '
            'to say out loud.',
        action: 'Start',
        onTap: () => go(Routes.practiceSetup(PracticeMode.model)),
      ),
    ];

    final doneCount = done.values.where((d) => d).length;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      key: const Key('gettingStarted'),
      color: scheme.primaryContainer.withValues(alpha: 0.45),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Get started',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '$doneCount of ${steps.length}',
                  key: const Key('guideProgress'),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                IconButton(
                  key: const Key('dismissGuide'),
                  tooltip: 'Hide this checklist',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () {
                    ref
                        .read(telemetryProvider)
                        .event(Events.guideHidden, {'steps_done': doneCount});
                    unawaited(
                      ref
                          .read(settingsProvider.notifier)
                          .edit((s) => s.copyWith(guideDismissed: true)),
                    );
                  },
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8, top: 2, bottom: 10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: doneCount / steps.length,
                  minHeight: 6,
                  backgroundColor: scheme.surface,
                ),
              ),
            ),
            for (final step in steps)
              _StepRow(
                step: step,
                done: done[step.id]!,
                current: step.id == current,
              ),
          ],
        ),
      ),
    );
  }
}

class _Step {
  const _Step({
    required this.id,
    required this.icon,
    required this.title,
    required this.hint,
    required this.action,
    required this.onTap,
  });

  final String id;
  final IconData icon;
  final String title;
  final String hint;
  final String action;
  final VoidCallback onTap;
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.done,
    required this.current,
  });

  final _Step step;
  final bool done;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      key: Key('step_${step.id}'),
      padding: const EdgeInsets.only(right: 8, bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              done ? Icons.check_circle_rounded : step.icon,
              size: 22,
              color: done
                  ? scheme.primary
                  : current
                  ? scheme.onSurface
                  : scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    decoration: done ? TextDecoration.lineThrough : null,
                    color: done ? scheme.onSurfaceVariant : null,
                    fontWeight: current ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
                if (current) ...[
                  const SizedBox(height: 2),
                  Text(
                    step.hint,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    key: Key('stepAction_${step.id}'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                    ),
                    onPressed: step.onTap,
                    child: Text(step.action),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
