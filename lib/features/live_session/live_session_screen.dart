import 'dart:async';

import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/features/live_session/widgets/feedback_cards.dart';
import 'package:ai_interview/features/live_session/widgets/full_screen_view.dart';
import 'package:ai_interview/features/live_session/widgets/listening_widgets.dart';
import 'package:ai_interview/features/live_session/widgets/question_and_answer_cards.dart';
import 'package:ai_interview/features/live_session/widgets/status_widgets.dart';
import 'package:ai_interview/features/paywall/paywall_screen.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_providers.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

export 'package:ai_interview/features/live_session/widgets/status_widgets.dart';

class LiveSessionScreen extends ConsumerWidget {
  const LiveSessionScreen({required this.config, super.key});

  final SessionConfig config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = sessionControllerProvider(config);
    final state = ref.watch(provider);
    final actions = ref.read(provider.notifier).engine;
    return PopScope(
      canPop: state.phase == SessionPhase.ended,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (state.mode == PracticeMode.model &&
            state.phase != SessionPhase.review &&
            state.phase != SessionPhase.ended &&
            state.reviewItems.isNotEmpty) {
          await actions.finishSessionReview();
          return;
        }
        final leave = await confirm(
          context,
          title: 'End session?',
          message: 'Your questions, answers and feedback are saved to History.',
          action: 'End',
        );
        if (!leave) return;
        await actions.end();
        if (context.mounted) Navigator.of(context).pop();
      },
      child: LiveSessionView(
        state: state,
        actions: actions,
        initialFullScreen: config.startFullScreen,
      ),
    );
  }
}

/// Pure view of a session, so each state can be widget-tested.
class LiveSessionView extends StatefulWidget {
  const LiveSessionView({
    required this.state,
    required this.actions,
    this.initialFullScreen = false,
    super.key,
  });

  final SessionViewState state;
  final SessionActions actions;
  final bool initialFullScreen;

  @override
  State<LiveSessionView> createState() => _LiveSessionViewState();
}

