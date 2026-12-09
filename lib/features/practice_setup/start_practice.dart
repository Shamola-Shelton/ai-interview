import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/features/common/ai_consent.dart';
import 'package:ai_interview/features/paywall/paywall_screen.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Opens a practice session: records the start, and sends a free user with
/// no time left today to the paywall instead of into a session that could
/// not get any answers.
Future<void> startPractice(
  BuildContext context,
  WidgetRef ref,
  SessionConfig config, {
  String source = 'setup',
}) async {
  // Nothing leaves the phone until the user has agreed to it.
  if (!await ensureAiConsent(context, ref) || !context.mounted) return;
  ref.read(telemetryProvider).event(Events.practiceStarted, {
    'mode': config.mode.name,
    'input': config.input.name,
    'cv_only': config.cvOnly ? 1 : 0,
    'source': source,
  });
  try {
    await ref
        .read(entitlementProvider.notifier)
        .refresh()
        .timeout(const Duration(seconds: 4));
  } on Object {
    // Offline: let the session itself report it.
  }
  if (!context.mounted) return;
  if (ref.read(entitlementProvider).value?.exhausted ?? false) {
    final premium = await showPaywall(
      context,
      reason: "You've used today's free practice time. It resets at midnight.",
    );
    if (!premium || !context.mounted) return;
  }
  await context.push(Routes.liveSession, extra: config);
}
