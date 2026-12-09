import 'package:ai_interview/features/home/getting_started_card.dart';
import 'package:ai_interview/features/practice_setup/start_practice.dart';
import 'package:ai_interview/questions/question_packs.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Practise without a recording: pick a question from a role pack and the
/// session starts on it, in this tab's mode.
class QuestionPacksCard extends ConsumerWidget {
  const new({required this.mode, super.key});

  final PracticeMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeProfileProvider).value;
    if (profile == null) return const SizedBox.shrink();
    return Card(
      key: Key('questionPacks_${mode.name}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: const Icon(Icons.library_books_outlined),
        title: const Text('Question packs'),
        subtitle: Text(
          'No recording? Pick a question for '
          '${profile.targetRole.trim().isEmpty ? 'your role' : profile.targetRole.trim()}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _open(context, ref, profile.id, profile.targetRole),
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    int profileId,
    String targetRole,
  ) async {
    final question = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _PackSheet(packs: QuestionPack.forRole(targetRole)),
    );
    if (question == null || !context.mounted) return;
    final settings = await ref.read(settingsProvider.future);
    final jobs = ref.read(jobsProvider(profileId)).value ?? const [];
    final micAllowed = ref.read(micAllowedProvider).value ?? false;
    if (!context.mounted) return;
    await startPractice(
      context,
      ref,
      SessionConfig(
        profileId: profileId,
        jobId: jobs.firstOrNull?.id,
        mode: mode,
        input: micAllowed && settings.language.speechSupported
            ? InputKind.mic
            : InputKind.typed,
        questionCap: settings.questionCap,
        responseStyle: settings.responseStyle,
        customInstructions: settings.customInstructions,
        cvOnly: settings.cvOnly,
        silenceWindow: Duration(milliseconds: settings.silenceWindowMs),
        answerEndSilence: Duration(milliseconds: settings.answerEndSilenceMs),
        buildStoryBank: true,
        firstQuestion: question,
        language: settings.language,
      ),
      source: 'question_pack',
    );
  }
}

class _PackSheet extends StatelessWidget {
  const _PackSheet({required this.packs});

  final List<QuestionPack> packs;

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.7,
    maxChildSize: 0.95,
    builder: (context, scroll) => ListView(
      controller: scroll,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Pick a question',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        for (final (i, pack) in packs.indexed)
          ExpansionTile(
            key: Key('pack_${pack.id}'),
            initiallyExpanded: i == 0,
            title: Text(pack.title),
            subtitle: Text('${pack.questions.length} questions'),
            children: [
              for (final q in pack.questions)
                ListTile(
                  title: Text(q),
                  trailing: const Icon(Icons.play_arrow_rounded),
                  onTap: () => Navigator.pop(context, q),
                ),
            ],
          ),
      ],
    ),
  );
}
