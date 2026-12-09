import 'dart:async';
import 'dart:io' show Platform;

import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/billing/billing_providers.dart';
import 'package:ai_interview/billing/entitlement.dart';
import 'package:ai_interview/billing/store_info.dart';
import 'package:ai_interview/features/common/ai_consent.dart';
import 'package:ai_interview/features/common/widgets.dart';
import 'package:ai_interview/features/paywall/paywall_screen.dart';
import 'package:ai_interview/llm/llm_client.dart';
import 'package:ai_interview/llm/practice_language.dart';
import 'package:ai_interview/session/session_providers.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:ai_interview/transcription/model_store.dart';
import 'package:ai_interview/transcription/speech_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class SettingsScreen extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: AsyncView(
        value: settings,
        builder: (s) {
          final notifier = ref.read(settingsProvider.notifier);
          return ListView(
            children: [
              const SectionHeader('AI'),
              const ListTile(
                leading: Icon(Icons.cloud_done_outlined),
                title: Text('Built in, no API key needed'),
                subtitle: Text(
                  "Answers come from the app's own AI service. There is "
                  'nothing to set up or choose.',
                ),
              ),
              ListTile(
                leading: const Icon(Icons.format_align_left),
                title: const Text('Response style'),
                subtitle: Text(s.responseStyle.description),
                trailing: DropdownButtonHideUnderline(
                  child: DropdownButton<ResponseStyle>(
                    value: s.responseStyle,
                    onChanged: (v) =>
                        notifier.edit((x) => x.copyWith(responseStyle: v)),
                    items: [
                      for (final style in ResponseStyle.values)
                        DropdownMenuItem(value: style, child: Text(style.label)),
                    ],
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.tune),
                title: const Text('General rules for the model'),
                subtitle: Text(
                  s.customInstructions.trim().isEmpty
                      ? 'Tap to set a custom prompt for how the model answers'
                      : s.customInstructions.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: () => _showCustomRulesDialog(
                  context,
                  initial: s.customInstructions,
                  onSave: (rules) => notifier.edit(
                    (x) => x.copyWith(customInstructions: rules),
                  ),
                ),
              ),
              const SectionHeader('Practice language'),
              ListTile(
                key: const Key('practiceLanguage'),
                leading: const Icon(Icons.translate),
                title: const Text('Answers and coaching in'),
                subtitle: Text(
                  s.language.speechSupported
                      ? s.language.nativeName
                      : '${s.language.nativeName}. Speech recognition is '
                            'English only, so type your questions and answers.',
                ),
                trailing: DropdownButton<PracticeLanguage>(
                  key: const Key('practiceLanguageDropdown'),
                  value: s.language,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final l in PracticeLanguage.values)
                      DropdownMenuItem(value: l, child: Text(l.nativeName)),
                  ],
                  onChanged: (l) =>
                      notifier.edit((x) => x.copyWith(language: l)),
                ),
              ),
                            const SectionHeader('Appearance'),
              ListTile(
                title: const Text('Text size'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SegmentedButton<double>(
                    key: const Key('textScale'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0.9, label: Text('S')),
                      ButtonSegment(value: 1, label: Text('M')),
                      ButtonSegment(value: 1.15, label: Text('L')),
                      ButtonSegment(value: 1.3, label: Text('XL')),
                    ],
                    selected: {s.textScale},
                    onSelectionChanged: (v) => notifier
                        .edit((x) => x.copyWith(textScale: v.first)),
                  ),
                ),
              ),
              ListTile(
                title: const Text('Theme'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SegmentedButton<String>(
                    key: const Key('themeMode'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'system', label: Text('System')),
                      ButtonSegment(value: 'light', label: Text('Light')),
                      ButtonSegment(value: 'dark', label: Text('Dark')),
                    ],
                    selected: {s.themeMode},
                    onSelectionChanged: (v) =>
                        notifier.edit((x) => x.copyWith(themeMode: v.first)),
                  ),
                ),
              ),
              SwitchListTile(
                key: const Key('highContrast'),
                title: const Text('High contrast'),
                subtitle: const Text('Stronger colours and outlines'),
                value: s.highContrast,
                onChanged: (v) =>
                    notifier.edit((x) => x.copyWith(highContrast: v)),
              ),
              const SectionHeader('Speech recognition (on-device)'),
              for (final model in speechModels)
                _SpeechModelTile(
                  model: model,
                  selected: s.speechModelId == model.id,
                  onSelect: () =>
                      notifier.edit((x) => x.copyWith(speechModelId: model.id)),
                ),
              ListTile(
                title: const Text('Minimum speech level'),
                subtitle: Slider(
                  value: s.energyThresholdDb.toDouble(),
                  min: -65,
                  max: -25,
                  divisions: 40,
                  label: '${s.energyThresholdDb} dB',
                  onChanged: (v) => notifier.edit(
                    (x) => x.copyWith(energyThresholdDb: v.round()),
                  ),
                ),
                trailing: Text('${s.energyThresholdDb} dB'),
              ),
              ListTile(
                leading: const Icon(Icons.graphic_eq),
                title: const Text('Test transcription with a WAV file'),
                subtitle: const Text(
                  'Runs a recording through speech recognition and question '
                  'detection',
                ),
                onTap: () => context.push(Routes.transcriptionTest),
              ),
              const SectionHeader('Subscription'),
              const _SubscriptionTile(),
              // Apple does not allow unlocking features with codes outside
              // its own purchases (guideline 3.1.1). On iPhone, use App
              // Store offer codes instead.
              if (!Platform.isIOS) const _AccessCodeTile(),
              const SectionHeader('Help'),
              ListTile(
                key: const Key('showGuide'),
                leading: const Icon(Icons.checklist_rounded),
                title: const Text('Getting-started checklist'),
                subtitle: Text(
                  s.guideDismissed
                      ? 'Hidden. Tap to show it on the home screen again'
                      : 'Shown on the home screen until you finish it',
                ),
                onTap: s.guideDismissed
                    ? () async {
                        await notifier.edit(
                          (x) => x.copyWith(guideDismissed: false),
                        );
                        if (context.mounted) {
                          showSnack(context, 'Checklist is back on Home');
                        }
                      }
                    : null,
              ),
              ListTile(
                key: const Key('replayTour'),
                leading: const Icon(Icons.explore_outlined),
                title: const Text('Welcome tour'),
                subtitle: const Text('See how the app works again'),
                onTap: () => context.push(Routes.tour),
              ),
              const SectionHeader('Privacy and data'),
              SwitchListTile(
                key: const Key('crashReportsSwitch'),
                secondary: const Icon(Icons.bug_report_outlined),
                title: const Text('Send anonymous crash reports'),
                subtitle: const Text(
                  'Helps fix problems and see which features are used. '
                  'Never includes your CV, questions or answers.',
                ),
                value: s.crashReports,
                onChanged: (v) =>
                    notifier.edit((x) => x.copyWith(crashReports: v)),
              ),
              SwitchListTile(
                key: const Key('aiConsentSwitch'),
                secondary: const Icon(Icons.cloud_upload_outlined),
                title: const Text('Send my text to the AI'),
                subtitle: const Text(
                  'Your CV, job, questions and answers go to the AI service '
                  'to write answers and feedback. Off: practice stops '
                  'working until you turn it on.',
                ),
                value: s.aiConsent,
                onChanged: (v) async {
                  if (v) {
                    await ensureAiConsent(context, ref);
                  } else {
                    await notifier.edit((x) => x.copyWith(aiConsent: false));
                  }
                },
              ),
              ListTile(
                leading: const Icon(Icons.privacy_tip_outlined),
                title: const Text('Privacy details'),
                onTap: () => context.push(Routes.privacy),
              ),
              ListTile(
                leading: Icon(
                  Icons.delete_forever_outlined,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: const Text('Delete all data'),
                subtitle: const Text(
                  'Profiles, documents, sessions and settings',
                ),
                onTap: () async {
                  final ok = await confirm(
                    context,
                    title: 'Delete everything?',
                    message:
                        'This removes all profiles, documents, job '
                        'descriptions, sessions, transcripts, attempts, '
                        'settings from this phone. Downloaded '
                        'speech models are kept.',
                    action: 'Delete everything',
                  );
                  if (!ok) return;
                  await deleteAllData(ref);
                  if (context.mounted) context.go(Routes.onboarding);
                },
              ),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }
}

