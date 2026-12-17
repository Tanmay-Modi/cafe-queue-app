import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/app_theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/queue_provider.dart';
import 'qe_ui.dart';
import 'queueeasy_logo.dart';

// ─── Bottom Navigation (dark dock) ────────────────────────────────────────────

/// The design's dark dock: espresso bar with rounded top, five tabs, a caramel bar on top of the
/// active tab. Each tab screen builds its own dock, so the bar slides in from the tab you came from.
/// The Tables tab shows only when Table management is on (or while on that page). Staff see only
/// the tabs of their jobs.
class BottomNav extends ConsumerWidget {
  /// Height of the bar above the system navigation area (toasts float just above it).
  static const double height = 68;

  /// Pages that show this bar, so a toast knows to sit above it.
  static const tabRoutes = {'/dashboard', '/queue', '/tables', '/qr-code', '/profile'};

  static int _lastIndex = 0;

  final int currentIndex;
  const BottomNav({super.key, required this.currentIndex});

  static const _routes = ['/dashboard', '/queue', '/tables', '/qr-code', '/profile'];
  static const _tabs = <(IconData, String)>[
    (LucideIcons.layoutDashboard, 'Dashboard'),
    (LucideIcons.clipboardList, 'Queue'),
    (LucideIcons.armchair, 'Tables'),
    (LucideIcons.qrCode, 'QR Code'),
    (LucideIcons.userRound, 'Profile'),
  ];

  static const int _tablesIndex = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(appAccountProvider);
    // A table manager's work is the Tables tab, so it shows for them even while Table management is off.
    final showTables = ref.watch(tableModeProvider) || currentIndex == _tablesIndex || (!account.isOwner && account.canManageTables);
    // Staff see only the tabs of their jobs.
    final visible = [
      for (var i = 0; i < _tabs.length; i++)
        if ((i != _tablesIndex || showTables) && account.allowsPage(_routes[i])) i,
    ];
    final position = visible.indexOf(currentIndex);
    final from = _lastIndex.clamp(0, visible.length - 1);
    _lastIndex = position;

    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.brownDark,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: Color(0x1AFFFFFF))),
        boxShadow: [BoxShadow(offset: Offset(0, -10), blurRadius: 28, color: Color(0x330F172A))],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: LayoutBuilder(builder: (context, box) {
              final tabWidth = box.maxWidth / visible.length;
              return Stack(children: [
                // Caramel indicator sliding to the active tab.
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: from.toDouble(), end: position.toDouble()),
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutBack,
                  builder: (_, x, _) => Positioned(
                    top: 0,
                    left: x * tabWidth + (tabWidth - 36) / 2,
                    child: Container(
                      width: 36,
                      height: 3,
                      decoration: const BoxDecoration(
                        color: AppTheme.amber,
                        borderRadius: BorderRadius.vertical(bottom: Radius.circular(999)),
                      ),
                    ),
                  ),
                ),
                Row(children: [
                  for (final i in visible)
                    Expanded(
                      child: _NavItem(
                        icon: _tabs[i].$1,
                        label: _tabs[i].$2,
                        selected: i == currentIndex,
                        onTap: () {
                          HapticFeedback.lightImpact();
                          if (i != currentIndex) context.go(_routes[i]);
                        },
                      ),
                    ),
                ]),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _NavItem({required this.icon, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: QePressable(
        scale: 0.9,
        onTap: onTap,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 22, color: selected ? AppTheme.amber : AppTheme.navInactive),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            style: AppTheme.sans(11,
                weight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? Colors.white : AppTheme.navInactive,
                letterSpacing: -0.2),
          ),
        ]),
      ),
    );
  }
}

// ─── App Snack Bar (bottom toast) ─────────────────────────────────────────────

/// The app's one toast: a short message that floats at the bottom of every screen.
///
/// - Sits just above the bottom menu on the tab screens, at the bottom elsewhere, and above the
///   keyboard while it is open (same place as the Undo bar).
/// - Shown above sheets and dialogs too, so a message from an open sheet is never hidden.
/// - A small dark pill with a coloured icon (green ✓ done, red ! problem, caramel i info).
/// - One at a time: a new message replaces the current one. Tap or swipe it away to close early.
class AppSnackBar {
  AppSnackBar._();

  static OverlayEntry? _current;
  static GoRouter? _router;
  static const Duration _visibleFor = Duration(milliseconds: 3200);

  /// Set once by the app router: toasts then draw on the app's top layer and know the current page,
  /// whatever context they are called with (even one above the navigator or already closed).
  static void attachRouter(GoRouter router) => _router = router;

  static void success(BuildContext context, String message) =>
      _show(context, message, AppTheme.amber, LucideIcons.checkCircle2);

