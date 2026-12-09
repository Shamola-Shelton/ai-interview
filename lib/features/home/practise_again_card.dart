import 'package:ai_interview/features/home/getting_started_card.dart';
import 'package:ai_interview/features/practice_setup/start_practice.dart';
import 'package:ai_interview/progress/practice_progress.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What to practise next, from the coach's recent scores: the weakest skill
/// with one tip, and the lowest-scoring questions, each one tap from a new
/// Mode 1 attempt.
class PractiseAgainCard extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(practiceProgressProvider);
    final settings = ref.watch(settingsProvider).value;
    final profileId = ref.watch(activeProfileIdProvider);
    final skill = p.weakestSkill;
    if (settings == null ||
        profileId == null ||
        (skill == null && p.retryQuestions.isEmpty)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final jobs = ref.watch(jobsProvider(profileId)).value ?? const [];
    final micAllowed = ref.watch(micAllowedProvider).value ?? false;

    Future<void> retry(String question) => startPractice(
      context,
      ref,
      SessionConfig(
        profileId: profileId,
        jobId: jobs.firstOrNull?.id,
        mode: PracticeMode.coach,
        input: micAllowed ? InputKind.mic : InputKind.typed,
        questionCap: settings.questionCap,
        responseStyle: settings.responseStyle,
        customInstructions: settings.customInstructions,
        cvOnly: settings.cvOnly,
        silenceWindow: Duration(milliseconds: settings.silenceWindowMs),
        answerEndSilence: Duration(milliseconds: settings.answerEndSilenceMs),
        firstQuestion: question,
        language: settings.language,
      ),
      source: 'practise_again',
    );

    return Card(
      key: const Key('practiseAgainCard'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Practise next', style: theme.textTheme.titleMedium),
            if (skill != null) ...[
              const SizedBox(height: 8),
              Text(
                'Work on ${skill.label.toLowerCase()}',
                key: const Key('weakestSkill'),
                style: theme.textTheme.titleSmall,
              ),
              Text(
                PracticeProgress.tipFor(skill),
                style: theme.textTheme.bodySmall,
              ),
            ],
            for (final q in p.retryQuestions)
              ListTile(
                key: Key('retry_${q.question}'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  q.question,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text('Last score ${q.score.toStringAsFixed(0)}/10'),
                trailing: const Icon(Icons.replay),
                onTap: () => retry(q.question),
              ),
          ],
        ),
      ),
    );
  }
}
