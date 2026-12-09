import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the user agrees to. One text, used by onboarding, the prompt that
/// asks existing users, and Settings, so they always say the same thing.
abstract final class AiConsentText {
  static const title = 'Send your text to the AI?';

  /// The checkbox label in onboarding.
  static const agree =
      'I agree to send my text to the AI service and its AI providers';

  static const summary =
      'To write answers and feedback, the app sends this text to its AI '
      'service, which passes it to hosted AI model providers (currently '
      'Google Gemini, with Groq as a backup):';

  static const items = [
    'your name and target role',
    'your CV and notes, and the job description',
    'each question, and your answer when you ask for feedback',
  ];

  static const footer =
      'Microphone audio is never sent: it is turned into text on your '
      'phone. The service does not store or log your text. The providers '
      'may keep it for a short time to detect abuse and do not use it to '
      'train their models. You can withdraw this any time in Settings; '
      'practice then stops working.';
}

/// Whether the user has agreed to send their text to the AI. When they have
/// not (an update from a version that never asked), asks now. Returns false
/// when they decline, and nothing is sent.
Future<bool> ensureAiConsent(BuildContext context, WidgetRef ref) async {
  final settings = await ref.read(settingsProvider.future);
  if (settings.aiConsent) return true;
  if (!context.mounted) return false;
  final agreed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text(AiConsentText.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(AiConsentText.summary),
            const SizedBox(height: 8),
            for (final item in AiConsentText.items) Text('•  $item'),
            const SizedBox(height: 8),
            const Text(AiConsentText.footer),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('declineAiConsent'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          key: const Key('agreeAiConsent'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('I agree'),
        ),
      ],
    ),
  );
  if (agreed != true) return false;
  await ref
      .read(settingsProvider.notifier)
      .edit((s) => s.copyWith(aiConsent: true));
  return true;
}