class _LiveSessionViewState extends State<LiveSessionView>
    with WidgetsBindingObserver {
  final _answerInput = TextEditingController();
  late bool _fullScreen = widget.initialFullScreen;

  bool _paywallOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_fullScreen) _applySystemUiMode(true);
    if (widget.state.paywall) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openPaywall());
    }
  }

  /// Free practice time is only counted while the screen is in the foreground.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => widget.actions
      .setForeground(foreground: state == AppLifecycleState.resumed);

  /// The free minutes are used up: offer Premium. Carry on if the user
  /// subscribes, otherwise end the session.
  Future<void> _openPaywall() async {
    if (_paywallOpen || !mounted) return;
    _paywallOpen = true;
    final premium = await showPaywall(
      context,
      reason: "You've used today's free practice time.",
    );
    _paywallOpen = false;
    if (!mounted) return;
    await widget.actions.paywallClosed(premium: premium);
    if (premium || !mounted) return;
    await widget.actions.end();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_fullScreen) _applySystemUiMode(false);
    _answerInput.dispose();
    super.dispose();
  }

  void _applySystemUiMode(bool fullScreen) {
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        fullScreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  void _setFullScreen(bool value) {
    if (_fullScreen == value) return;
    setState(() => _fullScreen = value);
    _applySystemUiMode(value);
  }

  SessionViewState get s => widget.state;
  SessionActions get a => widget.actions;

  @override
  void didUpdateWidget(LiveSessionView old) {
    super.didUpdateWidget(old);
    if (widget.state.paywall && !old.state.paywall) {
      // Opening a route during a build is not allowed; wait for the frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => _openPaywall());
    }
    if (old.state.phase != SessionPhase.userTurn &&
        s.phase == SessionPhase.userTurn) {
      _answerInput.clear();
    }
    if (_fullScreen &&
        (s.phase == SessionPhase.review || s.phase == SessionPhase.ended)) {
      _fullScreen = false;
      _applySystemUiMode(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_fullScreen &&
        s.mode == PracticeMode.model &&
        s.phase != SessionPhase.review &&
        s.phase != SessionPhase.ended) {
      return FullScreenView(
        state: s,
        actions: a,
        onExit: () => _setFullScreen(false),
      );
    }
    final canAsk =
        (s.phase == SessionPhase.listening ||
            s.phase == SessionPhase.modelAnswerReady ||
            s.phase == SessionPhase.review) &&
        !s.capReached;
    final scheme = Theme.of(context).colorScheme;
    final isModelSessionReview =
        s.mode == PracticeMode.model && s.phase == SessionPhase.review;
    // Buttons, chips and links take the mode's colour (teal for coaching,
    // indigo for model answers).
    final palette = ModePalette.of(context, s.mode);
    final baseTheme = Theme.of(context);
    return Theme(
      data: baseTheme.copyWith(
        colorScheme: scheme.copyWith(
          primary: palette.primary,
          onPrimary: palette.onPrimary,
          primaryContainer: palette.container,
          onPrimaryContainer: palette.onContainer,
          secondaryContainer: palette.container,
          onSecondaryContainer: palette.onContainer,
        ),
      ),
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            s.mode == PracticeMode.coach ? 'Coach' : 'Model answers',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          bottom: (s.freeSecondsLeft != null && !s.premium)
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(34),
                  child: FreeTimeChip(secondsLeft: s.freeSecondsLeft!),
                )
              : null,
          actions: [
            Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width < 380 ? 116 : 180,
                ),
                child: Container(
                  margin: const EdgeInsets.only(right: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: palette.container,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Q ${s.questionsAsked}/${s.questionCap} · '
                    'LLM calls ${s.llmCalls}',
                    key: const Key('usage'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: palette.onContainer),
                  ),
                ),
              ),
            ),
            if (s.mode == PracticeMode.model &&
                s.phase != SessionPhase.review &&
                s.phase != SessionPhase.ended)
              IconButton(
                key: const Key('fullScreenButton'),
                tooltip: 'Full screen',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: const Icon(Icons.fullscreen),
                onPressed: () => _setFullScreen(true),
              ),
            if (s.phase != SessionPhase.ended)
              IconButton(
                tooltip: 'End session',
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                icon: const Icon(Icons.stop_circle_outlined),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
          ],
        ),
        body: Column(
          children: [
            const RehearsalBanner(),
            StatusBar(state: s),
            // Short phones: the status bar already names the step, and the
            // space goes to the answer.
            if (MediaQuery.sizeOf(context).height >= 640) FlowSteps(state: s),
            if (s.mode == PracticeMode.model && s.phase != SessionPhase.ended)
              ResponseStyleBar(state: s, actions: a),
            if (s.audioUnavailable != null && s.input == InputKind.mic)
              InfoStrip(
                icon: Icons.mic_off_outlined,
                text: '${s.audioUnavailable}',
                color: scheme.surfaceContainerHighest,
              ),
            if (s.notice != null)
              InfoStrip(
                icon: Icons.info_outline,
                text: s.notice!,
                color: scheme.secondaryContainer,
                onClose: a.dismissNotice,
              ),
            if (s.error != null)
              InfoStrip(
                key: const Key('error'),
                icon: Icons.error_outline,
                text: s.error!,
                color: scheme.errorContainer,
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  if (isModelSessionReview) ...[
                    SessionReviewSection(state: s, actions: a),
                    ReviewActions(state: s, actions: a),
                  ] else ...[
                    if (s.question != null) QuestionCard(state: s, actions: a),
                    if (s.mode == PracticeMode.model && s.question != null)
                      ModelAnswerCard(state: s, actions: a),
                    if (s.mode == PracticeMode.model &&
                        s.phase == SessionPhase.modelAnswerReady)
                      ModelAnswerActions(state: s, actions: a),
                    if (s.phase == SessionPhase.userTurn)
                      AnswerInputCard(
                        state: s,
                        actions: a,
                        answerController: _answerInput,
                      ),
                    if (s.mode == PracticeMode.coach &&
                        (s.phase == SessionPhase.finishing ||
                            s.phase == SessionPhase.generatingFeedback ||
                            s.phase == SessionPhase.review))
                      AnswerCard(state: s, actions: a),
                    if (s.output.isNotEmpty ||
                        s.phase == SessionPhase.generatingFeedback)
                      if (FeedbackCard.applies(s))
                        FeedbackCard(state: s, actions: a)
                      else
                        OutputCard(state: s, actions: a),
                    if (s.attempts.length > 1)
                      AttemptsCard(state: s, actions: a),
                    if (s.phase == SessionPhase.review)
                      ReviewActions(state: s, actions: a),
                    if (s.phase == SessionPhase.listening)
                      ListeningHelp(state: s, actions: a),
                    if (s.mode == PracticeMode.model &&
                        s.phase == SessionPhase.listening &&
                        s.reviewItems.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            key: const Key('reviewSessionButton'),
                            icon: const Icon(Icons.fact_check_outlined),
                            label: Text(
                              'Review session (${s.reviewItems.length})',
                            ),
                            onPressed: a.finishSessionReview,
                          ),
                        ),
                      ),
                  ],
                  if (s.livePartial.isNotEmpty &&
                      s.phase != SessionPhase.userTurn &&
                      s.phase != SessionPhase.ended)
                    HearingCard(state: s, actions: a),
                  if (s.lines.isNotEmpty &&
                      (s.phase == SessionPhase.listening ||
                          s.phase == SessionPhase.modelAnswerReady ||
                          s.phase == SessionPhase.review))
                    Transcript(state: s, actions: a),
                ],
              ),
            ),
            if (canAsk) QuestionBar(state: s, actions: a),
          ],
        ),
      ),
    );
  }
}
