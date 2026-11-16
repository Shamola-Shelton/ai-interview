import 'package:ai_interview/app/router.dart';
import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:ai_interview/update/force_update.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class InterviewRehearsalApp extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(telemetryBootstrapProvider);
    return MaterialApp.router(
      title: 'AI Interview',
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) =>
          ForceUpdateGate(child: child ?? const SizedBox.shrink()),
    );
  }
}
