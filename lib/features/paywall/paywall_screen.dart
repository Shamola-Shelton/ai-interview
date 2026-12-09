import 'dart:async';

import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/billing/billing_service.dart';
import 'package:ai_interview/billing/store_info.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openUrl(BuildContext context, String url) async {
  final ok = await launchUrl(
    Uri.parse(url),
    mode: LaunchMode.externalApplication,
  );
  if (!ok && context.mounted) showSnack(context, 'Could not open the link');
}

/// Opens the paywall; true if the user is premium when it closes.
Future<bool> showPaywall(BuildContext context, {String? reason}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PaywallScreen(reason: reason),
      ),
    ) ??
    false;

/// The upgrade screen. Closes with `true` once the user is premium, `false`
/// or null otherwise, so the caller can carry on or go back.
class PaywallScreen extends ConsumerStatefulWidget {
  const new({this.reason, super.key});

  /// Why it opened, e.g. "You've used today's 5 free minutes".
  final String? reason;

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  List<Plan>? _plans;
  PlanPeriod _selected = PlanPeriod.yearly;
  bool _busy = false;
  String? _message;
  StreamSubscription<BillingEvent>? _events;
  late final Telemetry _telemetry;
  var _purchased = false;

  @override
  void initState() {
    super.initState();
    _telemetry = ref.read(telemetryProvider);
    _telemetry.event(Events.paywallShown, {
      'reason': widget.reason == null ? 'manual' : 'limit',
    });
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final service = ref.read(billingServiceProvider);
      _events = service.events.listen(_onEvent);
      final plans = await service.loadPlans();
      if (!mounted) return;
      setState(() {
        _plans = plans;
        if (!plans.any((p) => p.period == _selected) && plans.isNotEmpty) {
          _selected = plans.first.period;
        }
      });
    } on Object {
      if (mounted) setState(() => _plans = const []);
    }
  }

  void _onEvent(BillingEvent event) {
    if (!mounted) return;
    switch (event.kind) {
      case BillingEventKind.purchased:
        _purchased = true;
        setState(() => _busy = false);
        Navigator.of(context).pop(true);
      case BillingEventKind.pending:
        setState(() {
          _busy = false;
          _message =
              'Your payment is being processed. Premium unlocks as soon as '
              'it is confirmed.';
        });
      case BillingEventKind.cancelled:
        setState(() {
          _busy = false;
          _message = null;
        });
      case BillingEventKind.nothingToRestore:
        setState(() {
          _busy = false;
          _message =
              'No subscription was found for this ${storeInfo.accountName}.';
        });
      case BillingEventKind.error:
        setState(() {
          _busy = false;
          _message = event.message ?? 'Something went wrong. Try again.';
        });
    }
  }

  @override
  void dispose() {
    _telemetry.event(Events.paywallClosed, {'premium': _purchased ? 1 : 0});
    unawaited(_events?.cancel());
    super.dispose();
  }

  Plan? _plan(PlanPeriod period) =>
      _plans?.where((p) => p.period == period).firstOrNull;

  Future<void> _subscribe() async {
    final plan = _plan(_selected);
    if (plan == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    await ref.read(billingServiceProvider).buy(plan);
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    await ref.read(billingServiceProvider).restore();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final plans = _plans;
    final monthly = _plan(PlanPeriod.monthly);
    final yearly = _plan(PlanPeriod.yearly);
    final sprint = _plan(PlanPeriod.sprint);
    final savings = (monthly != null && yearly != null)
        ? yearlySavings(monthly, yearly)
        : null;
    final selected = _plan(_selected);
    final free = ref.watch(entitlementProvider).value?.freeSeconds ?? 300;
    const legalBase = backendUrlFromBuild;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: const Key('closePaywall'),
          icon: const Icon(Icons.close),
          tooltip: 'Close',
          onPressed: () => Navigator.of(context).pop(false),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          const _Header(),
          const SizedBox(height: 16),
          Text(
            'Practise without limits',
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.reason ??
                'Free practice is limited to ${free ~/ 60} minutes a day. '
                    'Premium removes the limit.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          const _Benefit(Icons.all_inclusive, 'Unlimited practice, every day'),
          const _Benefit(
            Icons.record_voice_over_outlined,
            'Coaching and model answers whenever you need them',
          ),
          _Benefit(
            Icons.event_repeat_outlined,
            'Cancel any time in ${storeInfo.name}',
          ),
          const SizedBox(height: 16),
          if (plans == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (plans.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Subscriptions are not available on this device right now. '
                  'Install the app from ${storeInfo.name} to subscribe.',
                  key: const Key('storeUnavailable'),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            )
          else ...[
            if (yearly != null)
              _PlanCard(
                key: const Key('plan_yearly'),
                title: 'Yearly',
                price: '${yearly.price} / year',
                detail: _withTrial(
                  yearly,
                  monthly == null
                      ? null
                      : 'That is about ${_perMonth(yearly)} a month',
                ),
                badge: savings == null
                    ? 'Best value'
                    : 'Save ${(savings * 100).round()}%',
                selected: _selected == PlanPeriod.yearly,
                onTap: () => setState(() => _selected = PlanPeriod.yearly),
              ),
            if (monthly != null)
              _PlanCard(
                key: const Key('plan_monthly'),
                title: 'Monthly',
                price: '${monthly.price} / month',
                detail: _withTrial(monthly, null),
                selected: _selected == PlanPeriod.monthly,
                onTap: () => setState(() => _selected = PlanPeriod.monthly),
              ),
            if (sprint != null)
              _PlanCard(
                key: const Key('plan_sprint'),
                title: 'Interview sprint',
                price: '${sprint.price} for 30 days',
                detail: 'Paid once, does not renew. For the month before an '
                    'interview.',
                selected: _selected == PlanPeriod.sprint,
                onTap: () => setState(() => _selected = PlanPeriod.sprint),
              ),
          ],
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _message!,
                key: const Key('paywallMessage'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('subscribe'),
            onPressed: (selected == null || _busy) ? null : _subscribe,
            child: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(selected == null ? 'Subscribe' : buyLabel(selected)),
          ),
          const SizedBox(height: 4),
          TextButton(
            key: const Key('restore'),
            onPressed: _busy ? null : _restore,
            child: const Text('Restore purchases'),
          ),
          TextButton(
            key: const Key('notNow'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Maybe later'),
          ),
          const SizedBox(height: 8),
          Text(
            storeInfo.chargeNotice,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                key: const Key('termsLink'),
                onPressed: () => openUrl(context, '$legalBase/legal/terms'),
                child: const Text('Terms of Use'),
              ),
              TextButton(
                key: const Key('privacyLink'),
                onPressed: () => openUrl(context, '$legalBase/legal/privacy'),
                child: const Text('Privacy Policy'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// What the main button says for [plan].
  static String buyLabel(Plan plan) => switch (plan) {
    Plan(period: PlanPeriod.sprint) => 'Get 30 days for ${plan.price}',
    Plan(trialDays: final days?) => 'Start $days-day free trial',
    Plan(period: PlanPeriod.yearly) => 'Subscribe for ${plan.price} / year',
    _ => 'Subscribe for ${plan.price} / month',
  };

  /// The plan's detail line, with its free trial first when it has one.
  static String? _withTrial(Plan plan, String? detail) {
    final days = plan.trialDays;
    if (days == null) return detail;
    final trial = '$days days free, then ${plan.price}';
    return detail == null ? trial : '$trial. $detail';
  }

  /// "$5.83" for a yearly plan, formatted like the store's own price.
  static String _perMonth(Plan yearly) {
    final perMonth = yearly.rawPrice / 12;
    final symbol = yearly.price.replaceAll(RegExp(r'[0-9.,\s]'), '');
    return '$symbol${perMonth.toStringAsFixed(2)}';
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 104,
      height: 104,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF09545C), Color(0xFF1BC5B0)],
        ),
      ),
      alignment: Alignment.center,
      child: const Icon(
        Icons.workspace_premium_rounded,
        size: 54,
        color: Colors.white,
      ),
    ),
  );
}

class _Benefit extends StatelessWidget {
  const _Benefit(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(child: Text(text)),
      ],
    ),
  );
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.title,
    required this.price,
    required this.selected,
    required this.onTap,
    this.detail,
    this.badge,
    super.key,
  });

  final String title;
  final String price;
  final String? detail;
  final String? badge;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final card = Card(
      color: selected ? scheme.primaryContainer.withValues(alpha: 0.6) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                selected ? Icons.check_circle : Icons.radio_button_unchecked,
                color: selected ? scheme.primary : scheme.outline,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(title, style: theme.textTheme.titleMedium),
                        if (badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              badge!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                      ],
                    ),
                    Text(price, style: theme.textTheme.bodyLarge),
                    if (detail != null)
                      Text(
                        detail!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Read out as one option in a group, with whether it is chosen.
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: card,
    );
  }
}
