import 'package:ai_interview/features/home/share_progress.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Home-screen progress: practice score, streak, today's goal and a
/// countdown to the real interview. The score is the coach's own rating of
/// recent answers, shown as a practice score, never a prediction.
class ProgressCard extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(practiceProgressProvider);
    final settings = ref.watch(settingsProvider).value;
    if (settings == null) return const SizedBox.shrink();
    final theme = Theme.of(context);

    Future<void> pickDate() async {
      final now = ref.read(clockProvider)();
      final today = DateTime(now.year, now.month, now.day);
      final picked = await showDatePicker(
        context: context,
        initialDate:
            settings.interviewDate ?? today.add(const Duration(days: 7)),
        firstDate: today,
        lastDate: today.add(const Duration(days: 365)),
        helpText: 'Interview date',
      );
      if (picked == null) return;
      await ref
          .read(settingsProvider.notifier)
          .edit((s) => s.copyWith(interviewDate: picked));
    }

    final days = p.daysToInterview;
    final countdown = switch (days) {
      null => 'Set interview date',
      < 0 => 'Interview passed. Change date',
      0 => 'Interview is today',
      1 => '1 day to your interview',
      _ => '$days days to your interview',
    };

    return Card(
      key: const Key('progressCard'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: _Stat(
                    keyName: 'practiceScore',
                    value: p.readiness == null ? '–' : '${p.readiness}',
                    label: 'Practice score',
                  ),
                ),
                Expanded(
                  child: _Stat(
                    keyName: 'streak',
                    value: '${p.streakDays}',
                    label: 'day streak',
                  ),
                ),
                Expanded(
                  child: _Stat(
                    keyName: 'dailyGoal',
                    value: '${p.answersToday}/${p.dailyGoal}',
                    label: p.dailyGoalMet ? 'goal met' : 'answers today',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              p.readiness == null
                  ? 'Get coach feedback on ${3 - p.scoredAnswers.clamp(0, 3)} '
                        'more question${3 - p.scoredAnswers.clamp(0, 3) == 1 ? '' : 's'} '
                        'to see your practice score.'
                  : "The coach's rating of your recent answers. It tracks "
                        'your practice and does not predict a real interview.',
              key: const Key('progressCaption'),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    key: const Key('interviewDate'),
                    onPressed: pickDate,
                    icon: const Icon(Icons.event_outlined),
                    label: Text(countdown),
                  ),
                ),
                if (p.readiness != null || p.streakDays > 0)
                  IconButton(
                    key: const Key('shareProgress'),
                    tooltip: 'Share progress',
                    icon: const Icon(Icons.ios_share),
                    onPressed: () => showShareProgress(context, ref, p),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const new({required this.keyName, required this.value, required this.label});

  final String keyName;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Column(
        children: [
          Text(value, key: Key(keyName), style: theme.textTheme.headlineMedium),
          Text(
            label,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
