import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class ProfilesScreen extends ConsumerWidget {
  const new({super.key});

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final name = TextEditingController();
    final role = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New profile'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Your name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: role,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Target role'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if ((ok ?? false) && name.text.trim().isNotEmpty) {
      final id = await ref
          .read(databaseProvider)
          .createProfile(name: name.text.trim(), targetRole: role.text.trim());
      await ref
          .read(settingsProvider.notifier)
          .edit((s) => s.copyWith(activeProfileId: id));
      if (context.mounted) await context.push(Routes.profile(id));
    }
    name.dispose();
    role.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeId = ref.watch(activeProfileIdProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profiles')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _create(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New profile'),
      ),
      body: AsyncView(
        value: ref.watch(profilesProvider),
        builder: (profiles) => profiles.isEmpty
            ? const EmptyState(
                icon: Icons.person_add_alt,
                message: 'Create a profile, then add your CV.',
              )
            : ListView(
                children: [
                  for (final p in profiles)
                    ListTile(
                      leading: Radio<int>(
                        value: p.id,
                        // ignore: deprecated_member_use, Radio group API is fine for a simple list.
                        groupValue: activeId,
                        // ignore: deprecated_member_use, Radio group API is fine for a simple list.
                        onChanged: (_) => ref
                            .read(settingsProvider.notifier)
                            .edit((s) => s.copyWith(activeProfileId: p.id)),
                      ),
                      title: Text(p.name),
                      subtitle: Text(
                        p.targetRole.isEmpty ? 'No target role' : p.targetRole,
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await ref
                            .read(settingsProvider.notifier)
                            .edit((s) => s.copyWith(activeProfileId: p.id));
                        if (context.mounted) {
                          await context.push(Routes.profile(p.id));
                        }
                      },
                    ),
                  const SizedBox(height: 80),
                ],
              ),
      ),
    );
  }
}
