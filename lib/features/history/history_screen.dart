import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  static String formatDate(DateTime d) {
    final l = d.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(l.year, l.month, l.day);
    String two(int v) => v.toString().padLeft(2, '0');
    final time = '${two(l.hour)}:${two(l.minute)}';
    if (day == today) return 'Today, $time';
    if (day == today.subtract(const Duration(days: 1))) {
      return 'Yesterday, $time';
    }
    return '${l.year}-${two(l.month)}-${two(l.day)} $time';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: const HistoryBody(),
    );
  }
}

/// Embeddable history body shared between [HistoryScreen] and Home Tab 3.
class HistoryBody extends ConsumerWidget {
  const HistoryBody({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    if (profileId == null) {
      return const EmptyState(
        icon: Icons.person_off_outlined,
        message: 'Select a profile first.',
      );
    }
    final jobs = ref.watch(jobsProvider(profileId)).value ?? const [];
    final jobTitles = {for (final j in jobs) j.id: j.title};
    return AsyncView(
      value: ref.watch(sessionsProvider(profileId)),
      builder: (sessions) {
        if (sessions.isEmpty) {
          return const EmptyState(
            icon: Icons.history,
            message: 'No practice sessions yet.',
          );
        }
        final coachCount = sessions.where((s) => s.mode == 'coach').length;
        final modelCount = sessions.length - coachCount;
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          itemCount: sessions.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return _SummaryStrip(
                total: sessions.length,
                coachCount: coachCount,
                modelCount: modelCount,
              );
            }
            final s = sessions[index - 1];
            return _SessionCard(
              session: s,
              jobTitle: s.jobDescriptionId == null
                  ? null
                  : jobTitles[s.jobDescriptionId],
              onDelete: () => ref.read(databaseProvider).deleteSession(s.id),
            );
          },
        );
      },
    );
  }
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({
    required this.total,
    required this.coachCount,
    required this.modelCount,
  });

  final int total;
  final int coachCount;
  final int modelCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final coachPalette = ModePalette.of(context, PracticeMode.coach);
    final modelPalette = ModePalette.of(context, PracticeMode.model);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          Expanded(
            child: _StatBox(
              label: 'Sessions',
              value: '$total',
              bg: scheme.surfaceContainerLow,
              fg: scheme.onSurface,
              border: scheme.outlineVariant,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _StatBox(
              label: 'Coach',
              value: '$coachCount',
              bg: coachPalette.container.withValues(alpha: 0.5),
              fg: coachPalette.onContainer,
              border: coachPalette.border.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _StatBox(
              label: 'Model',
              value: '$modelCount',
              bg: modelPalette.container.withValues(alpha: 0.5),
              fg: modelPalette.onContainer,
              border: modelPalette.border.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({
    required this.label,
    required this.value,
    required this.bg,
    required this.fg,
    required this.border,
  });

  final String label;
  final String value;
  final Color bg;
  final Color fg;
  final Color border;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              color: fg,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: fg.withValues(alpha: 0.85),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.jobTitle,
    required this.onDelete,
  });

  final PracticeSession session;
  final String? jobTitle;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isCoach = session.mode == 'coach';
    final mode = isCoach ? PracticeMode.coach : PracticeMode.model;
    final palette = ModePalette.of(context, mode);
    final isMic = session.input == 'mic';

    return Dismissible(
      key: ValueKey(session.id),
      direction: DismissDirection.endToStart,
      background: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(18),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
      ),
      confirmDismiss: (_) => confirm(
        context,
        title: 'Delete session?',
        message: 'Deletes its questions, transcript and attempts.',
      ),
      onDismissed: (_) => onDelete(),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(Routes.sessionDetail(session.id)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: palette.container,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    isCoach
                        ? Icons.record_voice_over_outlined
                        : Icons.auto_awesome_outlined,
                    color: palette.onContainer,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: palette.container,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              isCoach ? 'Coach' : 'Model Answers',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: palette.onContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            HistoryScreen.formatDate(session.startedAt),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _MetaChip(
                            icon: isMic
                                ? Icons.mic_none_rounded
                                : Icons.keyboard_outlined,
                            label: isMic ? 'Mic' : 'Typed',
                          ),
                          if (jobTitle != null && jobTitle!.isNotEmpty)
                            _MetaChip(
                              icon: Icons.work_outline,
                              label: jobTitle!,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: scheme.onSurfaceVariant),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
