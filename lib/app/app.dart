import 'package:ai_interview/app/router.dart';
import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:ai_interview/update/force_update.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class InterviewRehearsalApp extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(telemetryBootstrapProvider);
    final textScale = ref.watch(settingsProvider).value?.textScale ?? 1;
    return MaterialApp.router(
      title: 'AI Interview',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(
              media.textScaler.scale(1) * textScale,
            ),
          ),
          child: ForceUpdateGate(child: child ?? const SizedBox.shrink()),
        );
      },
    );
  }
}
