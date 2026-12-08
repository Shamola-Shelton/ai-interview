import 'dart:async';

import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Shows extracted text so the user can check and edit it before use.
class DocumentEditScreen extends ConsumerStatefulWidget {
  const new({required this.documentId, super.key});

  final int documentId;

  @override
  ConsumerState<DocumentEditScreen> createState() => _DocumentEditScreenState();
}

class _DocumentEditScreenState extends ConsumerState<DocumentEditScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _kind = 'cv';
  Document? _doc;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final d = await ref.read(databaseProvider).getDocument(widget.documentId);
    if (!mounted || d == null) return;
    setState(() {
      _doc = d;
      _title.text = d.title;
      _body.text = d.body;
      _kind = d.kind;
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final firstText =
        _kind == 'cv' &&
        (_doc?.body.trim().isEmpty ?? false) &&
        _body.text.trim().isNotEmpty;
    await ref
        .read(databaseProvider)
        .updateDocument(
          widget.documentId,
          title: _title.text.trim().isEmpty ? 'Untitled' : _title.text.trim(),
          kind: _kind,
          body: _body.text,
        );
    if (firstText) {
      ref.read(telemetryProvider).event(Events.cvAdded, {'via': 'paste'});
    }
    if (!mounted) return;
    setState(() => _dirty = false);
    showSnack(context, 'Saved');
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: 'Delete document?',
      message: 'The extracted text will be removed from this phone.',
    );
    if (!ok) return;
    await ref.read(databaseProvider).deleteDocument(widget.documentId);
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final doc = _doc;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _save();
        if (context.mounted) context.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Document'),
          actions: [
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
        body: doc == null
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
                        labelText: 'Title',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'cv', label: Text('CV')),
                        ButtonSegment(
                          value: 'prep',
                          label: Text('Preparation notes'),
                        ),
                      ],
                      selected: {_kind},
                      onSelectionChanged: (s) => setState(() {
                        _kind = s.first;
                        _dirty = true;
                      }),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      doc.sourceFormat == 'pasted'
                          ? 'Paste or type the text below.'
                          : 'Extracted from ${doc.sourceFormat.toUpperCase()} '
                                'on this phone. Check it and fix anything '
                                'that came out wrong.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: TextField(
                        controller: _body,
                        onChanged: (_) => setState(() => _dirty = true),
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        keyboardType: TextInputType.multiline,
                        decoration: const InputDecoration(
                          border: OutlineInputBorder(),
                          alignLabelWithHint: true,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${_body.text.length} characters · '
                      '~${estimateTokens(_body.text)} tokens',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