class _SpeechModelTile extends ConsumerStatefulWidget {
  const new({
    required this.model,
    required this.selected,
    required this.onSelect,
  });

  final SpeechModel model;
  final bool selected;
  final VoidCallback onSelect;

  @override
  ConsumerState<_SpeechModelTile> createState() => _SpeechModelTileState();
}

class _SpeechModelTileState extends ConsumerState<_SpeechModelTile> {
  bool? _installed;
  double? _progress;
  StreamSubscription<ModelProgress>? _sub;

  ModelStore get _store => ref.read(modelStoreProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  Future<void> _refresh() async {
    final installed = await _store.isInstalled(widget.model);
    if (mounted) setState(() => _installed = installed);
  }

  void _download() {
    setState(() => _progress = 0);
    _sub = _store
        .download(widget.model)
        .listen(
          (p) => setState(() => _progress = p.fraction),
          onError: (Object e) {
            if (!mounted) return;
            setState(() => _progress = null);
            showSnack(context, 'Download failed: $e');
          },
          onDone: () async {
            if (!mounted) return;
            setState(() => _progress = null);
            await _refresh();
          },
        );
  }

  Future<void> _delete() async {
    await _store.delete(widget.model);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final size = formatBytes(widget.model.totalBytes);
    final downloading = _progress != null;
    return ListTile(
      leading: Icon(
        widget.selected ? Icons.radio_button_checked : Icons.radio_button_off,
      ),
      onTap: widget.onSelect,
      title: Text(widget.model.label),
      subtitle: downloading
          ? LinearProgressIndicator(value: _progress)
          : Text(
              _installed == null
                  ? size
                  : _installed!
                  ? '${widget.model.description} Downloaded, checksum verified.'
                  : '${widget.model.description} Not downloaded ($size).',
            ),
      trailing: downloading
          ? null
          : (_installed ?? false)
          ? IconButton(
              tooltip: 'Delete model',
              icon: const Icon(Icons.delete_outline),
              onPressed: _delete,
            )
          : IconButton(
              tooltip: 'Download model',
              icon: const Icon(Icons.download_outlined),
              onPressed: _download,
            ),
    );
  }
}

Future<void> _showCustomRulesDialog(
  BuildContext context, {
  required String initial,
  required Future<void> Function(String) onSave,
}) async {
  final controller = TextEditingController(text: initial);
  final saved = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('General rules for the model'),
      content: SingleChildScrollView(
        child: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText:
                'e.g. Speak in simple conversational English, highlight my 5 years of backend work, mention trade-offs clearly…',
            border: OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        if (initial.trim().isNotEmpty)
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(''),
            child: const Text('Clear'),
          ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (saved != null) await onSave(saved);
}

/// Premium status, with a way to subscribe, manage or restore.
class _SubscriptionTile extends ConsumerWidget {
  const _SubscriptionTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entitlement = ref.watch(entitlementProvider).value;
    final premium = entitlement?.premium ?? false;
    return ListTile(
      key: const Key('subscriptionTile'),
      leading: Icon(
        premium ? Icons.workspace_premium_rounded : Icons.timer_outlined,
      ),
      title: Text(premium ? 'Premium is active' : 'Free plan'),
      subtitle: Text(
        premium
            ? 'Unlimited practice. Tap to manage in ${storeInfo.name}.'
            : 'Free practice is limited each day. Tap to go Premium or '
                  'restore a purchase.',
      ),
      onTap: () async {
        if (premium) {
          await openUrl(context, storeInfo.manageUrl);
          return;
        }
        await showPaywall(context);
        await ref.read(entitlementProvider.notifier).refresh();
      },
    );
  }
}

/// Premium from a coach, bootcamp or university: they hand out a code.
class _AccessCodeTile extends ConsumerWidget {
  const _AccessCodeTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      key: const Key('accessCodeTile'),
      leading: const Icon(Icons.school_outlined),
      title: const Text('Have an access code?'),
      subtitle: const Text(
        'From your coach, bootcamp or university. It unlocks Premium.',
      ),
      onTap: () async {
        final entitlement = await showDialog<Entitlement>(
          context: context,
          builder: (_) => const _AccessCodeDialog(),
        );
        if (entitlement == null || !context.mounted) return;
        ref.read(entitlementProvider.notifier).apply(entitlement);
        ref.read(telemetryProvider).event(Events.codeRedeemed);
        final until = entitlement.premiumUntil;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              until == null
                  ? 'Premium unlocked.'
                  : 'Premium unlocked until ${_date(until)}.',
            ),
          ),
        );
      },
    );
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

class _AccessCodeDialog extends ConsumerStatefulWidget {
  const _AccessCodeDialog();

  @override
  ConsumerState<_AccessCodeDialog> createState() => _AccessCodeDialogState();
}

class _AccessCodeDialogState extends ConsumerState<_AccessCodeDialog> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _redeem() async {
    final code = _controller.text.trim();
    if (code.length < 3) {
      setState(() => _error = 'Enter the code you were given.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final entitlement = await ref.read(usageClientProvider).redeem(code);
      if (mounted) Navigator.of(context).pop(entitlement);
    } on LlmException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.kind == LlmErrorKind.badRequest ? e.message : e.userMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Access code'),
      content: TextField(
        key: const Key('accessCodeField'),
        controller: _controller,
        autofocus: true,
        enabled: !_busy,
        textCapitalization: TextCapitalization.characters,
        decoration: InputDecoration(
          labelText: 'Code',
          errorText: _error,
        ),
        onSubmitted: (_) => _redeem(),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('redeemAccessCode'),
          onPressed: _busy ? null : _redeem,
          child: const Text('Unlock'),
        ),
      ],
    );
  }
}
