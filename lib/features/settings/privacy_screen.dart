import 'package:ai_interview/backend/device_auth.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// In-app privacy disclosure. Keep in sync with the README "Privacy" section.
class PrivacyScreen extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget h(String s) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 6),
      child: Text(s, style: t.titleMedium),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy')),
      body: Column(
        children: [
          const RehearsalBanner(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                h('Speech engine'),
                const Text(
                  'Speech is recognised on this phone by sherpa-onnx '
                  '(Apache-2.0) running a small streaming neural model, so '
                  'words appear as they are spoken. Models are downloaded '
                  'once from Hugging Face and verified with SHA-256 '
                  'checksums. Detecting when you start and stop speaking '
                  'also happens on the phone.',
                ),
                h('Does audio leave the device?'),
                const Text(
                  'No. Microphone audio is processed in memory and discarded. '
                  'It is never uploaded and never saved to storage. No cloud '
                  'speech service is used.',
                ),
                h('What is sent to the AI'),
                const Text(
                  "Text only, over HTTPS, to the app's AI service, which "
                  'passes it to a hosted AI model provider (currently '
                  'Google Gemini, with Groq as a backup):\n'
                  '• your name and target role\n'
                  '• your CV and notes, or the excerpts most relevant to the '
                  'job description if they are long\n'
                  '• the job description\n'
                  '• each question, and your transcribed answer when you ask '
                  'for feedback or a delivery comparison',
                ),
                h('Your agreement'),
                const Text(
                  'The app asks for your agreement before it sends any text '
                  'to the AI, and nothing is sent until you give it. Change '
                  'your mind in Settings > Send my text to the AI.',
                ),
                h('How the AI service handles it'),
                const Text(
                  'The service forwards your text and streams the answer '
                  'back. It does not store or log what you send. It knows '
                  'this install only by a random ID, used to apply a fair '
                  'daily limit; no account, name or email is needed. '
                  "The service uses the providers' paid APIs, whose terms "
                  'do not let them use your text to improve their models; '
                  'they may keep it for a limited time to detect abuse.',
                ),
                h('Crash reports and statistics'),
                const Text(
                  'Release builds send anonymous crash reports and a few '
                  'usage counts (such as which practice mode was started) '
                  'to Google Firebase (Crashlytics and Analytics), so '
                  'problems can be found and fixed. They contain the '
                  'device model, operating system version and app version, never '
                  'your CV, questions, answers or voice, and the '
                  'advertising ID is not collected. Turn them off in '
                  'Settings > Send anonymous crash reports.',
                ),
                h('Stored on this phone'),
                const Text(
                  'Profiles, extracted document text, job descriptions, '
                  'session transcripts, questions, answers and feedback are '
                  'stored as text in a local database. The install ID is kept in '
                  'secure storage (Android Keystore or iOS Keychain). Speech models are '
                  'downloaded once from Hugging Face and verified with SHA-256 '
                  'checksums.',
                ),
                h('Deleting data'),
                const Text(
                  'Delete a single session from History, a profile (with all '
                  'its data) from the profile screen, or everything from '
                  'Settings → Delete all data.',
                ),
                h('Your install ID'),
                const Text(
                  'The service knows this install only by a random ID. To '
                  'ask us to remove the small records kept for it, send '
                  'this ID to the contact address in the privacy policy.',
                ),
                const _InstallId(),
                h('Rehearsal only'),
                const Text(
                  'This app is for practising with recorded or mock '
                  'interviews. Do not use it during a real interview.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The random install ID, selectable so it can be copied into a deletion
/// request.
class _InstallId extends ConsumerWidget {
  const _InstallId();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<String?>(
      future: ref.read(secretStoreProvider).read(DeviceAuth.installIdKey),
      builder: (context, snapshot) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: SelectableText(
          snapshot.data ?? 'Not created yet (it is made when you first practise).',
          key: const Key('installId'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    );
  }
}
