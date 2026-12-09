import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/features/home/share_progress.dart';
import 'package:ai_interview/session/session_state.dart';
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

    final palette = ModePalette.of(context, PracticeMode.coach);
    const onHero = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.86);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      key: const Key('progressCard'),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        // Deep enough everywhere for white text (WCAG AA).
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF073B37), Color(0xFF0A5650), Color(0xFF0C655E)]
              : const [Color(0xFF094842), Color(0xFF0B6159), Color(0xFF0D7268)],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: palette.primary.withValues(alpha: 0.28),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      child: Stack(
        children: [
          // Soft light in the corner.
          Positioned(
            right: -40,
            top: -50,
            child: Container(
              width: 160,
              height: 160,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.05),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Your practice',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: onHero,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (p.readiness != null || p.streakDays > 0)
                      IconButton(
                        key: const Key('shareProgress'),
                        tooltip: 'Share progress',
                        color: onHero,
                        icon: const Icon(Icons.ios_share_rounded),
                        onPressed: () => showShareProgress(context, ref, p),
                      )
                    else
                      const SizedBox(height: 48),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _Stat(
                          keyName: 'practiceScore',
                          value: p.readiness == null ? '–' : '${p.readiness}',
                          label: 'Practice score',
                          icon: Icons.insights_rounded,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Stat(
                          keyName: 'streak',
                          value: '${p.streakDays}',
                          label: 'day streak',
                          icon: Icons.local_fire_department_rounded,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Stat(
                          keyName: 'dailyGoal',
                          value: '${p.answersToday}',
                          label: p.dailyGoalMet
                              ? 'goal met'
                              : 'of ${p.dailyGoal} today',
                          icon: p.dailyGoalMet
                              ? Icons.check_circle_rounded
                              : Icons.flag_rounded,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Text(
                    p.readiness == null
                        ? 'Get coach feedback on '
                              '${3 - p.scoredAnswers.clamp(0, 3)} more '
                              'question${3 - p.scoredAnswers.clamp(0, 3) == 1 ? '' : 's'} '
                              'to see your practice score.'
                        : "The coach's rating of your recent answers. It "
                              'tracks your practice and does not predict a '
                              'real interview.',
                    key: const Key('progressCaption'),
                    style: theme.textTheme.bodySmall?.copyWith(color: soft),
                  ),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  key: const Key('interviewDate'),
                  onPressed: pickDate,
                  style: TextButton.styleFrom(
                    foregroundColor: onHero,
                    backgroundColor: Colors.black.withValues(alpha: 0.16),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  icon: const Icon(Icons.event_rounded, size: 20),
                  label: Text(countdown),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const new({
    required this.keyName,
    required this.value,
    required this.label,
    required this.icon,
  });

  final String keyName;
  final String value;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.09),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: Colors.white.withValues(alpha: 0.9)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                key: Key(keyName),
                maxLines: 1,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                ),
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white.withValues(alpha: 0.86),
                letterSpacing: 0,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
