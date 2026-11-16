import 'dart:async';

import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class JobDescriptionScreen extends ConsumerStatefulWidget {
  const new({required this.jobId, super.key});

  final int jobId;

  @override
  ConsumerState<JobDescriptionScreen> createState() =>
      _JobDescriptionScreenState();
}

class _JobDescriptionScreenState extends ConsumerState<JobDescriptionScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  bool _loaded = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final j = await ref.read(databaseProvider).getJob(widget.jobId);
    if (!mounted || j == null) return;
    setState(() {
      _title.text = j.title;
      _body.text = j.body;
      _loaded = true;
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await ref
        .read(databaseProvider)
        .updateJob(
          widget.jobId,
          title: _title.text.trim().isEmpty
              ? 'Job description'
              : _title.text.trim(),
          body: _body.text,
        );
    if (!mounted) return;
    setState(() => _dirty = false);
    showSnack(context, 'Saved');
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: 'Delete job description?',
      message: 'Past sessions keep their questions and answers.',
    );
    if (!ok) return;
    await ref.read(databaseProvider).deleteJob(widget.jobId);
    if (mounted) context.pop();
  }

  Future<void> _showSavedAnswers() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scroll) =>
          SavedAnswersList(jobId: widget.jobId, controller: scroll),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const budget = ContextBudget();
    final tokens = estimateTokens(_body.text);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _save();
        if (context.mounted) context.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Job description'),
          actions: [
            IconButton(
              key: const Key('savedAnswersButton'),
              tooltip: 'Saved answers',
              icon: const Icon(Icons.bookmarks_outlined),
              onPressed: _showSavedAnswers,
            ),
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            ),
            IconButton(
              tooltip: 'Save',
              icon: const Icon(Icons.check),
              onPressed: _dirty ? _save : null,
            ),
          ],
        ),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _title,
                      onChanged: (_) => setState(() => _dirty = true),
                      decoration: const InputDecoration(
                        labelText: 'Title (e.g. company and role)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: TextField(
                        controller: _body,
                        onChanged: (_) => setState(() => _dirty = true),
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        decoration: const InputDecoration(
                          hintText: 'Paste the job description here',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '~$tokens tokens'
                      '${tokens > budget.maxJobTokens ? ' · only the first ~${budget.maxJobTokens} tokens are sent' : ''}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Model answers saved for one job: a cheat sheet to review before the
/// real interview.
class SavedAnswersList extends ConsumerWidget {
  const SavedAnswersList({required this.jobId, this.controller, super.key});

  final int jobId;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.watch(databaseProvider);
    final theme = Theme.of(context);
    return StreamBuilder<List<SavedAnswer>>(
      stream: db.watchSavedAnswers(jobId),
      builder: (context, snap) {
        final items = snap.data;
        if (items == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (items.isEmpty) {
          return const EmptyState(
            icon: Icons.bookmark_outline,
            message:
                'No saved answers yet. In model-answer mode, tap the bookmark '
                'on an answer you like to keep it here.',
          );
        }
        return ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: [
            Text(
              'Saved answers (${items.length})',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final item in items)
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.question,
                              style: theme.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 6),
                            SelectableText(
                              item.answer,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => db.deleteSavedAnswer(item.id),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
