import 'dart:async';

import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/features/paywall/paywall_screen.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_providers.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/session/turn_assigner.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  final _questionInput = TextEditingController();
  final _answerInput = TextEditingController();
  late bool _fullScreen = widget.initialFullScreen;
  double _teleprompterScale = 1;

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
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      widget.actions.setForeground(
        foreground: state == AppLifecycleState.resumed,
      );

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
    _questionInput.dispose();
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
      return _buildFullScreenScaffold(context);
    }
    final canAsk =
        (s.phase == SessionPhase.listening ||
            s.phase == SessionPhase.modelAnswerReady ||
            s.phase == SessionPhase.review) &&
        !s.capReached;
    final scheme = Theme.of(context).colorScheme;
    final isModelSessionReview =
        s.mode == PracticeMode.model && s.phase == SessionPhase.review;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          s.mode == PracticeMode.coach ? 'Coach mode' : 'Model-answer mode',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        bottom: (s.freeSecondsLeft != null && !s.premium)
            ? PreferredSize(
                preferredSize: const Size.fromHeight(34),
                child: _FreeTimeChip(secondsLeft: s.freeSecondsLeft!),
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
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Q ${s.questionsAsked}/${s.questionCap} · '
                  'LLM calls ${s.llmCalls}',
                  key: const Key('usage'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                  ),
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
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              icon: const Icon(Icons.fullscreen),
              onPressed: () => _setFullScreen(true),
            ),
          if (s.phase != SessionPhase.ended)
            IconButton(
              tooltip: 'End session',
              visualDensity: VisualDensity.compact,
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
          FlowSteps(state: s),
          if (s.mode == PracticeMode.model && s.phase != SessionPhase.ended)
            _responseStyleBar(context),
          if (s.audioUnavailable != null && s.input == InputKind.mic)
            _InfoStrip(
              icon: Icons.mic_off_outlined,
              text: '${s.audioUnavailable}',
              color: scheme.surfaceContainerHighest,
            ),
          if (s.notice != null)
            _InfoStrip(
              icon: Icons.info_outline,
              text: s.notice!,
              color: scheme.secondaryContainer,
              onClose: a.dismissNotice,
            ),
          if (s.error != null)
            _InfoStrip(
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
                  _sessionReviewSection(context),
                  _reviewActions(),
                ] else ...[
                  if (s.question != null) _questionCard(context),
                  if (s.mode == PracticeMode.model && s.question != null)
                    _modelAnswerCard(context),
                  if (s.mode == PracticeMode.model &&
                      s.phase == SessionPhase.modelAnswerReady)
                    _modelAnswerActions(),
                  if (s.phase == SessionPhase.userTurn)
                    _answerInputCard(context),
                  if (s.mode == PracticeMode.coach &&
                      (s.phase == SessionPhase.finishing ||
                          s.phase == SessionPhase.generatingFeedback ||
                          s.phase == SessionPhase.review))
                    _answerCard(context),
                  if (s.output.isNotEmpty ||
                      s.phase == SessionPhase.generatingFeedback)
                    _outputCard(context),
                  if (s.attempts.length > 1) _attemptsCard(context),
                  if (s.phase == SessionPhase.review) _reviewActions(),
                  if (s.phase == SessionPhase.listening)
                    _listeningHelp(context),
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
                  _hearingCard(context),
                if (s.lines.isNotEmpty &&
                    (s.phase == SessionPhase.listening ||
                        s.phase == SessionPhase.modelAnswerReady ||
                        s.phase == SessionPhase.review))
                  _transcript(context),
              ],
            ),
          ),
          if (canAsk) _questionBar(context),
        ],
      ),
    );
  }

  Widget _buildFullScreenScaffold(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ModePalette.of(context, s.mode);
    final hasModelAnswer =
        s.phase == SessionPhase.generatingModelAnswer ||
        s.phase == SessionPhase.modelAnswerReady ||
        s.modelAnswer.isNotEmpty;
    final baseFontSize = theme.textTheme.titleLarge?.fontSize ?? 22;
    return Scaffold(
      key: const Key('fullScreenView'),
      body: SafeArea(
        child: Column(
          children: [
            const RehearsalBanner(),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Expanded(child: StatusBar(state: s)),
                  IconButton(
                    key: const Key('fontSmallerButton'),
                    tooltip: 'Smaller text',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.text_decrease),
                    onPressed: _teleprompterScale <= 0.85
                        ? null
                        : () => setState(
                            () => _teleprompterScale =
                                (_teleprompterScale - 0.1).clamp(0.8, 1.5),
                          ),
                  ),
                  IconButton(
                    key: const Key('fontLargerButton'),
                    tooltip: 'Larger text',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.text_increase),
                    onPressed: _teleprompterScale >= 1.45
                        ? null
                        : () => setState(
                            () => _teleprompterScale =
                                (_teleprompterScale + 0.1).clamp(0.8, 1.5),
                          ),
                  ),
                  IconButton(
                    key: const Key('exitFullScreenButton'),
                    tooltip: 'Exit full screen',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.fullscreen_exit),
                    onPressed: () => _setFullScreen(false),
                  ),
                ],
              ),
            ),
            if (s.notice != null)
              _InfoStrip(
                icon: Icons.info_outline,
                text: s.notice!,
                color: scheme.secondaryContainer,
                onClose: a.dismissNotice,
              ),
            if (s.error != null)
              _InfoStrip(
                key: const Key('error'),
                icon: Icons.error_outline,
                text: s.error!,
                color: scheme.errorContainer,
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: hasModelAnswer
                    ? Card(
                        key: const Key('modelAnswerCard'),
                        margin: EdgeInsets.zero,
                        color: palette.container.withValues(alpha: 0.4),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                          side: BorderSide(
                            color: palette.border.withValues(alpha: 0.6),
                          ),
                        ),
                        child: SizedBox.expand(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(22),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (s.question != null) ...[
                                  Text(
                                    s.question!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                ],
                                SelectableText(
                                  s.modelAnswer.isEmpty ? '…' : s.modelAnswer,
                                  key: const Key('modelAnswerText'),
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontSize: baseFontSize * _teleprompterScale,
                                    height: 1.55,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PulseIcon(
                                icon: s.usesMic
                                    ? Icons.hearing
                                    : Icons.keyboard_outlined,
                                active: s.usesMic,
                                color: scheme.primary,
                                background: scheme.primaryContainer,
                              ),
                              const SizedBox(height: 16),
                              if (s.livePartial.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: Text(
                                    s.livePartial,
                                    key: const Key('hearingText'),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.titleLarge?.copyWith(
                                      height: 1.4,
                                    ),
                                  ),
                                )
                              else if (s.lines
                                  .where((l) => l.speaker == Speaker.interviewer)
                                  .isNotEmpty) ...[
                                Text(
                                  s.usesMic
                                      ? 'Listening for the next question…'
                                      : 'Waiting for a question…',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                  ),
                                  child: Text(
                                    '"${s.lines.where((l) => l.speaker == Speaker.interviewer).last.text}"',
                                    textAlign: TextAlign.center,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      color: scheme.onSurface,
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                                ),
                              ] else
                                Text(
                                  s.usesMic
                                      ? 'Listening for the next question…'
                                      : 'Waiting for a question…',
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              if (s.usesMic && !s.capReached) ...[
                                const SizedBox(height: 20),
                                FilledButton.tonalIcon(
                                  key: const Key('treatAsQuestion'),
                                  icon: const Icon(Icons.help_outline),
                                  label: const Text('Treat as question'),
                                  onPressed: a.treatAsQuestion,
                                ),
                                const SizedBox(height: 8),
                                TextButton.icon(
                                  key: const Key('restartMicFullScreen'),
                                  icon: const Icon(Icons.restart_alt),
                                  label: const Text(
                                    'Not transcribing? Restart mic',
                                  ),
                                  onPressed: a.restartListening,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Row(
                children: [
                  if (s.canRetryLlm) ...[
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 56),
                      ),
                      onPressed: a.retryLlm,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('nextButton'),
                      icon: const Icon(Icons.skip_next),
                      label: const Text('Next question'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(56),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        textStyle: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: a.nextQuestion,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _responseStyleBar(BuildContext context) {
    final palette = ModePalette.of(context, s.mode);
    return SingleChildScrollView(
      key: const Key('responseStyleBar'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Row(
        children: [
          for (final style in ResponseStyle.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                key: Key('style_${style.name}'),
                label: Text(style.label),
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                selected: s.responseStyle == style,
                selectedColor: palette.container,
                onSelected: (_) => a.setResponseStyle(style),
                visualDensity: VisualDensity.compact,
              ),
            ),
        ],
      ),
    );
  }

  Widget _sessionReviewSection(BuildContext context) {
    final items = s.reviewItems.isNotEmpty
        ? s.reviewItems
        : [
            if (s.question != null)
              QuestionReviewItem(
                question: s.question!,
                modelAnswer: s.modelAnswer,
              ),
          ];
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'No questions answered in this session yet.',
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    return Column(
      key: const Key('sessionReviewSection'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(
            'Session review (${items.length} '
            '${items.length == 1 ? 'question' : 'questions'})',
            style: theme.textTheme.titleMedium,
          ),
        ),
        for (var i = 0; i < items.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.format_quote, size: 18, color: scheme.primary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Question ${i + 1}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(items[i].question, style: theme.textTheme.titleMedium),
                  if (items[i].modelAnswer.isNotEmpty) ...[
                    const Divider(height: 20),
                    Row(
                      children: [
                        Icon(
                          Icons.auto_awesome,
                          size: 16,
                          color: scheme.tertiary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Model answer',
                            style: theme.textTheme.labelLarge,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SelectableText(
                      items[i].modelAnswer,
                      style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _questionCard(BuildContext context) {
    final palette = ModePalette.of(context, s.mode);
    return Card(
      key: const Key('questionCard'),
      color: palette.container,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.border.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.format_quote,
                  size: 18,
                  color: palette.onContainer,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.attemptNo > 1
                        ? 'Question · attempt ${s.attemptNo}'
                        : 'Question',
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: palette.onContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              s.question!,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(color: palette.onContainer, height: 1.25),
            ),
            if (s.heardQuestion != null) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.spellcheck,
                    size: 16,
                    color: palette.onContainer,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Understood as: ${s.heardQuestion}',
                      key: const Key('heardQuestion'),
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: palette.onContainer,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _modelAnswerCard(BuildContext context) {
    final generating = s.phase == SessionPhase.generatingModelAnswer;
    if (s.modelAnswer.isEmpty && !generating) return const SizedBox.shrink();
    final palette = ModePalette.of(context, s.mode);
    final theme = Theme.of(context);
    return Card(
      key: const Key('modelAnswerCard'),
      color: palette.container.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.border.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: palette.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Model answer',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (!generating && s.modelAnswer.isNotEmpty)
                  IconButton(
                    key: const Key('saveAnswerButton'),
                    tooltip: s.answerSaved
                        ? 'Saved to this job'
                        : 'Save to answer library',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      s.answerSaved ? Icons.bookmark : Icons.bookmark_outline,
                      size: 18,
                    ),
                    onPressed: s.answerSaved
                        ? null
                        : () async {
                            await a.saveModelAnswer();
                            if (context.mounted) {
                              showSnack(context, 'Saved to answer library');
                            }
                          },
                  ),
                if (!generating && s.modelAnswer.isNotEmpty)
                  IconButton(
                    tooltip: 'Copy answer',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    onPressed: () {
                      unawaited(
                        Clipboard.setData(ClipboardData(text: s.modelAnswer)),
                      );
                      showSnack(context, 'Model answer copied');
                    },
                  ),
                if (!generating)
                  TextButton(
                    onPressed: a.toggleModelAnswer,
                    child: Text(s.modelAnswerVisible ? 'Hide' : 'Show'),
                  ),
              ],
            ),
            if (s.modelAnswerVisible || generating) ...[
              const SizedBox(height: 6),
              SelectableText(
                s.modelAnswer.isEmpty ? '…' : s.modelAnswer,
                key: const Key('modelAnswerText'),
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _modelAnswerActions() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (s.canRetryLlm)
          FilledButton.icon(
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
            onPressed: a.retryLlm,
          ),
        FilledButton.icon(
          key: const Key('nextButton'),
          icon: const Icon(Icons.skip_next),
          label: const Text('Next question'),
          onPressed: a.nextQuestion,
        ),
        if (s.question != null)
          FilledButton.tonalIcon(
            key: const Key('retryButton'),
            icon: const Icon(Icons.replay),
            label: const Text('Retry question'),
            onPressed: a.retry,
          ),
        OutlinedButton.icon(
          key: const Key('reviewSessionButton'),
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Review session'),
          onPressed: a.finishSessionReview,
        ),
        if (s.modelAnswer.trim().isNotEmpty)
          Wrap(
            key: const Key('refineBar'),
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final r in AnswerRefinement.values)
                ActionChip(
                  key: Key('refine_${r.name}'),
                  avatar: const Icon(Icons.tune, size: 16),
                  label: Text(r.label),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => a.refineModelAnswer(r),
                ),
            ],
          ),
      ],
    ),
  );

  Widget _answerInputCard(BuildContext context) {
    final theme = Theme.of(context);
    final palette = ModePalette.of(context, s.mode);
    if (s.usesMic) {
      final secs = s.turnElapsed.inSeconds;
      final live = [
        s.answerText,
        s.livePartial,
      ].where((t) => t.isNotEmpty).join(' ');
      return Card(
        key: const Key('yourTurnCard'),
        color: palette.primary,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              PulseIcon(
                icon: Icons.mic,
                active: true,
                color: palette.onPrimary,
                background: palette.onPrimary.withValues(alpha: 0.18),
              ),
              const SizedBox(height: 12),
              Text(
                s.mode == PracticeMode.model
                    ? 'Your turn. Say the answer aloud.'
                    : 'Your turn. Pause the video and answer.',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: palette.onPrimary,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: palette.onPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 8),
              LevelMeter(levelDb: s.levelDb, color: palette.onPrimary),
              if (live.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.onPrimary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    live,
                    key: const Key('liveAnswer'),
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: palette.onPrimary,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.tonal(
                key: const Key('doneButton'),
                onPressed: a.finishAnswer,
                child: const Text("I'm done"),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      key: const Key('yourTurnCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Your answer', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            TextField(
              key: const Key('answerField'),
              controller: _answerInput,
              minLines: 4,
              maxLines: 12,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Type your answer as you would say it',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => a.submitTypedAnswer(_answerInput.text),
              child: const Text('Submit answer'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _answerCard(BuildContext context) {
    final last = s.attempts.isEmpty ? null : s.attempts.last.metrics;
    return Card(
      key: const Key('answerCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.person_outline, size: 18),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.mode == PracticeMode.model
                        ? 'Your delivery'
                        : 'Your answer',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              s.answerText.isEmpty ? '…' : s.answerText,
              style: Theme.of(context).textTheme.bodyLarge
                  ?.copyWith(height: 1.4),
            ),
            if (last != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  Chip(
                    avatar: const Icon(Icons.notes, size: 16),
                    label: Text('${last.wordCount} words'),
                  ),
                  if (last.wordsPerMinute != null)
                    Chip(
                      avatar: const Icon(Icons.speed, size: 16),
                      label: Text('${last.wordsPerMinute} wpm'),
                    ),
                  Chip(
                    avatar: const Icon(Icons.graphic_eq, size: 16),
                    label: Text('${last.fillerCount} fillers'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  static final _scorePattern = RegExp(
    r'Score:\s*(\d+(?:\.\d+)?)\s*/\s*10',
    caseSensitive: false,
  );

  Widget _outputCard(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final match = _scorePattern.firstMatch(s.output);
    final score = match == null ? null : double.tryParse(match.group(1)!);
    final body = match == null
        ? s.output
        : s.output.replaceFirst(match.group(0)!, '').trimLeft();
    return Card(
      key: const Key('outputCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.insights, size: 18, color: scheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.mode == PracticeMode.coach
                        ? 'Feedback'
                        : 'Delivery check',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (score != null) ScoreBadge(score: score),
              ],
            ),
            const SizedBox(height: 8),
            SelectableText(
              body.isEmpty ? '…' : body,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
            ),
          ],
        ),
      ),
    );
  }

  Widget _attemptsCard(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Attempts', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 4),
          for (final at in s.attempts)
            Text(
              '#${at.attemptNo}: ${at.metrics.wordCount} words'
              '${at.metrics.wordsPerMinute == null ? '' : ', ${at.metrics.wordsPerMinute} wpm'}'
              ', ${at.metrics.fillerCount} fillers',
            ),
        ],
      ),
    ),
  );

  Widget _reviewActions() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (s.canRetryLlm)
          FilledButton.icon(
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
            onPressed: a.retryLlm,
          ),
        if (s.question != null)
          FilledButton.tonalIcon(
            key: const Key('retryButton'),
            icon: const Icon(Icons.replay),
            label: const Text('Retry question'),
            onPressed: a.retry,
          ),
        OutlinedButton.icon(
          key: const Key('nextButton'),
          icon: const Icon(Icons.skip_next),
          label: const Text('Next question'),
          onPressed: a.nextQuestion,
        ),
      ],
    ),
  );

  Widget _hearingCard(BuildContext context) => Card(
    key: const Key('hearingCard'),
    child: ListTile(
      leading: const Icon(Icons.hearing),
      title: Text(s.livePartial, key: const Key('hearingText')),
      subtitle: const Text('Hearing…'),
    ),
  );

  Widget _listeningHelp(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      color: scheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                s.usesMic ? Icons.spatial_audio_off : Icons.keyboard_outlined,
                size: 20,
                color: scheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.usesMic
                        ? 'Play the interview. When a question is detected you '
                              'will hear a chime. Missed one? Tap "Treat as '
                              'question" or type it below.'
                        : 'Type an interview question below to practise.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                  if (s.usesMic)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        key: const Key('restartMic'),
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.restart_alt, size: 18),
                        label: const Text('Not transcribing? Restart mic'),
                        onPressed: a.restartListening,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _transcript(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Text('Transcript', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        for (final line in s.lines.reversed.take(12))
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: line.speaker == Speaker.user
                  ? scheme.primaryContainer.withValues(alpha: 0.35)
                  : scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 2,
              ),
              leading: Icon(
                line.speaker == Speaker.user
                    ? Icons.person_outline
                    : Icons.record_voice_over_outlined,
                size: 20,
                color: line.speaker == Speaker.user
                    ? scheme.primary
                    : scheme.onSurfaceVariant,
              ),
              title: Text(line.text),
              trailing: line.speaker == Speaker.interviewer && !s.capReached
                  ? IconButton(
                      tooltip: 'Treat this as a question',
                      icon: const Icon(Icons.help_outline),
                      onPressed: () => a.treatAsQuestion(line.text),
                    )
                  : null,
            ),
          ),
      ],
    );
  }

  Widget _questionBar(BuildContext context) => SafeArea(
    child: Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        children: [
          if (s.usesMic) ...[
            Flexible(
              child: FilledButton.tonal(
                key: const Key('treatAsQuestion'),
                onPressed: a.treatAsQuestion,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                ),
                child: const Text(
                  'Treat as question',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            flex: 2,
            child: TextField(
              key: const Key('questionField'),
              controller: _questionInput,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: _sendQuestion,
              decoration: InputDecoration(
                hintText: 'Type a question',
                isDense: true,
                suffixIcon: IconButton(
                  tooltip: 'Ask',
                  icon: const Icon(Icons.send),
                  onPressed: () => _sendQuestion(_questionInput.text),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  void _sendQuestion(String text) {
    if (text.trim().isEmpty) return;
    unawaited(a.submitTypedQuestion(text));
    _questionInput.clear();
  }
}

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
        style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: semantic.foreground,
          fontWeight: FontWeight.w700,
        ),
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

class _InfoStrip extends StatelessWidget {
  const _InfoStrip({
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
class _FreeTimeChip extends StatelessWidget {
  const _FreeTimeChip({required this.secondsLeft});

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
                style: Theme.of(
                  context,
                ).textTheme.labelMedium?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
