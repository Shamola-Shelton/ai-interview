// Bullet lists below split long sentences over adjacent string literals.
// ignore_for_file: no_adjacent_strings_in_list
import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/app/theme.dart';
import 'package:ai_interview/audio/mic_permission.dart';
import 'package:ai_interview/features/common/ai_consent.dart';
import 'package:ai_interview/features/common/rehearsal_banner.dart';
import 'package:ai_interview/session/session_engine.dart';
import 'package:ai_interview/session/session_state.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:ai_interview/telemetry/events.dart';
import 'package:ai_interview/telemetry/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const _tealDeep = Color(0xFF09545C);
const _tealBright = Color(0xFF1BC5B0);

/// The welcome tour: five short steps, ending with the rehearsal notice that
/// must be accepted before the app is used. [replay] shows the same tour
/// again from Settings, without the notice.
class OnboardingScreen extends ConsumerStatefulWidget {
  const new({this.replay = false, super.key});

  final bool replay;

  /// Number of steps in the tour.
  static const steps = 5;

  /// The question a new user answers first: everyone has an answer to it.
  static const firstQuestion = 'Tell me about yourself.';

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pages = PageController();
  int _page = 0;
  bool _acknowledged = false;
  bool _consented = false;
  bool _busy = false;

  /// Result of asking for the microphone; null until asked.
  bool? _micGranted;

