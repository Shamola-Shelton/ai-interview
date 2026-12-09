import 'dart:async';

import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/llm/coach_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The coach's feedback as scores, the user's own words, what to use from
/// their CV, a rewrite and the next step. Used live and in History.
///
/// Quotes are only shown when they really appear in [answer]: a phrase the
/// model invented is never presented as something the user said.
class FeedbackView extends StatelessWidget {
  const FeedbackView({
    required this.feedback,
    required this.answer,
    this.warnings = const [],
    super.key,
  });

  final CoachFeedback feedback;

  /// What the user said, to check the quotes against.
  final String answer;

  /// Things to double-check, such as figures in the rewrite.
  final List<String> warnings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quotes = feedback.checkQuotes(answer).verified;
    final rewrite = feedback.rewrite;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (feedback.summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              feedback.summary,
              key: const Key('feedbackSummary'),
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.4),
            ),
          ),
        if (feedback.dimensions.isNotEmpty)
          Column(
            key: const Key('feedbackDimensions'),
            children: [
              for (final d in FeedbackDimension.values)
                if (feedback.dimensions[d] != null)
                  _DimensionRow(dimension: d, score: feedback.dimensions[d]!),
            ],
          ),
        if (quotes.isNotEmpty) ...[
          const _Heading(Icons.format_quote, 'What you said'),
          Column(
            key: const Key('feedbackQuotes'),
            children: [for (final q in quotes) _QuoteTile(quote: q)],
          ),
        ],
        if (feedback.missing.isNotEmpty) ...[
          const _Heading(Icons.add_circle_outline, 'You could have used'),
          Column(
            key: const Key('feedbackMissing'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final m in feedback.missing)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('•  '),
                      Expanded(child: Text(m)),
                    ],
                  ),
                ),
            ],
          ),
        ],
        if (rewrite != null) ...[
          const _Heading(Icons.edit_note, 'Try saying it like this'),
          Container(
            key: const Key('feedbackRewrite'),
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SelectableText(
                    rewrite,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
                  ),
                ),
                IconButton(
                  key: const Key('copyRewrite'),
                  tooltip: 'Copy rewrite',
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  onPressed: () {
                    unawaited(Clipboard.setData(ClipboardData(text: rewrite)));
                    showSnack(context, 'Rewrite copied');
                  },
                ),
              ],
            ),
          ),
          for (final w in warnings)
            Container(
              key: const Key('feedbackWarning'),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: scheme.onTertiaryContainer,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      w,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
        if (feedback.next != null) ...[
          const _Heading(Icons.flag_outlined, 'Next attempt'),
          Text(feedback.next!, key: const Key('feedbackNext')),
        ],
        if (feedback.change != null) ...[
          const _Heading(Icons.trending_up, 'Since your last attempt'),
          Text(feedback.change!, key: const Key('feedbackChange')),
        ],
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Expanded(child: Text(text, style: theme.textTheme.labelLarge)),
        ],
      ),
    );
  }
}

class _DimensionRow extends StatelessWidget {
  const _DimensionRow({required this.dimension, required this.score});

  final FeedbackDimension dimension;
  final DimensionScore score;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = SemanticColors.forScore(context, score.score);
    final value = score.score == score.score.roundToDouble()
        ? score.score.toStringAsFixed(0)
        : score.score.toStringAsFixed(1);
    return Padding(
      key: Key('dimension_${dimension.name}'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dimension.label,
                  style: theme.textTheme.labelLarge,
                ),
              ),
              Text(
                '$value / 10',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: semantic.accent,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          // The score is read out from the text above; the bar is decoration.
          ExcludeSemantics(
            child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: score.score / 10,
              minHeight: 6,
              color: semantic.accent,
              backgroundColor: semantic.background,
            ),
          ),
          ),
          if (score.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                score.note,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuoteTile extends StatelessWidget {
  const _QuoteTile({required this.quote});

  final FeedbackQuote quote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: theme.colorScheme.primary, width: 3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '“${quote.text}”',
            style: theme.textTheme.bodyLarge?.copyWith(
              fontStyle: FontStyle.italic,
            ),
          ),
          if (quote.note.isNotEmpty)
            Text(
              quote.note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}
