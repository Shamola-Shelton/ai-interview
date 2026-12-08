import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/documents/document_importer.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class JobsScreen extends ConsumerWidget {
  const new({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref, int profileId) async {
    final importFile = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.content_paste),
              title: const Text('Paste job description'),
              onTap: () => Navigator.pop(context, false),
            ),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Import PDF, DOCX or TXT'),
              onTap: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ),
    );
    if (importFile == null) return;
    final db = ref.read(databaseProvider);
    var title = 'Job description';
    var body = '';
    if (importFile) {
      try {
        final imported = await const DocumentImporter().pickAndExtract();
        if (imported == null) return;
        title = imported.title;
        body = imported.text;
      } on FormatException catch (e) {
        if (context.mounted) showSnack(context, e.message);
        return;
      } on Object catch (e) {
        if (context.mounted) showSnack(context, 'Could not read the file: $e');
        return;
      }
    }
    final id = await db.addJob(profileId: profileId, title: title, body: body);
    if (body.trim().isNotEmpty) {
      ref.read(telemetryProvider).event(Events.jobAdded);
    }
    if (context.mounted) await context.push(Routes.job(id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileId = ref.watch(activeProfileIdProvider);
    if (profileId == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Job descriptions')),
        body: const EmptyState(
          icon: Icons.person_off_outlined,
          message: 'Select a profile first.',
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Job descriptions')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context, ref, profileId),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: AsyncView(
        value: ref.watch(jobsProvider(profileId)),
        builder: (jobs) => jobs.isEmpty
            ? const EmptyState(
                icon: Icons.work_outline,
                message:
                    'Add the job description you are preparing for. Answers '
                    'and feedback are tailored to it.',
              )
            : ListView(
                children: [
                  for (final j in jobs)
                    ListTile(
                      leading: const Icon(Icons.work_outline),
                      title: Text(j.title),
                      subtitle: Text(
                        j.body.replaceAll('\n', ' '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push(Routes.job(j.id)),
                    ),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}