  bool get _last => _page == OnboardingScreen.steps - 1;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _goTo(int page) async {
    // Reduced motion: jump instead of sliding.
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(page);
      return;
    }
    await _pages.animateToPage(
      page,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _askMic() async {
    final granted = await ref.read(micPermissionRequestProvider)();
    if (mounted) setState(() => _micGranted = granted);
  }

  Future<void> _finish() async {
    if (widget.replay) {
      context.pop();
      return;
    }
    setState(() => _busy = true);
    ref.read(telemetryProvider).event(Events.onboardingDone, {'next': 'home'});
    await ref
        .read(settingsProvider.notifier)
        .edit(
          (s) => s.copyWith(rehearsalAcknowledged: true, aiConsent: true),
        );
    if (mounted) setState(() => _busy = false);
  }

  /// Straight into one Mode 1 answer with feedback, before any setup: a
  /// profile is made if there is none, and the CV can come later.
  Future<void> _tryFirstQuestion() async {
    final router = GoRouter.of(context);
    final db = ref.read(databaseProvider);
    setState(() => _busy = true);
    ref.read(telemetryProvider).event(Events.onboardingDone, {
      'next': 'first_question',
    });
    final settings = await ref.read(settingsProvider.future);
    final profiles = await db.watchProfiles().first;
    final profileId =
        settings.activeProfileId ??
        profiles.firstOrNull?.id ??
        await db.createProfile(name: 'Me');
    await ref
        .read(settingsProvider.notifier)
        .edit(
          (s) => s.copyWith(
            rehearsalAcknowledged: true,
            aiConsent: true,
            activeProfileId: profileId,
          ),
        );
    if (!mounted) return;
    setState(() => _busy = false);
    router.go(Routes.home);
    await router.push(
      Routes.liveSession,
      extra: SessionConfig(
        profileId: profileId,
        jobId: null,
        mode: PracticeMode.coach,
        input: (_micGranted ?? false) ? InputKind.mic : InputKind.typed,
        questionCap: 3,
        cvOnly: settings.cvOnly,
        silenceWindow: Duration(milliseconds: settings.silenceWindowMs),
        answerEndSilence: Duration(milliseconds: settings.answerEndSilenceMs),
        firstQuestion: OnboardingScreen.firstQuestion,
        language: settings.language,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _acknowledged && _consented;
    final canFinish = widget.replay || (ready && !_busy);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.replay ? 'Welcome tour' : 'Welcome'),
        actions: [
          if (!_last)
            TextButton(
              key: const Key('skipTour'),
              onPressed: () => _goTo(OnboardingScreen.steps - 1),
              child: const Text('Skip'),
            ),
        ],
      ),
      body: Column(
        children: [
          const RehearsalBanner(),
          Expanded(
            child: PageView(
              controller: _pages,
              onPageChanged: (i) => setState(() => _page = i),
              children: [
                const _Step(
                  hero: _Hero(child: _LogoMark()),
                  title: 'AI Interview',
                  body:
                      'Practise any interview out loud, with an AI coach that '
                      'knows your CV and the job you want.',
                  extra: [
                    _Feature(
                      Icons.hearing_outlined,
                      'Hears the questions on your phone',
                    ),
                    _Feature(
                      Icons.record_voice_over_outlined,
                      'Coaches the answers you give',
                    ),
                    _Feature(
                      Icons.auto_awesome_outlined,
                      'Writes strong answers to rehearse',
                    ),
                  ],
                ),
                _Step(
                  hero: const _Hero(icon: Icons.alt_route_rounded),
                  title: 'Two ways to practise',
                  body: 'Pick the one that fits the moment. You can switch '
                      'any time from the home screen.',
                  extra: [
                    for (final mode in PracticeMode.values) ...[
                      ModeIntroCard(mode: mode),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
                _Step(
                  hero: const _Hero(icon: Icons.mic_none_rounded),
                  title: 'How it works',
                  body: 'Pick a practice question, play a mock or recorded '
                      'interview near your phone, or type your own.',
                  extra: [
                    const _Numbered(
                      1,
                      'Speak or play each question — the app turns speech '
                      'into text right on your phone.',
                    ),
                    const _Numbered(
                      2,
                      'You get coaching on your answer, or a model answer '
                      'built from your CV.',
                    ),
                    const _Numbered(
                      3,
                      'Retry, refine and save the answers you like.',
                    ),
                    const SizedBox(height: 8),
                    _MicCard(granted: _micGranted, onAllow: _askMic),
                  ],
                ),
                _Step(
                  hero: const _Hero(icon: Icons.verified_user_outlined),
                  title: 'Private by design',
                  body: 'Your voice never leaves the phone. Only text is '
                      'sent to the AI.',
                  extra: [
                    const _InfoCard(
                      title: 'Stays on your phone',
                      lines: [
                        'Microphone audio. Speech is transcribed on the '
                            'phone with an on-device speech model; audio is '
                            'never uploaded or saved.',
                        'Your documents, transcripts and history, in a local '
                            'database you can delete at any time.',
                      ],
                    ),
                    const _InfoCard(
                      title: 'What is sent to the AI (text only)',
                      lines: [
                        'Your name, target role, CV and notes (or the most '
                            'relevant excerpts), and the job description.',
                        'Each question, and your transcribed answer when you '
                            'ask for feedback.',
                      ],
                      footnote:
                          "Text goes through the app's AI service to hosted "
                          'AI model providers (Google Gemini, with Groq as a '
                          'backup). The service does not store or log what '
                          'you send.',
                    ),
                    const _InfoCard(
                      title: 'Crash reports',
                      lines: [
                        'Anonymous crash reports and usage counts help us '
                            'fix problems. They never include your CV, '
                            'questions, answers or voice. You can turn '
                            'them off in Settings.',
                      ],
                    ),
                    TextButton(
                      onPressed: () => context.push(Routes.privacy),
                      child: const Text('Full privacy details'),
                    ),
                  ],
                ),
                _Step(
                  hero: const _Hero(icon: Icons.rocket_launch_outlined),
                  title: "You're ready",
                  body: 'Try one question now and get feedback in about a '
                      'minute, or go to the home screen and add your CV and '
                      'the job first. Answers use only facts from your CV, '
                      'so adding it makes them about you.',
                  extra: [
                    if (!widget.replay)
                      Card(
                        child: CheckboxListTile(
                          value: _acknowledged,
                          onChanged: (v) =>
                              setState(() => _acknowledged = v ?? false),
                          title: const Text(
                            'I understand this is a rehearsal tool',
                          ),
                          subtitle: const Text(
                            'For practising with recorded or mock '
                            'interviews, not for use during a real one.',
                          ),
                        ),
                      ),
                    if (!widget.replay)
                      Card(
                        child: CheckboxListTile(
                          key: const Key('aiConsentCheckbox'),
                          value: _consented,
                          onChanged: (v) =>
                              setState(() => _consented = v ?? false),
                          title: const Text(AiConsentText.agree),
                          subtitle: const Text(
                            'Your CV, job description, questions and answers '
                            'go to Google Gemini (or Groq as a backup) to '
                            'write the answers. Never your voice. You can '
                            'withdraw this any time in Settings.',
                          ),
                        ),
                      ),
                    if (!widget.replay)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          key: const Key('onboardingPrivacyLink'),
                          onPressed: () => context.push(Routes.privacy),
                          icon: const Icon(
                            Icons.privacy_tip_outlined,
                            size: 18,
                          ),
                          label: const Text('Full privacy details'),
                        ),
                      ),
                    if (!widget.replay && !ready)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Tick both boxes above to continue.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    if (!widget.replay)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: OutlinedButton.icon(
                          key: const Key('tryFirstQuestion'),
                          onPressed: ready && !_busy
                              ? _tryFirstQuestion
                              : null,
                          icon: const Icon(Icons.bolt_outlined),
                          label: const Text('Try one question now'),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          _BottomBar(
            page: _page,
            last: _last,
            canFinish: canFinish,
            busy: _busy,
            replay: widget.replay,
            onBack: () => _goTo(_page - 1),
            onNext: () => _goTo(_page + 1),
            onFinish: _finish,
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.page,
    required this.last,
    required this.canFinish,
    required this.busy,
    required this.replay,
    required this.onBack,
    required this.onNext,
    required this.onFinish,
  });

  final int page;
  final bool last;
  final bool canFinish;
  final bool busy;
  final bool replay;
  final VoidCallback onBack;
  final VoidCallback onNext;
  final VoidCallback onFinish;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            Flexible(
              child: page == 0
                  ? const SizedBox.shrink()
                  : Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        key: const Key('tourBack'),
                        onPressed: onBack,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text(
                          'Back',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < OnboardingScreen.steps; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          curve: Curves.easeOut,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: i == page ? 22 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: i == page
                                ? scheme.primary
                                : scheme.outlineVariant,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Flexible(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  key: const Key('tourNext'),
                  onPressed: last ? (canFinish ? onFinish : null) : onNext,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                  ),
                  child: busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          last ? (replay ? 'Done' : 'Get started') : 'Next',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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

/// One page of the tour: a hero picture, a title, a sentence, then content.
class _Step extends StatelessWidget {
  const _Step({
    required this.hero,
    required this.title,
    required this.body,
    this.extra = const [],
  });

  final Widget hero;
  final String title;
  final String body;
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: hero),
          const SizedBox(height: 20),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),
          ...extra,
        ],
      ),
    );
  }
}

/// The round brand-coloured picture at the top of a step. It scales in the
/// first time the page is built.
class _Hero extends StatelessWidget {
  const _Hero({this.icon, this.child});

  final IconData? icon;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.85, end: 1),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutBack,
      builder: (context, t, content) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.scale(scale: t, child: content),
      ),
      child: Container(
        width: 132,
        height: 132,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_tealDeep, _tealBright],
          ),
          boxShadow: [
            BoxShadow(
              color: _tealBright.withValues(alpha: 0.35),
              blurRadius: 28,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: child ?? Icon(icon, size: 62, color: Colors.white),
      ),
    );
  }
}

class _LogoMark extends StatelessWidget {
  const _LogoMark();

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/icon/splash_logo.png',
    width: 108,
    height: 108,
    semanticLabel: 'AI Interview',
  );
}

class _Feature extends StatelessWidget {
  const _Feature(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
            child: Icon(icon, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.titleSmall),
          ),
        ],
      ),
    );
  }
}

