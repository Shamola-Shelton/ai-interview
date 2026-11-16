import 'package:flutter/material.dart';

/// Persistent label shown on session screens. The app is a rehearsal tool
/// and must say so wherever it is listening or generating answers.
class RehearsalBanner extends StatelessWidget {
  const RehearsalBanner({super.key});

  static const text = 'Rehearsal only. Not for use in real interviews.';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: text,
      child: Container(
        width: double.infinity,
        color: scheme.tertiaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Icon(
              Icons.school_outlined,
              size: 16,
              color: scheme.onTertiaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: scheme.onTertiaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
