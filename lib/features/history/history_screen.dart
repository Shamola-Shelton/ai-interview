import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class HistoryScreen extends ConsumerWidget {
  const new({super.key});

  static String formatDate(DateTime d) {
    final l = d.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('History')),
      body: profileId == null
          ? const EmptyState(
              icon: Icons.person_off_outlined,
              message: 'Select a profile first.',
            )
          : AsyncView(
              value: ref.watch(sessionsProvider(profileId)),
              builder: (sessions) => sessions.isEmpty
                  ? const EmptyState(
                      icon: Icons.history,
                      message: 'No sessions yet.',
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      itemCount: sessions.length,
                      itemBuilder: (context, i) {
                        final s = sessions[i];
                        final scheme = Theme.of(context).colorScheme;
                        final isCoach = s.mode == 'coach';
                        return Dismissible(
                          key: ValueKey(s.id),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 24),
                            child: Icon(
                              Icons.delete_outline,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                          confirmDismiss: (_) => confirm(
                            context,
                            title: 'Delete session?',
                            message: 'Deletes its questions, transcript and attempts.',
                          ),
                          onDismissed: (_) =>
                              ref.read(databaseProvider).deleteSession(s.id),
                          child: Card(
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              leading: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: isCoach
                                      ? scheme.primaryContainer
                                      : scheme.tertiaryContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  isCoach
                                      ? Icons.school_outlined
                                      : Icons.auto_awesome_outlined,
                                  color: isCoach
                                      ? scheme.onPrimaryContainer
                                      : scheme.onTertiaryContainer,
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                isCoach
                                    ? 'Answer, then coach'
                                    : 'Question, then model answer',
                                style: Theme.of(context).textTheme.titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '${formatDate(s.startedAt)} · '
                                  '${s.input == 'mic' ? 'mic' : 'typed'} · '
                                  '${s.llmCalls} LLM calls',
                                ),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () =>
                                  context.push(Routes.sessionDetail(s.id)),
                            ),
                          ),
                        );
                      },
                    ),
            ),
    );
  }
}