  static void error(BuildContext context, String message) =>
      _show(context, message, const Color(0xFFFF8A80), LucideIcons.triangleAlert);

  static void info(BuildContext context, String message) =>
      _show(context, message, AppTheme.amber, LucideIcons.checkCircle2);

  /// Closes the current toast at once (for example when the Undo bar takes its place).
  static void dismiss() {
    final entry = _current;
    _current = null;
    if (entry != null && entry.mounted) entry.remove();
  }

  static void _show(BuildContext context, String message, Color color, IconData icon) {
    dismiss();
    final router = _router;
    final overlay = router?.routerDelegate.navigatorKey.currentState?.overlay ??
        (context.mounted ? Overlay.maybeOf(context, rootOverlay: true) : null);
    if (overlay == null) return;
    // Read now: the calling screen may close right after (e.g. "Customer added" then back).
    // The top-most page (a pushed page such as Settings reports its own path, not the tab under it).
    final path = router?.routerDelegate.currentConfiguration.lastOrNull?.matchedLocation;
    final aboveBottomNav = BottomNav.tabRoutes.contains(path);

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ToastWidget(
        message: message,
        color: color,
        icon: icon,
        aboveBottomNav: aboveBottomNav,
        onDismiss: () {
          if (entry.mounted) entry.remove();
          if (identical(_current, entry)) _current = null;
        },
      ),
    );
    _current = entry;
    // Called from a build (rare): insert after the frame, when the overlay may change.
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(_current, entry) && overlay.mounted) overlay.insert(entry);
      });
    } else {
      overlay.insert(entry);
    }
  }
}

class _ToastWidget extends StatefulWidget {
  final String message;
  final Color color;
  final IconData icon;
  final bool aboveBottomNav;
  final VoidCallback onDismiss;

  const _ToastWidget({
    required this.message,
    required this.color,
    required this.icon,
    required this.aboveBottomNav,
    required this.onDismiss,
  });

  @override
  State<_ToastWidget> createState() => _ToastWidgetState();
}

