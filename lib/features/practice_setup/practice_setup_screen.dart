import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/features/onboarding/onboarding_screen.dart';
import 'package:ai_interview/features/paywall/paywall_screen.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Setup for one mode. Each mode has its own entry on the home screen and
/// shows only the options that apply to it.
class PracticeSetupScreen extends ConsumerStatefulWidget {
  const new({required this.mode, super.key});

  final PracticeMode mode;

  @override
  ConsumerState<PracticeSetupScreen> createState() =>
      _PracticeSetupScreenState();
}

class _PracticeSetupScreenState extends ConsumerState<PracticeSetupScreen> {
  PracticeMode get _mode => widget.mode;
  InputKind _input = InputKind.mic;
  ResponseStyle? _responseStyle;
  bool _startFullScreen = false;
  bool? _cvOnly;
  final _rulesController = TextEditingController();
  bool _rulesSeeded = false;
  int? _jobId;
  bool _jobChosen = false;
  double? _silence;
  double? _answerEnd;
  double? _cap;

  @override
  void dispose() {
    _rulesController.dispose();
    super.dispose();
  }

  Future<void> _start(AppSettings s, int profileId) async {
    final silenceMs = (_silence ?? s.silenceWindowMs / 1000) * 1000;
    final answerEndMs = (_answerEnd ?? s.answerEndSilenceMs / 1000) * 1000;
    final cap = (_cap ?? s.questionCap.toDouble()).round();
    final responseStyle = _responseStyle ?? s.responseStyle;
    final cvOnly = _cvOnly ?? s.cvOnly;
    final customInstructions = _rulesController.text.trim();
    await ref
        .read(settingsProvider.notifier)
        .save(
          s.copyWith(
            silenceWindowMs: silenceMs.round(),
            answerEndSilenceMs: answerEndMs.round(),
            questionCap: cap,
            responseStyle: responseStyle,
            customInstructions: customInstructions,
            cvOnly: cvOnly,
          ),
        );
    if (!mounted) return;
    ref.read(telemetryProvider).event('session_start', {
      'mode': _mode.name,
      'input': _input.name,
      'cv_only': cvOnly ? 1 : 0,
    });
    // A free user with no time left today goes to the paywall, not into a
    // session that could not get any answers.
    try {
      await ref
          .read(entitlementProvider.notifier)
          .refresh()
          .timeout(const Duration(seconds: 4));
    } on Object {
      // Offline: let the session itself report it.
    }
    if (!mounted) return;
    if (ref.read(entitlementProvider).value?.exhausted ?? false) {
      final premium = await showPaywall(
        context,
        reason:
            "You've used today's free practice time. It resets at midnight.",
      );
      if (!premium || !mounted) return;
    }
    await context.push(
      Routes.liveSession,
      extra: SessionConfig(
        profileId: profileId,
        jobId: _jobId,
        mode: _mode,
        input: _input,
        questionCap: cap,
        responseStyle: responseStyle,
        customInstructions: customInstructions,
        cvOnly: cvOnly,
        startFullScreen: _mode == PracticeMode.model && _startFullScreen,
        buildStoryBank: true,
        silenceWindow: Duration(milliseconds: silenceMs.round()),
        answerEndSilence: Duration(milliseconds: answerEndMs.round()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profileId = ref.watch(activeProfileIdProvider);
    final settings = ref.watch(settingsProvider).value;
    if (profileId == null || settings == null) {
      return Scaffold(
        appBar: AppBar(title: Text(_mode.title)),
        body: const EmptyState(
          icon: Icons.person_off_outlined,
          message: 'Select a profile first.',
        ),
      );
    }
    final jobs = ref.watch(jobsProvider(profileId)).value ?? const [];
    if (!_jobChosen && jobs.isNotEmpty) {
      _jobId = jobs.first.id;
      _jobChosen = true;
    }
    if (!_rulesSeeded) {
      _rulesController.text = settings.customInstructions;
      _rulesSeeded = true;
    }
    final silence = _silence ?? settings.silenceWindowMs / 1000;
    final answerEnd = _answerEnd ?? settings.answerEndSilenceMs / 1000;
    final cap = _cap ?? settings.questionCap.toDouble();
    final responseStyle = _responseStyle ?? settings.responseStyle;
    final cvOnly = _cvOnly ?? settings.cvOnly;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(_mode.title)),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          decoration: BoxDecoration(
            color: scheme.surface,
            border: Border(top: BorderSide(color: scheme.outlineVariant)),
          ),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              textStyle: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Start session'),
            onPressed: () => _start(settings, profileId),
          ),
        ),
      ),
      body: Column(
        children: [
          const RehearsalBanner(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 28),
              children: [
                _ModeHeader(mode: _mode),
                if (_mode == PracticeMode.model)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Card(
                      margin: const EdgeInsets.only(top: 8),
                      child: SwitchListTile(
                        secondary: const Icon(Icons.fullscreen),
                        title: const Text('Start in full screen'),
                        subtitle: const Text(
                          'Only the listening status, the answer and the '
                          'Next question button',
                        ),
                        value: _startFullScreen,
                        onChanged: (v) => setState(() => _startFullScreen = v),
                      ),
                    ),
                  ),
                if (_mode == PracticeMode.model) ...[
                const SectionHeader('Answer style'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final style in ResponseStyle.values)
                                ChoiceChip(
                                  avatar: Icon(_styleIcon(style), size: 16),
                                  label: Text(style.label),
                                  selected: responseStyle == style,
                                  onSelected: (_) =>
                                      setState(() => _responseStyle = style),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 16,
                                color: scheme.primary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  responseStyle.description,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SectionHeader('Details'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: SwitchListTile(
                      key: const Key('cvOnlySwitch'),
                      secondary: const Icon(Icons.fact_check_outlined),
                      title: const Text('Only use facts from my CV'),
                      subtitle: Text(
                        cvOnly
                            ? 'On: no invented details. Answers stay '
                                  'plainer where your CV is thin.'
                            : 'Off: the AI may invent believable details '
                                  'where your CV has gaps, so every answer '
                                  'is strong. Check that anything invented '
                                  'is true for you before using it in a '
                                  'real interview.',
                      ),
                      value: cvOnly,
                      onChanged: (v) => setState(() => _cvOnly = v),
                    ),
                  ),
                ),
                ],
                const SectionHeader('Your rules for the AI'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            key: const Key('customInstructionsField'),
                            controller: _rulesController,
                            minLines: 2,
                            maxLines: 5,
                            textInputAction: TextInputAction.newline,
                            decoration: const InputDecoration(
                              labelText:
                                  'Custom prompt / response rules (optional)',
                              hintText: 'e.g. Answer in simple conversational English, highlight my 5 years of backend work, mention trade-offs clearly…',
                              border: OutlineInputBorder(),
                              alignLabelWithHint: true,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(Icons.tune, size: 15, color: scheme.primary),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Applied to every question in this session and saved as your default.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SectionHeader('Job description'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: DropdownButtonFormField<int?>(
                    initialValue: _jobId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(
                        child: Text('None (use target role only)'),
                      ),
                      for (final j in jobs)
                        DropdownMenuItem(
                          value: j.id,
                          child: Text(j.title, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      _jobId = v;
                      _jobChosen = true;
                    }),
                  ),
                ),
                const SectionHeader('Input'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SegmentedButton<InputKind>(
                    segments: const [
                      ButtonSegment(
                        value: InputKind.mic,
                        icon: Icon(Icons.mic_none),
                        label: Text('Listen (mic)'),
                      ),
                      ButtonSegment(
                        value: InputKind.typed,
                        icon: Icon(Icons.keyboard_outlined),
                        label: Text('Type'),
                      ),
                    ],
                    selected: {_input},
                    onSelectionChanged: (s) => setState(() => _input = s.first),
                  ),
                ),
                if (_input == InputKind.mic) ...[
                  const SectionHeader('Listening'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Column(
                        children: [
                          ListTile(
                            title: const Text('Pause that ends a sentence'),
                            subtitle: Slider(
                              value: silence,
                              min: 0.4,
                              max: 2,
                              divisions: 16,
                              label: '${silence.toStringAsFixed(1)} s',
                              onChanged: (v) => setState(() {
                                _silence = v;
                                if (answerEnd < v + 0.5) _answerEnd = v + 0.5;
                              }),
                            ),
                            trailing: Text('${silence.toStringAsFixed(1)} s'),
                          ),
                          if (_mode == PracticeMode.coach)
                            ListTile(
                              title: const Text('Pause that ends your answer'),
                              subtitle: Slider(
                                value: answerEnd.clamp(silence + 0.5, 8),
                                min: 1.5,
                                max: 8,
                                divisions: 26,
                                label: '${answerEnd.toStringAsFixed(1)} s',
                                onChanged: (v) => setState(
                                  () => _answerEnd = v < silence + 0.5
                                      ? silence + 0.5
                                      : v,
                                ),
                              ),
                              trailing: Text(
                                '${answerEnd.toStringAsFixed(1)} s',
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SectionHeader('Limits'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          title: const Text('Questions per session'),
                          subtitle: Slider(
                            value: cap.clamp(1, 50),
                            min: 1,
                            max: 50,
                            divisions: 49,
                            label: '${cap.round()}',
                            onChanged: (v) => setState(() => _cap = v),
                          ),
                          trailing: Text('${cap.round()}'),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                          child: Text(
                            _mode == PracticeMode.coach
                                ? 'Each answer you give is coached once.'
                                : 'Each question gets one model answer.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_input == InputKind.mic)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Text(
                      'Place the phone near your computer speaker. Speech is '
                      'transcribed on this phone; audio is not uploaded or '
                      'saved.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static IconData _styleIcon(ResponseStyle s) => switch (s) {
    ResponseStyle.brief => Icons.short_text,
    ResponseStyle.short => Icons.notes_outlined,
    ResponseStyle.longParagraphs => Icons.subject,
    ResponseStyle.bullets => Icons.format_list_bulleted,
    ResponseStyle.star => Icons.star_outline,
    ResponseStyle.outline => Icons.list_alt_outlined,
  };
}

class _ModeHeader extends StatelessWidget {
  const _ModeHeader({required this.mode});

  final PracticeMode mode;

  List<String> get _steps => switch (mode) {
    PracticeMode.coach => [
      'Hear the question',
      'Answer it out loud',
      'Get scored feedback and retry',
    ],
    PracticeMode.model => [
      'Hear the question',
      'Get an answer built from your CV',
      'Refine it, save it, practise it',
    ],
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Card(
        margin: EdgeInsets.zero,
        color: scheme.primaryContainer.withValues(alpha: 0.6),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(mode.icon, color: scheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(mode.pitch, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final (i, step) in _steps.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 11,
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                        child: Text(
                          '${i + 1}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(step, style: theme.textTheme.labelLarge),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
