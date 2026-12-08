import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/features/onboarding/onboarding_screen.dart';
import 'package:ai_interview/features/paywall/paywall_screen.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/app_settings.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Standalone setup route for one mode (`/setup/:mode`).
class PracticeSetupScreen extends StatelessWidget {
  const PracticeSetupScreen({required this.mode, super.key});

  final PracticeMode mode;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(mode.title)),
      body: Column(
        children: [
          const RehearsalBanner(),
          Expanded(child: ModeLaunchpadView(mode: mode)),
        ],
      ),
    );
  }
}

/// Mode launchpad and configuration body, embedded in Home tabs and used by
/// [PracticeSetupScreen].
class ModeLaunchpadView extends ConsumerStatefulWidget {
  const ModeLaunchpadView({
    required this.mode,
    this.headerWidgets = const [],
    this.embedded = false,
    super.key,
  });

  final PracticeMode mode;
  final List<Widget> headerWidgets;
  final bool embedded;

  @override
  ConsumerState<ModeLaunchpadView> createState() => _ModeLaunchpadViewState();
}

class _ModeLaunchpadViewState extends ConsumerState<ModeLaunchpadView> {
  PracticeMode get _mode => widget.mode;
  InputKind _input = InputKind.mic;
  ResponseStyle? _responseStyle;
  bool _startFullScreen = false;
  bool? _cvOnly;
  final _rulesController = TextEditingController();
  bool _rulesSeeded = false;
  int? _lastProfileId;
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
    ref.read(telemetryProvider).event(Events.practiceStarted, {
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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ModePalette.of(context, _mode);

    if (settings == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (profileId == null) {
      if (!widget.embedded) {
        return const EmptyState(
          icon: Icons.person_off_outlined,
          message: 'Select a profile first.',
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          ...widget.headerWidgets,
          _ModeHeader(mode: _mode),
          const SizedBox(height: 14),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: palette.container,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.person_add_alt_1_outlined,
                          color: palette.onContainer,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Create your profile to start practising',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Add your name, target role, and optional CV.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.primary,
                        foregroundColor: palette.onPrimary,
                      ),
                      onPressed: () => context.push(Routes.profiles),
                      icon: const Icon(Icons.person_add_outlined),
                      label: const Text('Create profile'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    if (_lastProfileId != profileId) {
      _lastProfileId = profileId;
      _jobId = null;
      _jobChosen = false;
    }
    final jobs = ref.watch(jobsProvider(profileId)).value ?? const [];
    if (!_jobChosen && jobs.isNotEmpty) {
      _jobId = jobs.first.id;
      _jobChosen = true;
    } else if (_jobId != null && !jobs.any((j) => j.id == _jobId)) {
      _jobId = jobs.firstOrNull?.id;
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
    final hasCustomRules = _rulesController.text.trim().isNotEmpty;

    final tuningSummary =
        '${silence.toStringAsFixed(1)}s pause · ${cap.round()} questions'
        '${hasCustomRules ? ' · Custom rules' : ''}';

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            children: [
              ...widget.headerWidgets,
              _ModeHeader(mode: _mode),
              const SizedBox(height: 14),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Target job',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: () => context.push(Routes.jobs),
                            icon: const Icon(Icons.edit_note_outlined, size: 18),
                            label: const Text('Manage jobs'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      DropdownButtonFormField<int?>(
                        key: ValueKey('job_${profileId}_${jobs.length}_$_jobId'),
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
                              child: Text(
                                j.title,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() {
                          _jobId = v;
                          _jobChosen = true;
                        }),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Input',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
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
                          onSelectionChanged: (s) =>
                              setState(() => _input = s.first),
                        ),
                      ),
                      if (_input == InputKind.mic) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              Icons.volume_up_outlined,
                              size: 15,
                              color: palette.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Keep phone near your speaker. Audio is '
                                'transcribed on-device.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Answer source',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<bool>(
                          key: const Key('groundingToggle'),
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: true,
                              icon: Icon(Icons.fact_check_outlined),
                              label: Text('My real CV'),
                            ),
                            ButtonSegment(
                              value: false,
                              icon: Icon(Icons.auto_awesome_outlined),
                              label: Text('Creative examples'),
                            ),
                          ],
                          selected: {cvOnly},
                          onSelectionChanged: (v) =>
                              setState(() => _cvOnly = v.first),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        cvOnly
                            ? 'Every claim comes from your CV and notes. '
                                  'Nothing is invented, so you can say every '
                                  'word honestly.'
                            : 'The AI may invent believable examples where '
                                  'your CV has gaps. They are for practice '
                                  'only: do not present invented details as '
                                  'your own experience.',
                        key: const Key('groundingHelp'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_mode == PracticeMode.model) ...[
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Answer style',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final style in ResponseStyle.values)
                              ChoiceChip(
                                avatar: Icon(_styleIcon(style), size: 16),
                                label: Text(style.label),
                                selected: responseStyle == style,
                                selectedColor: palette.container,
                                onSelected: (_) =>
                                    setState(() => _responseStyle = style),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: palette.container.withValues(alpha: 0.45),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.info_outline,
                                size: 16,
                                color: palette.primary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  responseStyle.description,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: Icon(
                          Icons.fullscreen,
                          color: palette.primary,
                        ),
                        title: const Text('Start in full screen'),
                        subtitle: const Text(
                          'Only the listening status, the answer and the '
                          'Next question button',
                        ),
                        value: _startFullScreen,
                        onChanged: (v) => setState(() => _startFullScreen = v),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Theme(
                  data: theme.copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    key: Key('advancedTuning_${_mode.name}'),
                    leading: Icon(Icons.tune, color: palette.primary),
                    title: Text(
                      'Advanced tuning',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      tuningSummary,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      if (_input == InputKind.mic) ...[
                        ListTile(
                          contentPadding: EdgeInsets.zero,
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
                            contentPadding: EdgeInsets.zero,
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
                            trailing: Text('${answerEnd.toStringAsFixed(1)} s'),
                          ),
                      ],
                      ListTile(
                        contentPadding: EdgeInsets.zero,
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
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('customInstructionsField'),
                        controller: _rulesController,
                        minLines: 2,
                        maxLines: 5,
                        textInputAction: TextInputAction.newline,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText:
                              'Custom prompt / response rules (optional)',
                          hintText:
                              'e.g. Answer in simple conversational English, '
                              'highlight my 5 years of backend work…',
                          border: OutlineInputBorder(),
                          alignLabelWithHint: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          bottom: !widget.embedded,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(
              color: theme.scaffoldBackgroundColor,
              border: Border(
                top: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.7),
                ),
              ),
            ),
            child: FilledButton.icon(
              key: Key('startSession_${_mode.name}'),
              style: FilledButton.styleFrom(
                backgroundColor: palette.primary,
                foregroundColor: palette.onPrimary,
                minimumSize: const Size.fromHeight(52),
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
      ],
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
    PracticeMode.coach => ['Hear Q', 'Speak aloud', '1–10 Score'],
    PracticeMode.model => ['Hear Q', 'CV answer', 'Refine & save'],
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = ModePalette.of(context, mode);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: palette.gradient,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: palette.primary.withValues(alpha: 0.22),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(mode.icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mode.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      palette.tagline,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            mode.pitch,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: Colors.white.withValues(alpha: 0.94),
              height: 1.35,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final (i, step) in _steps.indexed) ...[
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Text(
                            '${i + 1}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: palette.gradient.first,
                              fontWeight: FontWeight.w800,
                              fontSize: 10,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            step,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (i < _steps.length - 1)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: Colors.white.withValues(alpha: 0.7),
                    ),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
