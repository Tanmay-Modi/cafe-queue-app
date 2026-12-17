import 'package:flutter/material.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../config/app_theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/queue_provider.dart';
import '../widgets/queueeasy_logo.dart';
import '../widgets/shared.dart';

// ─── QueueEasy logo intro (2500 ms) ───────────────────────────────────────────
//
//    0 → 1800 ms  Emblem builds: rings draw, spoon + fork slide in, Q pops, steam rises
// 1750 → 2250 ms  Wordmark slides up and fades in
// 2150 → 2500 ms  Tagline and version fade in
// Navigate when the intro ends and the saved login is read.
// ─────────────────────────────────────────────────────────────────────────────

/// Logo background cream, also used by the native splash.
const _splashCream = Color(0xFFFDF5E4);

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _introCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2500),
  );

  @override
  void initState() {
    super.initState();
    // Image loading needs a built context, so start after the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => _navigateWhenReady());
  }

  /// Leaves as soon as the animation has played and the saved login is read (no fixed extra wait).
  /// The dashboard starts loading meanwhile, so its numbers are usually ready on arrival.
  Future<void> _navigateWhenReady() async {
    final authRead = ref.read(authProvider.future).catchError((_) => const AuthState.unauthenticated());

    // Keep the native splash until the logo pieces are decoded, else the intro plays while they are blank.
    await precacheQueueEasyLogo(context).timeout(const Duration(seconds: 1), onTimeout: () {});
    if (!mounted) return;
    FlutterNativeSplash.remove();
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    // Plays the one-shot animation while the saved login is read.
    final animation = _introCtrl.forward().orCancel.catchError((_) {});
    final auth = await authRead;
    // Staff have no Dashboard, so only the owner's is loaded early.
    if (mounted && auth.status == AuthStatus.authenticated && auth.account.isOwner) {
      ref.read(dashboardProvider);
    }
    await animation;
    _navigate();
  }

  void _navigate() {
    if (!mounted) return;
    final isAuth =
        ref.read(authProvider).valueOrNull?.status == AuthStatus.authenticated;
    context.go(isAuth ? '/dashboard' : '/login');
  }

  @override
  void dispose() {
    _introCtrl.dispose();
    super.dispose();
  }

  /// Maps the intro time into one part's own 0→1 between [start] and [end] (fractions of 2500 ms).
  double _part(double start, double end, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((_introCtrl.value - start) / (end - start)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _splashCream,
      body: Center(
        child: AnimatedBuilder(
          animation: _introCtrl,
          builder: (context, _) {
            final wordmark = _part(0.70, 0.90);
            final tagline = _part(0.86, 1.00);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                QueueEasyEmblemBuildUp(progress: _part(0.0, 0.72, Curves.linear), width: 220),
                const SizedBox(height: 14),
                Opacity(
                  opacity: wordmark,
                  child: Transform.translate(
                    offset: Offset(0, 16 * (1 - wordmark)),
                    child: const QueueEasyWordmark(width: 240),
                  ),
                ),
                const SizedBox(height: 14),
                Opacity(
                  opacity: tagline * 0.7,
                  child: const Text(
                    'Your Queue. Your Control.',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: AppTheme.brown,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                Opacity(opacity: tagline, child: const AppVersionFooter()),
              ],
            );
          },
        ),
      ),
    );
  }
}