class _ToastWidgetState extends State<_ToastWidget> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<Offset> _slide;
  late final Animation<double> _fade;
  Timer? _timer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 180),
    );
    _slide = Tween<Offset>(begin: const Offset(0, 0.6), end: Offset.zero)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _ctrl.forward();
    _timer = Timer(AppSnackBar._visibleFor, _dismiss);
  }

  Future<void> _dismiss() async {
    if (!mounted || _closing) return;
    _closing = true;
    _timer?.cancel();
    await _ctrl.reverse();
    widget.onDismiss();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final bar = media.padding.bottom + (widget.aboveBottomNav ? BottomNav.height : 0);
    final bottom = (keyboard > bar ? keyboard : bar) + 16;

    return Positioned(
      left: 16,
      right: 16,
      bottom: bottom,
      child: SlideTransition(
        position: _slide,
        child: FadeTransition(
          opacity: _fade,
          child: Dismissible(
            key: const ValueKey('app-toast'),
            direction: DismissDirection.horizontal,
            onDismissed: (_) => widget.onDismiss(),
            // A compact pill, only as wide as its text (up to 420), centred like a phone toast.
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Semantics(
                  liveRegion: true,
                  button: true,
                  hint: 'Tap to close',
                  child: GestureDetector(
                    onTap: _dismiss,
                    child: Material(
                      color: AppTheme.brownDark,
                      elevation: 4,
                      shadowColor: Colors.black.withValues(alpha: 0.3),
                      // Fully round on one line, still neat when a long message wraps to two.
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                        side: const BorderSide(color: AppTheme.darkSurface),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 18, 10),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(widget.icon, color: widget.color, size: 16),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              widget.message,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.sans(12.5, weight: FontWeight.w600, color: Colors.white),
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Status Chip ──────────────────────────────────────────────────────────────

/// Status pill; kept for older call sites, drawn as the design's status badge.
class StatusChip extends StatelessWidget {
  final String status;
  final bool onDark;
  const StatusChip({super.key, required this.status, this.onDark = false});

  @override
  Widget build(BuildContext context) => QeStatusBadge(status: status, onDark: onDark);
}

// ─── Branded loader ───────────────────────────────────────────────────────────

/// Loading indicator: the QueueEasy emblem builds itself, holds, fades and repeats.
class BrandedLoader extends StatefulWidget {
  final double size;

  const BrandedLoader({super.key, this.size = 96});

  @override
  State<BrandedLoader> createState() => _BrandedLoaderState();
}

class _BrandedLoaderState extends State<BrandedLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _loopCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  )..repeat();

  @override
  void dispose() {
    _loopCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.size,
      child: Center(
        child: AnimatedBuilder(
          animation: _loopCtrl,
          builder: (_, _) {
            final t = _loopCtrl.value;
            // Build 0–55 %, hold, fade out 80–100 %.
            final buildUp = (t / 0.55).clamp(0.0, 1.0);
            final fadeOut = 1 - Curves.easeInOut.transform(((t - 0.80) / 0.20).clamp(0.0, 1.0));
            return Opacity(
              opacity: fadeOut,
              child: QueueEasyEmblemBuildUp(progress: buildUp, width: widget.size),
            );
          },
        ),
      ),
    );
  }
}


class BrandedLoadingPanel extends StatelessWidget {
  final String message;
  final String? subtitle;

  const BrandedLoadingPanel({
    super.key,
    this.message = 'Navigating to Splash Screen...',
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 2, sigmaY: 2),
                child: Container(color: const Color(0xD9FBF7F1)),
              ),
            ),
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                BrandedLoader(size: 96),
                const SizedBox(height: 20),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: AppTheme.serif(
                    14,
                    weight: FontWeight.w700,
                    color: AppTheme.brownDark,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  (subtitle ?? 'SYNCING DB CONTEXT').toUpperCase(),
                  textAlign: TextAlign.center,
                  style: AppTheme.mono(
                    10,
                    weight: FontWeight.w700,
                    color: AppTheme.amber,
                  ).copyWith(letterSpacing: 2.0),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Auth brand header (shared by login + reset password screens) ─────────────

/// QueueEasy gold emblem + welcome title + subtitle, for the sign-in screen.
/// Identical to the login screen header — use on any public-facing auth screen.
class AuthBrandHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  const AuthBrandHeader({
    super.key,
    this.title = 'Welcome to QueueEasy',
    this.subtitle = 'Manage your cafe queue in one place.',
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const QueueEasyEmblem(width: 112),
        const SizedBox(height: 16),
        Text(title, textAlign: TextAlign.center, style: AppTheme.serif(25, color: AppTheme.ink, height: 1.25)),
        const SizedBox(height: 4),
        Text(subtitle, textAlign: TextAlign.center, style: AppTheme.sans(13, color: AppTheme.body)),
      ]),
    );
  }
}

// ─── App version footer ───────────────────────────────────────────────────────

/// Shows "v{version} · {year}  Built with ♥ · QueueEasy"
/// Reads the real version from pubspec via package_info_plus.
class AppVersionFooter extends StatefulWidget {
  const AppVersionFooter({super.key});

  @override
  State<AppVersionFooter> createState() => _AppVersionFooterState();
}

class _AppVersionFooterState extends State<AppVersionFooter> {
  String _version = '';

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _version = info.version);
    });
  }

  @override
  Widget build(BuildContext context) {
    final year = DateTime.now().year;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_version.isNotEmpty)
          Text(
            'v$_version · $year',
            style: TextStyle(
              fontSize:      11,
              fontWeight:    FontWeight.w600,
              color:         AppTheme.brown.withValues(alpha: 0.45),
              letterSpacing: 0.4,
            ),
          ),
        const SizedBox(height: 3),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Built with ',
              style: TextStyle(
                fontSize:   11,
                color:      AppTheme.brown.withValues(alpha: 0.4),
                fontWeight: FontWeight.w500,
              ),
            ),
            Icon(Icons.favorite_rounded, size: 11, color: AppTheme.amber),
            Text(
              ' by QueueEasy',
              style: TextStyle(
                fontSize:   11,
                color:      AppTheme.brown.withValues(alpha: 0.4),
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const DeveloperCredit(),
      ],
    );
  }
}

/// "Developed by [V] Vivan Web Solution Pvt. Ltd." — same credit as the admin panel; opens the company site.
class DeveloperCredit extends StatelessWidget {
  const DeveloperCredit({super.key});

  static final Uri companySite = Uri.parse('https://vivanwebsolution.com');

  @override
  Widget build(BuildContext context) {
    return Semantics(
      link: true,
      label: 'Developed by Vivan Web Solution Pvt. Ltd.',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => launchUrl(companySite, mode: LaunchMode.externalApplication),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          // Shrinks on narrow phones or large text sizes instead of overflowing.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Developed by ',
                  style: TextStyle(fontSize: 11, color: AppTheme.brown.withValues(alpha: 0.55), fontWeight: FontWeight.w500),
                ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: Image.asset('assets/images/vivan_mark.png', width: 14, height: 14, filterQuality: FilterQuality.high),
                ),
                const SizedBox(width: 5),
                const Text(
                  'Vivan Web Solution Pvt. Ltd.',
                  style: TextStyle(fontSize: 11, color: AppTheme.brown, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
