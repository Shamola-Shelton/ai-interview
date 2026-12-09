import 'package:ai_interview/app/app.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['Inter'],
      await rootBundle.loadString('assets/fonts/OFL.txt'),
    );
  });
  final telemetry = await startTelemetry();
  runApp(
    // Retries are disabled so failures (e.g. a bad key) surface immediately
    // instead of being retried silently.
    ProviderScope(
      retry: (_, _) => null,
      overrides: [telemetryProvider.overrideWithValue(telemetry)],
      child: const InterviewRehearsalApp(),
    ),
  );
}
