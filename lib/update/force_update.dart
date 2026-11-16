import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:ai_interview/backend/device_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where "Update" sends the user. iPhone: set the real App Store address at
/// build time with --dart-define=APP_STORE_URL=https://apps.apple.com/app/idNNN
const playListingUrl =
    'https://play.google.com/store/apps/details?id=com.shelnova.aiinterview';
const _appStoreUrl = String.fromEnvironment(
  'APP_STORE_URL',
  defaultValue: 'https://apps.apple.com/',
);

/// True when [build] is older than the oldest build the service allows.
bool updateRequired({required int build, required int minBuild}) =>
    minBuild > 0 && build < minBuild;

/// The oldest allowed build for this platform, or 0 when unknown. Never
/// throws: a broken network must not lock people out of the app.
Future<int> fetchMinBuild({
  required String baseUrl,
  required bool apple,
  http.Client? client,
}) async {
  if (baseUrl.isEmpty) return 0;
  final http_ = client ?? http.Client();
  try {
    final response = await http_
        .get(Uri.parse('$baseUrl/v1/app-config'))
        .timeout(const Duration(seconds: 6));
    if (response.statusCode != 200) return 0;
    final json = jsonDecode(response.body);
    if (json is! Map) return 0;
    final value = json[apple ? 'minBuildIos' : 'minBuildAndroid'];
    return value is num ? value.toInt() : 0;
  } on Object {
    return 0;
  } finally {
    if (client == null) http_.close();
  }
}

/// This app's build number (the number after the + in pubspec's version).
final appBuildProvider = FutureProvider<int>((ref) async {
  final info = await PackageInfo.fromPlatform();
  return int.tryParse(info.buildNumber) ?? 0;
});

final updateRequiredProvider = FutureProvider.autoDispose<bool>((ref) async {
  final build = await ref.watch(appBuildProvider.future);
  final minBuild = await fetchMinBuild(
    baseUrl: backendUrlFromBuild,
    apple: Platform.isIOS,
  );
  return updateRequired(build: build, minBuild: minBuild);
});

/// Shows [child], or a screen that asks the user to update when this build is
/// too old. Checked at start and each time the app comes back to the front.
class ForceUpdateGate extends ConsumerStatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<ForceUpdateGate> createState() => _ForceUpdateGateState();
}

class _ForceUpdateGateState extends ConsumerState<ForceUpdateGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(updateRequiredProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final required = ref.watch(updateRequiredProvider).value ?? false;
    return required ? const UpdateRequiredScreen() : widget.child;
  }
}

class UpdateRequiredScreen extends StatelessWidget {
  const new({super.key, this.storeUrl});

  /// Overridable for tests.
  final String? storeUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = storeUrl ?? (Platform.isIOS ? _appStoreUrl : playListingUrl);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.system_update,
                  size: 64,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 24),
                Text(
                  'Update required',
                  style: theme.textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  'This version of AI Interview is no longer supported. '
                  'Please update to keep practising.',
                  style: theme.textTheme.bodyLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                FilledButton.icon(
                  key: const Key('updateButton'),
                  onPressed: () => unawaited(
                    launchUrl(
                      Uri.parse(url),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Update'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
