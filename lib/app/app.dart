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
    final settings = ref.watch(settingsProvider).value;
    final textScale = settings?.textScale ?? 1;
    final contrast = settings?.highContrast ?? false;
    return MaterialApp.router(
      title: 'AI Interview',
      theme: buildTheme(Brightness.light, highContrast: contrast),
      darkTheme: buildTheme(Brightness.dark, highContrast: contrast),
      highContrastTheme: buildTheme(Brightness.light, highContrast: true),
      highContrastDarkTheme: buildTheme(Brightness.dark, highContrast: true),
      themeMode: switch (settings?.themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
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
