import 'dart:async';

import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/features/history/history_screen.dart';
import 'package:ai_interview/features/home/getting_started_card.dart';
import 'package:ai_interview/features/home/practise_again_card.dart';
import 'package:ai_interview/features/home/progress_card.dart';
import 'package:ai_interview/features/home/question_packs_card.dart';
import 'package:ai_interview/features/paywall/paywall_screen.dart';
import 'package:ai_interview/features/practice_setup/practice_setup_screen.dart';
import 'package:ai_interview/llm/context_budget.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/database.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(activeProfileProvider).value;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final indicatorColor = switch (_tab) {
      0 => ModePalette.of(context, PracticeMode.coach).container,
      1 => ModePalette.of(context, PracticeMode.model).container,
      _ => scheme.secondaryContainer,
    };

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: _ProfileSwitcherPill(
          key: const Key('profileSwitcherPill'),
          profile: profile,
          onTap: () => context.push(Routes.profiles),
        ),
        actions: [
          const _TopAllowanceChip(),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push(Routes.settings),
          ),
        ],
      ),
      body: switch (_tab) {
        0 => const Column(
          children: [
            RehearsalBanner(compact: true),
            Expanded(
              child: ModeLaunchpadView(
                key: Key('launchpad_coach'),
                mode: PracticeMode.coach,
                embedded: true,
                headerWidgets: [
                  ProgressCard(),
                  PractiseAgainCard(),
                  GettingStartedCard(),
                  QuestionPacksCard(mode: PracticeMode.coach),
                  _AllowanceCard(),
                ],
              ),
            ),
          ],
        ),
        1 => const Column(
          children: [
            RehearsalBanner(compact: true),
            Expanded(
              child: ModeLaunchpadView(
                key: Key('launchpad_model'),
                mode: PracticeMode.model,
                embedded: true,
                headerWidgets: [
                  ProgressCard(),
                  GettingStartedCard(),
                  QuestionPacksCard(mode: PracticeMode.model),
                  _AllowanceCard(),
                ],
              ),
            ),
          ],
        ),
        2 => _PrepTab(profile: profile),
        _ => const HistoryBody(),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        indicatorColor: indicatorColor,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            key: Key('tab_coach'),
            icon: Icon(Icons.record_voice_over_outlined),
            selectedIcon: Icon(Icons.record_voice_over),
            label: 'Coach',
          ),
          NavigationDestination(
            key: Key('tab_model'),
            icon: Icon(Icons.auto_awesome_outlined),
            selectedIcon: Icon(Icons.auto_awesome),
            label: 'Model Answers',
          ),
          NavigationDestination(
            key: Key('tab_prep'),
            icon: Icon(Icons.folder_special_outlined),
            selectedIcon: Icon(Icons.folder_special),
            label: 'Prep',
          ),
          NavigationDestination(
            key: Key('tab_history'),
            icon: Icon(Icons.history_outlined),
            selectedIcon: Icon(Icons.history),
            label: 'History',
          ),
        ],
      ),
    );
  }
}

class _ProfileSwitcherPill extends StatelessWidget {
  const _ProfileSwitcherPill({
    required this.profile,
    required this.onTap,
    super.key,
  });

