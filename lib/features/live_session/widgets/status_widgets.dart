import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:flutter/material.dart';

/// Listening / detected question / your turn / generating indicator.
class StatusBar extends StatelessWidget {
  const StatusBar({required this.state, super.key});

  final SessionViewState state;

  static (IconData, String) describe(SessionViewState s) => switch (s.phase) {
    SessionPhase.preparing => (Icons.downloading, 'Preparing'),
    SessionPhase.listening =>
      s.usesMic
          ? (Icons.hearing, 'Listening for a question')
          : (Icons.keyboard_outlined, 'Waiting for a question'),
    SessionPhase.generatingModelAnswer => (
      Icons.auto_awesome,
      'Question detected · generating model answer',
    ),
    SessionPhase.modelAnswerReady => (Icons.auto_awesome, 'Model answer ready'),
    SessionPhase.userTurn => (Icons.mic, 'Your turn'),
    SessionPhase.finishing => (Icons.hourglass_bottom, 'Finishing transcript'),
    SessionPhase.generatingFeedback => (
      Icons.auto_awesome,
      'Generating feedback',
    ),
    SessionPhase.review => (Icons.fact_check_outlined, 'Review'),
    SessionPhase.ended => (Icons.check_circle_outline, 'Session ended'),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, label) = describe(state);
    final yourTurn = state.phase == SessionPhase.userTurn;
    final working =
        state.phase == SessionPhase.preparing ||
        state.phase == SessionPhase.generatingFeedback ||
        state.phase == SessionPhase.generatingModelAnswer ||
        state.phase == SessionPhase.finishing;
    final listening = state.phase == SessionPhase.listening && state.usesMic;
    final palette = ModePalette.of(context, state.mode);
    final bg = yourTurn
        ? palette.primary
        : working
        ? palette.container
        : scheme.surfaceContainerHigh;
    final fg = yourTurn
        ? palette.onPrimary
        : working
        ? palette.onContainer
        : scheme.onSurface;
    return Semantics(
      liveRegion: true,
      label: label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            PulseIcon(
              icon: icon,
              active: listening || yourTurn,
              color: fg,
              background: fg.withValues(alpha: 0.14),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    key: const Key('statusLabel'),
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(color: fg),
                  ),
                  if (state.status.isNotEmpty)
                    Text(
                      state.status,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: fg),
                    )
                  else if (listening)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 8),
                      child: LevelMeter(levelDb: state.levelDb, color: fg),
                    ),
                ],
              ),
            ),
            if (working)
              SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: fg),
              ),
          ],
        ),
      ),
    );
  }
}

/// Step indicator for the current mode's flow.
class FlowSteps extends StatelessWidget {
  const FlowSteps({required this.state, super.key});

  final SessionViewState state;

  static List<String> stepsFor(PracticeMode mode) => switch (mode) {
    PracticeMode.coach => ['Question', 'Your answer', 'Feedback'],
    PracticeMode.model => ['Question', 'Model answer', 'Review'],
  };

