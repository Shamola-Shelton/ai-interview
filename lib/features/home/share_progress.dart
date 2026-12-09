import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ai_interview/progress/practice_progress.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Opens the system share sheet with a picture and a line of text. Tests
/// replace it.
final shareImageProvider =
    Provider<Future<void> Function(Uint8List png, String text)>(
      (ref) => (png, text) async {
        await SharePlus.instance.share(
          ShareParams(
            text: text,
            files: [
              XFile.fromData(
                png,
                mimeType: 'image/png',
                name: 'interview-practice.png',
              ),
            ],
          ),
        );
      },
    );

/// The line shared with the picture. Numbers only: never a question, an
/// answer or feedback.
String shareText(PracticeProgress p) {
  final parts = [
    if (p.readiness != null) 'practice score ${p.readiness}',
    if (p.streakDays > 0) '${p.streakDays}-day streak',
    if (p.daysToInterview case final d? when d > 0)
      '$d ${d == 1 ? 'day' : 'days'} to my interview',
  ];
  final summary = parts.isEmpty ? 'getting ready' : parts.join(', ');
  return 'Interview rehearsal: $summary. Practising with AI Interview.';
}

/// Shows the card that would be shared, and shares it on request.
Future<void> showShareProgress(
  BuildContext context,
  WidgetRef ref,
  PracticeProgress progress,
) async {
  final boundary = GlobalKey();
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Share your progress'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            key: boundary,
            child: ShareCard(progress: progress),
          ),
          const SizedBox(height: 8),
          Text(
            'Only these numbers are shared, never your questions or answers.',
            style: Theme.of(dialogContext).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          key: const Key('shareProgressNow'),
          icon: const Icon(Icons.ios_share),
          label: const Text('Share'),
          onPressed: () async {
            final render =
                boundary.currentContext?.findRenderObject()
                    as RenderRepaintBoundary?;
            if (render == null) return;
            final image = await render.toImage(pixelRatio: 3);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            image.dispose();
            if (bytes == null) return;
            await ref.read(shareImageProvider)(
              bytes.buffer.asUint8List(),
              shareText(progress),
            );
            ref.read(telemetryProvider).event(Events.progressShared);
            if (dialogContext.mounted) Navigator.pop(dialogContext);
          },
        ),
      ],
    ),
  );
}

/// A square card with the practice numbers, in the app's colours.
class ShareCard extends StatelessWidget {
  const new({required this.progress, super.key});

  final PracticeProgress progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    Widget stat(String value, String label) => Expanded(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    );
    // A picture of a fixed size: the reader's text size does not apply.
    return MediaQuery.withNoTextScaling(
      child: Container(
        key: const Key('shareCard'),
        width: 280,
        height: 280,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF09545C), Color(0xFF1BC5B0)],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Interview rehearsal',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                stat(
                  p.readiness == null ? '–' : '${p.readiness}',
                  'practice score',
                ),
                stat('${p.streakDays}', 'day streak'),
              ],
            ),
            const Spacer(),
            if (p.daysToInterview case final d? when d > 0)
              Text(
                '$d ${d == 1 ? 'day' : 'days'} to the interview',
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            const Text(
              'AI Interview',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
