import 'package:ai_interview/app/routes.dart';
import 'package:ai_interview/storage/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// The brand teal, the same colour as the native launch screen, so the
/// handover from the system splash to this one has no visible jump.
const brandTeal = Color(0xFF0F766E);

/// Opening screen: the logo settles in, then the app name appears. It hands
/// over to the app once the animation has played and settings have loaded,
/// so a returning user waits about a second and a half at most.
class SplashScreen extends ConsumerStatefulWidget {
  const new({super.key});

  static const duration = Duration(milliseconds: 1500);

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: SplashScreen.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _maybeLeave();
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion: skip straight through after a short beat.
    if (MediaQuery.of(context).disableAnimations) {
      _controller.duration = const Duration(milliseconds: 250);
    }
    if (!_controller.isAnimating && !_controller.isCompleted) {
      _controller.forward();
    }
  }

  void _maybeLeave() {
    if (_left || !mounted || !_controller.isCompleted) return;
    if (ref.read(settingsProvider).isLoading) return;
    _left = true;
    // The router sends a first-time user on to the welcome tour.
    context.go(Routes.home);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider, (_, _) => _maybeLeave());
    final glow = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.7, curve: Curves.easeOut),
    );
    final text = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.35, 0.85, curve: Curves.easeOutCubic),
    );
    return Scaffold(
      backgroundColor: brandTeal,
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => Stack(
          alignment: Alignment.center,
          children: [
            // A soft glow behind the logo, fading in.
            Opacity(
              opacity: glow.value.clamp(0, 1),
              child: Container(
                width: 360,
                height: 360,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [Color(0x4D96FFE8), Color(0x0096FFE8)],
                  ),
                ),
              ),
            ),
            // The logo is already at full size and in place: it is the same
            // image, size and position as the system splash before this
            // screen, so nothing jumps or fades when the app takes over.
            Image.asset(
              'assets/icon/splash_logo_android12.png',
              width: 288,
              height: 288,
              filterQuality: FilterQuality.high,
              semanticLabel: 'AI Interview',
            ),
            Opacity(
              opacity: text.value.clamp(0, 1),
              child: Transform.translate(
                offset: Offset(0, 128 + 14 * (1 - text.value)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'AI Interview',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Practise out loud. Walk in ready.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
