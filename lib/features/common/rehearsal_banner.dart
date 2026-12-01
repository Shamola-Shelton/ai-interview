import 'package:flutter/material.dart';

/// Persistent label shown on session screens. The app is a rehearsal tool
/// and must say so wherever it is listening or generating answers.
class RehearsalBanner extends StatelessWidget {
  const RehearsalBanner({this.compact = false, super.key});

  static const text = 'Rehearsal only. Not for use in real interviews.';

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      label: text,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          border: Border(
            bottom: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.7),
            ),
          ),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: compact ? 5 : 7,
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.tertiaryContainer.withValues(alpha: 0.75),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                Icons.school_outlined,
                size: compact ? 13 : 15,
                color: scheme.onTertiaryContainer,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
