import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/documents/document_importer.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const new({required this.profileId, super.key});

  final int profileId;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _name = TextEditingController();
  final _role = TextEditingController();
  bool _loaded = false;
  bool _importing = false;

  @override
  void dispose() {
    _name.dispose();
    _role.dispose();
    super.dispose();
  }

  AppDatabase get _db => ref.read(databaseProvider);

  Future<void> _saveFields() => _db.updateProfile(
    widget.profileId,
    name: _name.text.trim().isEmpty ? null : _name.text.trim(),
    targetRole: _role.text.trim(),
  );

  Future<void> _import(String kind) async {
    setState(() => _importing = true);
    try {
      final imported = await const DocumentImporter().pickAndExtract();
      if (imported == null) return;
      final id = await _db.addDocument(
        profileId: widget.profileId,
        title: imported.title,
        kind: kind,
        sourceFormat: imported.format,
        body: imported.text,
      );
      if (kind == 'cv' && imported.text.trim().isNotEmpty) {
        ref.read(telemetryProvider).event(Events.cvAdded, {'via': 'import'});
      }
      if (mounted) {
        showSnack(context, 'Text extracted. Check and edit it before use.');
        await context.push(Routes.document(id));
      }
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
    } on Object catch (e) {
      if (mounted) showSnack(context, 'Could not read the file: $e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _paste(String kind) async {
    final id = await _db.addDocument(
      profileId: widget.profileId,
      title: kind == 'cv' ? 'CV' : 'Notes',
      kind: kind,
      sourceFormat: 'pasted',
      body: '',
    );
    if (mounted) await context.push(Routes.document(id));
  }

  Future<void> _addDocument() async {
    final choice = await showModalBottomSheet<(String, bool)>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Import CV (PDF, DOCX, TXT)'),
              onTap: () => Navigator.pop(context, ('cv', true)),
            ),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Import preparation notes'),
              onTap: () => Navigator.pop(context, ('prep', true)),
            ),
            ListTile(
              leading: const Icon(Icons.content_paste),
              title: const Text('Paste CV text'),
              onTap: () => Navigator.pop(context, ('cv', false)),
            ),
            ListTile(
              leading: const Icon(Icons.content_paste),
              title: const Text('Paste notes'),
              onTap: () => Navigator.pop(context, ('prep', false)),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    final (kind, import) = choice;
    await (import ? _import(kind) : _paste(kind));
  }

  Future<void> _delete(Profile profile) async {
    final ok = await confirm(
      context,
      title: 'Delete ${profile.name}?',
      message:
          'This permanently deletes the profile and all of its documents, job '
          'descriptions, sessions, transcripts and attempts.',
    );
    if (!ok) return;
    await _db.deleteProfile(profile.id);
    final settings = ref.read(settingsProvider.notifier);
    if (ref.read(activeProfileIdProvider) == profile.id) {
      await settings.edit((s) => s.copyWith(clearActiveProfile: true));
    }
    if (mounted) {
      showSnack(context, 'Profile and all related data deleted');
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(
      profilesProvider.select(
        (v) => v.whenData(
          (list) => list.where((p) => p.id == widget.profileId).firstOrNull,
        ),
      ),
    );
    final docs = ref.watch(documentsProvider(widget.profileId));
    return AsyncView(
      value: profile,
      builder: (p) {
        if (p == null) {
          return const Scaffold(body: Center(child: Text('Profile deleted')));
        }
        if (!_loaded) {
          _name.text = p.name;
          _role.text = p.targetRole;
          _loaded = true;
        }
        return Scaffold(
          appBar: AppBar(
            title: const Text('Profile'),
            actions: [
              IconButton(
                tooltip: 'Delete profile and all data',
                icon: const Icon(Icons.delete_forever_outlined),
                onPressed: () => _delete(p),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _importing ? null : _addDocument,
            icon: _importing
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.note_add_outlined),
            label: const Text('Add document'),
          ),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Focus(
                  onFocusChange: (f) => f ? null : _saveFields(),
                  child: TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Focus(
                  onFocusChange: (f) => f ? null : _saveFields(),
                  child: TextField(
                    controller: _role,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Target role',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ),
              const SectionHeader('Documents'),
              AsyncView(
                value: docs,
                builder: (list) {
                  if (list.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        'Add your CV and any preparation notes. Text is '
                        'extracted on this phone; you can review and edit it.',
                      ),
                    );
                  }
                  final tokens = list.fold(
                    0,
                    (s, d) => s + estimateTokens(d.body),
                  );
                  const budget = ContextBudget();
                  return Column(
                    children: [
                      for (final d in list)
                        ListTile(
                          leading: Icon(
                            d.kind == 'cv'
                                ? Icons.description_outlined
                                : Icons.sticky_note_2_outlined,
                          ),
                          title: Text(d.title),
                          subtitle: Text(
                            '${d.kind == 'cv' ? 'CV' : 'Notes'} · '
                            '${d.sourceFormat.toUpperCase()} · '
                            '~${estimateTokens(d.body)} tokens',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push(Routes.document(d.id)),
                        ),
                      if (tokens > budget.maxTokens - budget.maxJobTokens)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'Your documents are longer than the context '
                            'budget. Sessions will send the sections most '
                            'relevant to the job description.',
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
