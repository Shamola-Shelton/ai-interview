import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/home/getting_started_card.dart';
import 'package:ai_interview/features/onboarding/onboarding_screen.dart';
import 'package:ai_interview/features/paywall/paywall_screen.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class HomeScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeProfileProvider).value;
    final docsCount = profile == null
        ? 0
        : (ref.watch(documentsProvider(profile.id)).value?.length ?? 0);
    final jobsCount = profile == null
        ? 0
        : (ref.watch(jobsProvider(profile.id)).value?.length ?? 0);
    final sessionsCount = profile == null
        ? 0
        : (ref.watch(sessionsProvider(profile.id)).value?.length ?? 0);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Interview'),
        actions: [
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push(Routes.settings),
          ),
        ],
      ),
      body: Column(
        children: [
          const RehearsalBanner(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                Card(
                  color: scheme.primaryContainer.withValues(alpha: 0.55),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                    side: BorderSide(
                      color: scheme.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.push(
                      profile == null
                          ? Routes.profiles
                          : Routes.profile(profile.id),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 48,
                                height: 48,
                                decoration: BoxDecoration(
                                  color: scheme.primary,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(
                                  profile == null
                                      ? Icons.person_add_alt_1_outlined
                                      : Icons.person_outline,
                                  color: scheme.onPrimary,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      profile?.name ?? 'No profile selected',
                                      style: theme.textTheme.titleLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      profile == null
                                          ? 'Create a profile with your CV to get started'
                                          : profile.targetRole.isEmpty
                                          ? 'Target role not set · tap to edit'
                                          : profile.targetRole,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right,
                                color: scheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                          if (profile != null) ...[
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _StatPill(
                                  icon: Icons.description_outlined,
                                  label:
                                      '$docsCount ${docsCount == 1 ? 'document' : 'documents'}',
                                ),
                                _StatPill(
                                  icon: Icons.work_outline,
                                  label:
                                      '$jobsCount ${jobsCount == 1 ? 'role' : 'roles'}',
                                ),
                                _StatPill(
                                  icon: Icons.history,
                                  label:
                                      '$sessionsCount ${sessionsCount == 1 ? 'session' : 'sessions'}',
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const GettingStartedCard(),
                const _AllowanceCard(),
                const SizedBox(height: 4),
                Text(
                  'Choose how to practise',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                for (final mode in PracticeMode.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Opacity(
                      opacity: profile == null ? 0.5 : 1,
                      child: ModeIntroCard(
                        key: Key('mode_${mode.name}'),
                        mode: mode,
                        onTap: profile == null
                            ? null
                            : () => context.push(Routes.practiceSetup(mode)),
                      ),
                    ),
                  ),
                const SizedBox(height: 20),
                Text(
                  'Preparation & history',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                _Tile(
                  icon: Icons.people_outline,
                  title: 'Profiles',
                  subtitle: 'Switch profiles or update your CV and prep notes',
                  onTap: () => context.push(Routes.profiles),
                ),
                _Tile(
                  icon: Icons.work_outline,
                  title: 'Job descriptions',
                  subtitle: 'Paste or import the roles you are preparing for',
                  enabled: profile != null,
                  onTap: () => context.push(Routes.jobs),
                ),
                _Tile(
                  icon: Icons.history,
                  title: 'History',
                  subtitle: 'Review past sessions, questions and model answers',
                  enabled: profile != null,
                  onTap: () => context.push(Routes.history),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest.withValues(
                      alpha: 0.45,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.lightbulb_outline,
                        size: 20,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Tip: place the phone near your computer speaker and '
                          'pause the interview video while you answer.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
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
        color: scheme.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: scheme.primary),
          const SizedBox(width: 5),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        enabled: enabled,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: enabled
                ? scheme.secondaryContainer
                : scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            icon,
            color: enabled ? scheme.onSecondaryContainer : scheme.outline,
            size: 22,
          ),
        ),
        title: Text(
          title,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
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
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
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
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 8,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: const Key('goPremium'),
                onPressed: () async {
                  await showPaywall(context);
                  await ref.read(entitlementProvider.notifier).refresh();
                },
                child: const Text('Go Premium'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
