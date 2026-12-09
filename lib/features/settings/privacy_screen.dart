import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:flutter/material.dart';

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
                h('How the AI service handles it'),
                const Text(
                  'The service forwards your text and streams the answer '
                  'back. It does not store or log what you send. It knows '
                  'this install only by a random ID, used to apply a fair '
                  'daily limit; no account, name or email is needed. '
                  'The service uses the providers\' paid APIs, whose terms '
                  'do not let them use your text to improve their models; '
                  'they may keep it for a limited time to detect abuse.',
                ),
                h('Crash reports and statistics'),
                const Text(
                  'Release builds send anonymous crash reports and a few '
                  'usage counts (such as which practice mode was started) '
                  'to Google Firebase (Crashlytics and Analytics), so '
                  'problems can be found and fixed. They contain the '
                  'device model, Android version and app version, never '
                  'your CV, questions, answers or voice, and the '
                  'advertising ID is not collected. Turn them off in '
                  'Settings > Send anonymous crash reports.',
                ),
                h('Stored on this phone'),
                const Text(
                  'Profiles, extracted document text, job descriptions, '
                  'session transcripts, questions, answers and feedback are '
                  'stored as text in a local database. The install ID is kept in '
                  'Android Keystore-backed secure storage. Speech models are '
                  'downloaded once from Hugging Face and verified with SHA-256 '
                  'checksums.',
                ),
                h('Deleting data'),
                const Text(
                  'Delete a single session from History, a profile (with all '
                  'its data) from the profile screen, or everything from '
                  'Settings → Delete all data.',
                ),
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