class _Numbered extends StatelessWidget {
  const _Numbered(this.n, this.text);

  final int n;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            child: Text(
              '$n',
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: scheme.onPrimary),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

/// Explains the microphone permission and lets the user grant it now, so
/// the first session does not open with a system prompt.
class _MicCard extends StatelessWidget {
  const _MicCard({required this.granted, required this.onAllow});

  final bool? granted;
  final VoidCallback onAllow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (icon, color, message) = switch (granted) {
      true => (
        Icons.check_circle_rounded,
        scheme.primary,
        'Microphone allowed. You are all set.',
      ),
      false => (
        Icons.info_outline_rounded,
        scheme.error,
        'Microphone not allowed. You can still type questions, or allow it '
            'later in your phone settings.',
      ),
      null => (
        Icons.mic_none_rounded,
        scheme.primary,
        'Allow the microphone so the app can hear the questions. Audio '
            'stays on your phone.',
      ),
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: color),
                const SizedBox(width: 12),
                Expanded(child: Text(message)),
              ],
            ),
            if (granted != true) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton.icon(
                  key: const Key('allowMic'),
                  onPressed: onAllow,
                  icon: const Icon(Icons.mic_none_rounded),
                  label: Text(granted == null ? 'Allow microphone' : 'Try again'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.lines, this.footnote});

  final String title;
  final List<String> lines;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  '),
                    Expanded(child: Text(line)),
                  ],
                ),
              ),
            if (footnote != null) ...[
              const SizedBox(height: 4),
              Text(footnote!, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

extension PracticeModeIcon on PracticeMode {
  IconData get icon => switch (this) {
    PracticeMode.coach => Icons.record_voice_over_outlined,
    PracticeMode.model => Icons.auto_awesome_outlined,
  };
}

/// Icon, name and one-line pitch for a mode. Used on the tour and home.
class ModeIntroCard extends StatelessWidget {
  const ModeIntroCard({required this.mode, this.onTap, super.key});

  final PracticeMode mode;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ModePalette.of(context, mode);
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: palette.border.withValues(alpha: 0.55)),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: palette.gradient,
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(mode.icon, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            mode.title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: palette.container,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        palette.tagline,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: palette.onContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      mode.pitch,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 8),
                Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