  static int indexOf(SessionViewState s) => switch (s.phase) {
    SessionPhase.preparing || SessionPhase.listening => 0,
    SessionPhase.generatingModelAnswer || SessionPhase.modelAnswerReady => 1,
    SessionPhase.userTurn || SessionPhase.finishing => 1,
    SessionPhase.generatingFeedback ||
    SessionPhase.review ||
    SessionPhase.ended => 2,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = ModePalette.of(context, state.mode);
    final steps = stepsFor(state.mode);
    final current = indexOf(state);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Row(
        children: [
          for (var i = 0; i < steps.length; i++)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: i == steps.length - 1 ? 0 : 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      height: 5,
                      decoration: BoxDecoration(
                        color: i <= current
                            ? palette.primary
                            : scheme.outlineVariant.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Container(
                          width: 16,
                          height: 16,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i <= current
                                ? palette.primary
                                : scheme.surfaceContainerHighest,
                          ),
                          child: i < current
                              ? Icon(
                                  Icons.check,
                                  size: 11,
                                  color: palette.onPrimary,
                                )
                              : Text(
                                  '${i + 1}',
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        fontSize: 10,
                                        color: i == current
                                            ? palette.onPrimary
                                            : scheme.onSurfaceVariant,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            steps[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: i == current
                                      ? palette.primary
                                      : scheme.onSurfaceVariant,
                                  fontWeight: i == current
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Icon in a circle with a soft pulsing ring while [active].
class PulseIcon extends StatefulWidget {
  const PulseIcon({
    required this.icon,
    required this.active,
    required this.color,
    required this.background,
    super.key,
  });

  final IconData icon;
  final bool active;
  final Color color;
  final Color background;

  @override
  State<PulseIcon> createState() => _PulseIconState();
}

class _PulseIconState extends State<PulseIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(PulseIcon old) {
    super.didUpdateWidget(old);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
      _controller
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 52,
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        return Stack(
          alignment: Alignment.center,
          children: [
            if (widget.active)
              Container(
                width: 40 + 12 * t,
                height: 40 + 12 * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.22 * (1 - t)),
                ),
              ),
            child!,
          ],
        );
      },
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.background,
        ),
        child: Icon(widget.icon, color: widget.color, size: 22),
      ),
    ),
  );
}

class ScoreBadge extends StatelessWidget {
  const ScoreBadge({required this.score, super.key});

  final double score;

  @override
  Widget build(BuildContext context) {
    final semantic = SemanticColors.forScore(context, score);
    final text = score == score.roundToDouble()
        ? score.toStringAsFixed(0)
        : score.toStringAsFixed(1);
    return Container(
      key: const Key('scoreBadge'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: semantic.background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: semantic.accent.withValues(alpha: 0.4)),
      ),
      child: Text(
        '$text / 10',
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: semantic.foreground, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class LevelMeter extends StatelessWidget {
  const LevelMeter({required this.levelDb, this.color, super.key});

  final double levelDb;
  final Color? color;

  static const _barWeights = [
    0.35,
    0.55,
    0.75,
    0.95,
    0.65,
    0.85,
    1.0,
    0.9,
    0.6,
    0.8,
    0.95,
    0.7,
    0.5,
    0.35,
  ];

  @override
  Widget build(BuildContext context) {
    final v = ((levelDb + 70) / 60).clamp(0.0, 1.0);
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Semantics(
      label: 'Microphone level',
      child: SizedBox(
        height: 22,
        child: Row(
          children: [
            for (final (i, weight) in _barWeights.indexed)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: i == _barWeights.length - 1 ? 0 : 3,
                  ),
                  child: Align(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 110),
                      height: 4 + 18 * v * weight,
                      decoration: BoxDecoration(
                        color: v * weight > 0.08
                            ? c
                            : c.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class InfoStrip extends StatelessWidget {
  const InfoStrip({
    required this.icon,
    required this.text,
    required this.color,
    this.onClose,
    super.key,
  });

  final IconData icon;
  final String text;
  final Color color;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(12),
    ),
    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
    child: Row(
      children: [
        Icon(icon, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(text)),
        if (onClose != null)
          IconButton(
            tooltip: 'Dismiss',
            icon: const Icon(Icons.close, size: 18),
            onPressed: onClose,
          ),
      ],
    ),
  );
}

/// Free practice time left today, in the app bar. It turns red in the last
/// minute so the end does not come as a surprise.
class FreeTimeChip extends StatelessWidget {
  const FreeTimeChip({required this.secondsLeft, super.key});

  final int secondsLeft;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final low = secondsLeft <= 60;
    final background = low ? scheme.errorContainer : scheme.primaryContainer;
    final foreground = low
        ? scheme.onErrorContainer
        : scheme.onPrimaryContainer;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        key: const Key('freeTime'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.timer_outlined, size: 16, color: foreground),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'Free practice: ${formatClock(secondsLeft)} left',
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