  final Profile? profile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final p = profile;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          // 48 tall: the minimum comfortable tap target.
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.fromLTRB(6, 5, 10, 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: scheme.primaryContainer,
                foregroundColor: scheme.onPrimaryContainer,
                child: Icon(
                  p == null
                      ? Icons.person_add_alt_1_outlined
                      : Icons.person_outline,
                  size: 16,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      p?.name ?? 'Create profile',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                    if (p != null && p.targetRole.isNotEmpty)
                      Text(
                        p.targetRole,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          height: 1.1,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopAllowanceChip extends ConsumerWidget {
  const _TopAllowanceChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(billingBootstrapProvider);
    final entitlement = ref.watch(entitlementProvider).value;
    if (entitlement == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final premium = entitlement.premium;
    final left = entitlement.freeSecondsLeft;
    final low = !premium && left <= 60;
    final bg = premium
        ? ModePalette.of(context, PracticeMode.model).container
        : low
        ? scheme.errorContainer
        : scheme.surfaceContainer;
    final fg = premium
        ? ModePalette.of(context, PracticeMode.model).onContainer
        : low
        ? scheme.onErrorContainer
        : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: ActionChip(
        backgroundColor: bg,
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
        avatar: Icon(
          premium ? Icons.workspace_premium_rounded : Icons.timer_outlined,
          size: 15,
          color: fg,
        ),
        label: Text(
          premium
              ? 'Premium'
              : left <= 0
              ? '0:00'
              : formatClock(left),
          style: theme.textTheme.labelMedium?.copyWith(
            color: fg,
            fontWeight: FontWeight.w700,
          ),
        ),
        onPressed: () async {
          if (premium) return;
          await showPaywall(context);
          await ref.read(entitlementProvider.notifier).refresh();
        },
      ),
    );
  }
}

/// Today's free practice time, or the Premium status.
class _AllowanceCard extends ConsumerWidget {
  const _AllowanceCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(billingBootstrapProvider);
    final entitlement = ref.watch(entitlementProvider).value;
    if (entitlement == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (entitlement.premium) {
      final until = entitlement.premiumUntil;
      return Card(
        key: const Key('allowanceCard'),
        child: ListTile(
          leading: Icon(Icons.workspace_premium_rounded, color: scheme.primary),
          title: const Text('Premium'),
          subtitle: Text(
            until == null
                ? 'Unlimited practice'
                : 'Unlimited practice · paid through '
                      '${until.day}/${until.month}/${until.year}',
          ),
        ),
      );
    }
    final left = entitlement.freeSecondsLeft;
    final fraction = entitlement.freeSeconds == 0
        ? 0.0
        : (left / entitlement.freeSeconds).clamp(0.0, 1.0);
    return Card(
      key: const Key('allowanceCard'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.timer_outlined, color: scheme.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    left <= 0
                        ? 'Free practice used for today'
                        : 'Free practice today: ${formatClock(left)} left',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                TextButton(
                  key: const Key('goPremium'),
                  style: TextButton.styleFrom(
                  ),
                  onPressed: () async {
                    await showPaywall(context);
                    await ref.read(entitlementProvider.notifier).refresh();
                  },
                  child: const Text('Go Premium'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 7,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}

class _PrepTab extends ConsumerWidget {
  const _PrepTab({required this.profile});

  final Profile? profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = profile;
    if (p == null) {
      return EmptyState(
        icon: Icons.person_add_alt_1_outlined,
        message: 'Create a profile to manage your CV, job roles and saved answers.',
        action: FilledButton.icon(
          onPressed: () => context.push(Routes.profiles),
          icon: const Icon(Icons.person_add_outlined),
          label: const Text('Create profile'),
        ),
      );
    }

    final docs = ref.watch(documentsProvider(p.id)).value ?? const <Document>[];
    final jobs =
        ref.watch(jobsProvider(p.id)).value ?? const <JobDescription>[];
    final saved =
        ref.watch(profileSavedAnswersProvider(p.id)).value ??
        const <SavedAnswer>[];
    final jobTitles = {for (final j in jobs) j.id: j.title};
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final modelPalette = ModePalette.of(context, PracticeMode.model);
    const budget = ContextBudget();
    final totalDocTokens = docs.fold(0, (s, d) => s + estimateTokens(d.body));
    final overBudget = totalDocTokens > budget.maxTokens - budget.maxJobTokens;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(
                        Icons.person_outline,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            p.targetRole.isEmpty
                                ? 'Target role not set'
                                : p.targetRole,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _StatPill(
                      icon: Icons.description_outlined,
                      label:
                          '${docs.length} ${docs.length == 1 ? 'document' : 'documents'}',
                    ),
                    _StatPill(
                      icon: Icons.work_outline,
                      label:
                          '${jobs.length} ${jobs.length == 1 ? 'role' : 'roles'}',
                    ),
                    _StatPill(
                      icon: Icons.bookmark_outline,
                      label:
                          '${saved.length} ${saved.length == 1 ? 'saved answer' : 'saved answers'}',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => context.push(Routes.profile(p.id)),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text(
                          'Edit Profile & CV',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () => context.push(Routes.profiles),
                      icon: const Icon(Icons.swap_horiz, size: 18),
                      label: const Text(
                        'Switch',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        _PrepSectionHeader(
          title: 'CV & preparation notes',
          actionLabel: 'Add document',
          onAction: () => context.push(Routes.profile(p.id)),
        ),
        if (docs.isEmpty)
          Card(
            child: ListTile(
              leading: Icon(Icons.note_add_outlined, color: scheme.primary),
              title: const Text('No documents yet'),
              subtitle: const Text(
                'Add your CV or notes so answers reflect your experience.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(Routes.profile(p.id)),
            ),
          )
        else
          for (final d in docs)
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    d.kind == 'cv'
                        ? Icons.description_outlined
                        : Icons.sticky_note_2_outlined,
                    color: scheme.onSecondaryContainer,
                    size: 20,
                  ),
                ),
                title: Text(
                  d.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    _TagBadge(
                      label: d.kind == 'cv' ? 'CV' : 'Notes',
                      bg: scheme.primaryContainer,
                      fg: scheme.onPrimaryContainer,
                    ),
                    _TagBadge(
                      label: overBudget ? 'Auto-trimmed' : 'Ready',
                      bg: overBudget
                          ? SemanticColors.forScore(context, 5.5).background
                          : SemanticColors.forScore(context, 8).background,
                      fg: overBudget
                          ? SemanticColors.forScore(context, 5.5).foreground
                          : SemanticColors.forScore(context, 8).foreground,
                    ),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(Routes.document(d.id)),
              ),
            ),
        _PrepSectionHeader(
          title: 'Target job descriptions',
          actionLabel: 'Manage jobs',
          onAction: () => context.push(Routes.jobs),
        ),
        if (jobs.isEmpty)
          Card(
            child: ListTile(
              leading: Icon(Icons.work_outline, color: scheme.primary),
              title: const Text('No job descriptions yet'),
              subtitle: const Text(
                'Paste or import a role to tailor questions and coaching.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(Routes.jobs),
            ),
          )
        else
          for (final j in jobs)
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    Icons.work_outline,
                    color: scheme.onPrimaryContainer,
                    size: 20,
                  ),
                ),
                title: Text(
                  j.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  j.body.replaceAll('\n', ' ').trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(Routes.job(j.id)),
              ),
            ),
        const Padding(
          padding: EdgeInsets.fromLTRB(0, 14, 0, 8),
          child: _SectionLabel('Saved answers cheat sheet'),
        ),
        if (saved.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: modelPalette.container,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.bookmark_outline,
                      color: modelPalette.onContainer,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'No saved answers yet. Bookmark model answers during '
                      'practice to build your pre-interview cheat sheet.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          for (final item in saved)
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: modelPalette.border.withValues(alpha: 0.6),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (item.jobDescriptionId != null &&
                                  jobTitles.containsKey(item.jobDescriptionId))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: _TagBadge(
                                    label: jobTitles[item.jobDescriptionId]!,
                                    bg: modelPalette.container,
                                    fg: modelPalette.onContainer,
                                  ),
                                ),
                              Text(
                                item.question,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Copy answer',
                          icon: const Icon(Icons.copy_outlined, size: 18),
                          onPressed: () {
                            unawaited(
                              Clipboard.setData(
                                ClipboardData(text: item.answer),
                              ),
                            );
                            showSnack(context, 'Answer copied');
                          },
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () => ref
                              .read(databaseProvider)
                              .deleteSavedAnswer(item.id),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      item.answer,
                      style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _PrepSectionHeader extends StatelessWidget {
  const _PrepSectionHeader({
    required this.title,
    required this.actionLabel,
    required this.onAction,
  });

  final String title;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
      child: Row(
        children: [
          Expanded(child: _SectionLabel(title)),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: onAction,
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.titleSmall?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _TagBadge extends StatelessWidget {
  const _TagBadge({required this.label, required this.bg, required this.fg});

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: fg,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: scheme.primary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
