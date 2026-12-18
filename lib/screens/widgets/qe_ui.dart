import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../config/app_theme.dart';
import 'queueeasy_logo.dart';

/// QueueEasy design kit: the shared pieces every screen is built from (logo, buttons, badges,
/// header, toggle, dialogs, cards, steppers). Values follow the "Copper Espresso" design.

// ─── Logo ─────────────────────────────────────────────────────────────────────

/// The QueueEasy gold emblem (plate, spoon, fork, steam and "Q"), fitted into a [size] square.
/// [light] is kept for call sites on dark backgrounds; the gold emblem reads on both.
class QueueEasyMark extends StatelessWidget {
  final double size;
  final bool light;
  const QueueEasyMark({super.key, this.size = 40, this.light = false});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Center(child: QueueEasyEmblem(width: size)),
      );
}

/// Gold emblem + "QueueEasy" text wordmark ("Queue" ink or white, "Easy" caramel).
class QueueEasyLogo extends StatelessWidget {
  final double markSize;
  final double fontSize;
  final bool light;
  const QueueEasyLogo({super.key, this.markSize = 40, this.fontSize = 21, this.light = false});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      QueueEasyMark(size: markSize, light: light),
      const SizedBox(width: 10),
      QeWordmark(fontSize: fontSize, light: light),
    ]);
  }
}

/// "QueueEasy" in text: "Queue" ink (white when [light]) and "Easy" caramel.
class QeWordmark extends StatelessWidget {
  final double fontSize;
  final bool light;
  const QeWordmark({super.key, this.fontSize = 21, this.light = false});

  @override
  Widget build(BuildContext context) {
    final style = AppTheme.serif(fontSize, color: light ? Colors.white : AppTheme.ink, height: 1);
    return Text.rich(TextSpan(children: [
      TextSpan(text: 'Queue', style: style),
      TextSpan(text: 'Easy', style: style.copyWith(color: AppTheme.amber)),
    ]));
  }
}

// ─── Pressable (scale on press) ───────────────────────────────────────────────

class QePressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double scale;
  final HitTestBehavior behavior;
  const QePressable({super.key, required this.child, this.onTap, this.scale = 0.96, this.behavior = HitTestBehavior.opaque});

  @override
  State<QePressable> createState() => _QePressableState();
}

class _QePressableState extends State<QePressable> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap != null && _down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: widget.behavior,
      onTap: widget.onTap,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

// ─── Button ───────────────────────────────────────────────────────────────────

enum QeVariant { primary, caramel, secondary, tertiary, destructive, dark }

enum QeSize { sm, md, lg }

class QeButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final QeVariant variant;
  final QeSize size;
  final IconData? icon;
  final IconData? iconRight;
  final Color? iconColor;
  final bool loading;
  final bool fullWidth;

  const QeButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = QeVariant.primary,
    this.size = QeSize.lg,
    this.icon,
    this.iconRight,
    this.iconColor,
    this.loading = false,
    this.fullWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final (double h, double padX, double font) = switch (size) {
      QeSize.sm => (42.0, 14.0, 13.0),
      QeSize.md => (46.0, 18.0, 14.0),
      QeSize.lg => (50.0, 20.0, 15.0),
    };
    final (Color bg, Color fg, BoxBorder? border, List<BoxShadow>? shadow) = switch (variant) {
      QeVariant.primary => (AppTheme.brown, Colors.white, null,
          const [BoxShadow(offset: Offset(0, 8), blurRadius: 20, spreadRadius: -6, color: Color(0x591B1310))]),
      QeVariant.caramel => (AppTheme.amber, AppTheme.ink, null,
          const [BoxShadow(offset: Offset(0, 8), blurRadius: 20, spreadRadius: -6, color: Color(0x471B1310))]),
      QeVariant.secondary => (Colors.white, AppTheme.brown, Border.all(color: AppTheme.border), null),
      QeVariant.tertiary => (Colors.transparent, AppTheme.brown, null, null),
      QeVariant.destructive => (AppTheme.redSoft, AppTheme.red, Border.all(color: const Color(0x40DC2626)), null),
      QeVariant.dark => (AppTheme.darkSurface, Colors.white, Border.all(color: Colors.white.withValues(alpha: 0.1)), null),
    };
    final enabled = onPressed != null && !loading;
    final iconWidget = loading
        ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
        : (icon == null ? null : Icon(icon, size: size == QeSize.lg ? 17 : (size == QeSize.md ? 16 : 14), color: iconColor ?? fg));

    final content = Container(
      height: h,
      width: fullWidth ? double.infinity : null,
      padding: EdgeInsets.symmetric(horizontal: padX),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        border: border,
        boxShadow: enabled ? shadow : null,
      ),
      child: Row(
        mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (iconWidget != null) ...[iconWidget, const SizedBox(width: 8)],
          Flexible(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sans(font, weight: variant == QeVariant.caramel ? FontWeight.w700 : FontWeight.w600, color: fg)),
          ),
          if (iconRight != null && !loading) ...[const SizedBox(width: 8), Icon(iconRight, size: 17, color: fg)],
        ],
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled || loading ? 1 : 0.5,
        child: QePressable(onTap: enabled ? onPressed : null, child: content),
      ),
    );
  }
}

// ─── Icon button ──────────────────────────────────────────────────────────────

enum QeTone { cream, light, dark }

class QeIconButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final QeTone tone;
  final double size;
  final double iconSize;
  final int? badge;

  const QeIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tone = QeTone.cream,
    this.size = 42,
    this.iconSize = 18,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, Color borderColor) = switch (tone) {
      QeTone.cream => (AppTheme.sand, AppTheme.ink, Colors.transparent),
      QeTone.light => (Colors.white, AppTheme.ink, AppTheme.border),
      QeTone.dark => (AppTheme.darkSurface, Colors.white, Colors.white.withValues(alpha: 0.1)),
    };
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Opacity(
          opacity: onTap == null ? 0.4 : 1,
          child: QePressable(
            onTap: onTap,
            scale: 0.92,
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: borderColor),
                ),
                child: Icon(icon, size: iconSize, color: fg),
              ),
              if (badge != null && badge! > 0)
                Positioned(
                  top: -4,
                  right: -4,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppTheme.amber,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: AppTheme.brownDark, width: 2),
                    ),
                    child: Text(badge! > 99 ? '99+' : '$badge',
                        style: AppTheme.mono(10, weight: FontWeight.w800, color: AppTheme.ink)),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ─── Status badge ─────────────────────────────────────────────────────────────

class QeStatusBadge extends StatelessWidget {
  final String status;
  final bool medium;
  final bool onDark;
  const QeStatusBadge({super.key, required this.status, this.medium = false, this.onDark = false});

  static String label(String status) => switch (status) {
        'waiting' => 'Waiting',
        'next' => 'Next',
        'called' => 'Called',
        'seated' => 'Seated',
        'cancelled' => 'Cancelled',
        'no_show' => 'No-show',
        'skipped' => 'Skipped',
        _ => status,
      };

  static IconData icon(String status) => switch (status) {
        'waiting' => LucideIcons.clock,
        'next' => LucideIcons.bellRing,
        'called' => LucideIcons.phoneCall,
        'seated' => LucideIcons.armchair,
        'cancelled' => LucideIcons.xCircle,
        'no_show' => LucideIcons.userX,
        'skipped' => LucideIcons.skipForward,
        _ => LucideIcons.info,
      };

  @override
  Widget build(BuildContext context) {
    // (bg, text, border) on light; (bg, text, border) on dark.
    final (Color bg, Color fg, Color bd) = onDark
        ? switch (status) {
            'waiting' => (const Color(0x33F59E0B), const Color(0xFFFDE68A), const Color(0x66F59E0B)),
            'next' => (const Color(0x40E2954B), AppTheme.accentSoft, const Color(0x80E2954B)),
            'called' => (const Color(0x402563EB), const Color(0xFFBFDBFE), const Color(0x6660A5FA)),
            'seated' => (const Color(0x4015803D), const Color(0xFFBBF7D0), const Color(0x664ADE80)),
            'cancelled' => (const Color(0x40DC2626), const Color(0xFFFECACA), const Color(0x66F87171)),
            'no_show' => (const Color(0x407C3AED), const Color(0xFFDDD6FE), const Color(0x66A78BFA)),
            _ => (const Color(0x33A8A29E), const Color(0xFFE7E5E4), const Color(0x66A8A29E)),
          }
        : switch (status) {
            'waiting' => (AppTheme.amberBg, AppTheme.amberText, const Color(0x4DF59E0B)),
            'next' => (AppTheme.accentSoft, AppTheme.brownHover, const Color(0x4DB85D28)),
            'called' => (AppTheme.blueBg, AppTheme.blueText, const Color(0x4D3B82F6)),
            'seated' => (AppTheme.greenBg, AppTheme.green, const Color(0x4D22C55E)),
            'cancelled' => (AppTheme.redBg, AppTheme.redText, const Color(0x4DEF4444)),
            'no_show' => (AppTheme.violetBg, AppTheme.violetText, const Color(0x4D8B5CF6)),
            _ => (const Color(0xFFF5F5F4), const Color(0xFF57534E), const Color(0x4DA8A29E)),
          };
    return Container(
      padding: medium ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6) : const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: bd),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon(status), size: 14, color: fg),
        const SizedBox(width: 6),
        Text(label(status), style: AppTheme.sans(medium ? 12 : 11, weight: FontWeight.w700, color: fg, letterSpacing: -0.3)),
      ]),
    );
  }
}

// ─── Page header (sticky, translucent oat, hairline) ──────────────────────────

class QePageHeader extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final bool showBack;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final double titleSize;

  const QePageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.showBack = true,
    this.onBack,
    this.actions = const [],
    this.titleSize = 20,
  });

  @override
  Size get preferredSize => Size.fromHeight(subtitle == null ? 66 : 72);

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.cream.withValues(alpha: 0.92),
              border: const Border(bottom: BorderSide(color: AppTheme.border)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(children: [
                  if (showBack) ...[
                    QeIconButton(
                      icon: LucideIcons.arrowLeft,
                      label: 'Back',
                      tone: QeTone.light,
                      iconSize: 20,
                      onTap: onBack ?? () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.serif(titleSize, color: AppTheme.ink, height: 1.25)),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.sans(12, color: AppTheme.body)),
                        ],
                      ],
                    ),
                  ),
                  if (actions.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      for (var i = 0; i < actions.length; i++) ...[
                        if (i > 0) const SizedBox(width: 6),
                        actions[i],
                      ],
                    ]),
                  ],
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Toggle switch (52×30) ────────────────────────────────────────────────────

class QeToggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;
  const QeToggle({super.key, required this.value, required this.onChanged, this.semanticLabel});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      toggled: value,
      label: semanticLabel,
      child: QePressable(
        scale: 0.95,
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 52,
          height: 30,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: value ? AppTheme.brown : AppTheme.border,
            borderRadius: BorderRadius.circular(999),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 26,
              height: 26,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(offset: Offset(0, 1), blurRadius: 3, color: Color(0x1A000000)),
                  BoxShadow(offset: Offset(0, 1), blurRadius: 2, spreadRadius: -1, color: Color(0x1A000000)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Cards, section titles, icon tiles ────────────────────────────────────────

class QeCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final List<BoxShadow>? shadow;
  final Color color;
  final VoidCallback? onTap;

  const QeCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.shadow = AppTheme.cardShadow,
    this.color = Colors.white,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: AppTheme.card(color: color, shadow: shadow),
      child: child,
    );
    return onTap == null ? box : QePressable(onTap: onTap, scale: 0.985, child: box);
  }
}

class QeSectionTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const QeSectionTitle(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(children: [
        Expanded(child: Text(title, style: AppTheme.serif(16, color: AppTheme.ink))),
        ?trailing,
      ]),
    );
  }
}

class QeIconTile extends StatelessWidget {
  final IconData icon;
  final Color bg;
  final Color fg;
  final double size;
  final double iconSize;
  final double radius;
  const QeIconTile({
    super.key,
    required this.icon,
    this.bg = AppTheme.sand,
    this.fg = AppTheme.brown,
    this.size = 32,
    this.iconSize = 16,
    this.radius = 12,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(radius)),
      child: Icon(icon, size: iconSize, color: fg),
    );
  }
}

// ─── Form fields ──────────────────────────────────────────────────────────────

/// Label (13px/600 ink) above a field, as in the design.
class QeLabeledField extends StatelessWidget {
  final String label;
  final Widget child;
  const QeLabeledField({super.key, required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: AppTheme.sans(13, weight: FontWeight.w600, color: AppTheme.ink)),
      const SizedBox(height: 6),
      child,
    ]);
  }
}

class QeInput {
  QeInput._();

  static TextStyle get text => AppTheme.sans(14, weight: FontWeight.w500, color: AppTheme.ink);

  /// Sand field (white when [white]) with an optional leading icon or a "+91"-style prefix.
  static InputDecoration decoration({
    String? hint,
    IconData? icon,
    String? prefix,
    Widget? suffix,
    bool white = false,
    String? errorText,
  }) {
    Widget? prefixWidget;
    if (prefix != null) {
      prefixWidget = Padding(
        padding: const EdgeInsets.only(left: 14, right: 10),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(prefix, style: AppTheme.mono(14, weight: FontWeight.w700, color: AppTheme.ink)),
          const SizedBox(width: 10),
          Container(width: 1, height: 24, color: AppTheme.border),
        ]),
      );
    } else if (icon != null) {
      prefixWidget = Padding(
        padding: const EdgeInsets.only(left: 14, right: 10),
        child: Icon(icon, size: 18, color: AppTheme.muted),
      );
    }
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: white ? Colors.white : AppTheme.sand,
      prefixIcon: prefixWidget,
      prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      suffixIcon: suffix,
      errorText: errorText,
      errorMaxLines: 2,
      contentPadding: EdgeInsets.symmetric(horizontal: prefixWidget == null ? 14 : 0, vertical: 16),
    );
  }
}

/// "− 👥 2 Guests +" party size stepper.
class QePartyStepper extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;
  final bool compact;
  const QePartyStepper({super.key, required this.value, required this.onChanged, this.min = 1, this.max = 20, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final btn = compact ? 36.0 : 40.0;
    Widget step(IconData icon, bool enabled, int to, String label) => Semantics(
          button: true,
          label: label,
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: QePressable(
              scale: 0.9,
              onTap: enabled ? () {
                HapticFeedback.selectionClick();
                onChanged(to);
              } : null,
              child: Container(
                width: btn,
                height: btn,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(compact ? 12 : 11),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Icon(icon, size: 16, color: AppTheme.ink),
              ),
            ),
          ),
        );
    return Container(
      height: compact ? 48 : 54,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppTheme.sand,
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(children: [
        step(LucideIcons.minus, value > min, value - 1, 'Fewer guests'),
        Expanded(
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(LucideIcons.users, size: 18, color: AppTheme.brown),
            const SizedBox(width: 8),
            Text(guestsLabel(value), style: AppTheme.mono(compact ? 14 : 15, weight: FontWeight.w800, color: AppTheme.ink)),
          ]),
        ),
        step(LucideIcons.plus, value < max, value + 1, 'More guests'),
      ]),
    );
  }
}

/// "1 Guest" / "3 Guests".
String guestsLabel(int n) => n == 1 ? '1 Guest' : '$n Guests';

// ─── Animated number ──────────────────────────────────────────────────────────

class QeAnimatedNumber extends StatelessWidget {
  final int value;
  final TextStyle style;
  final String suffix;
  const QeAnimatedNumber({super.key, required this.value, required this.style, this.suffix = ''});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.toDouble()),
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text('${v.round()}$suffix', style: style),
    );
  }
}

// ─── Floating "Add Customer" pill ─────────────────────────────────────────────

class QeAddCustomerFab extends StatelessWidget {
  final VoidCallback onTap;
  const QeAddCustomerFab({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return QePressable(
      scale: 0.94,
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: AppTheme.amber,
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [BoxShadow(offset: Offset(0, 10), blurRadius: 24, spreadRadius: -4, color: Color(0x590F172A))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(LucideIcons.userPlus, size: 16, color: AppTheme.ink),
          const SizedBox(width: 6),
          Text('Add Customer', style: AppTheme.sans(13, weight: FontWeight.w800, color: AppTheme.ink)),
        ]),
      ),
    );
  }
}

// ─── Dialogs ──────────────────────────────────────────────────────────────────

/// Centered card dialog on a blurred dark scrim (the design's modal).
Future<T?> qeShowModal<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
  double maxWidth = 335,
  double scrim = 0.55,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: scrim),
    transitionDuration: const Duration(milliseconds: 200),
    // Lifted above the keyboard, and scrollable if a tall form still does not fit.
    pageBuilder: (ctx, _, _) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                clipBehavior: Clip.antiAlias,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                    border: Border.all(color: AppTheme.border),
                  ),
                  padding: const EdgeInsets.all(20),
                  child: builder(ctx),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: const Cubic(0.16, 1, 0.3, 1));
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 4 * anim.value, sigmaY: 4 * anim.value),
        child: FadeTransition(
          opacity: anim,
          child: AnimatedBuilder(
            animation: curved,
            builder: (_, c) => Transform.translate(
              offset: Offset(0, 12 * (1 - curved.value)),
              child: Transform.scale(scale: 0.94 + 0.06 * curved.value, child: c),
            ),
            child: child,
          ),
        ),
      );
    },
  );
}

/// Title row with a close (X) button, used at the top of design modals.
class QeModalHeader extends StatelessWidget {
  final String title;
  final String? eyebrow;
  const QeModalHeader({super.key, required this.title, this.eyebrow});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (eyebrow != null)
              Text(eyebrow!.toUpperCase(),
                  style: AppTheme.sans(10.5, weight: FontWeight.w700, color: AppTheme.brown, letterSpacing: 0.5)),
            Text(title, style: AppTheme.serif(18, weight: FontWeight.w700, color: AppTheme.ink)),
          ]),
        ),
        QePressable(
          scale: 0.92,
          onTap: () => Navigator.of(context).pop(),
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: AppTheme.sand, borderRadius: BorderRadius.circular(12)),
            child: const Icon(LucideIcons.x, size: 16, color: AppTheme.muted),
          ),
        ),
      ]),
    );
  }
}

/// The design's confirm dialog: icon tile, title, message, "Cancel" + confirm.
Future<bool> qeConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = false,
  IconData icon = LucideIcons.triangleAlert,
}) async {
  final ok = await qeShowModal<bool>(
    context,
    maxWidth: 330,
    builder: (ctx) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        QeIconTile(
          icon: icon,
          size: 44,
          iconSize: 20,
          radius: 16,
          bg: destructive ? AppTheme.redBg : AppTheme.accentSoft,
          fg: destructive ? AppTheme.red : AppTheme.brown,
        ),
        const SizedBox(height: 14),
        Text(title, style: AppTheme.serif(18, color: AppTheme.ink, height: 1.375)),
        const SizedBox(height: 6),
        Text(message, style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.625)),
        const SizedBox(height: 20),
        Row(children: [
          Expanded(
            child: QeButton(
              label: cancelLabel,
              variant: QeVariant.secondary,
              size: QeSize.md,
              fullWidth: true,
              onPressed: () => Navigator.of(ctx).pop(false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: QeButton(
              label: confirmLabel,
              variant: destructive ? QeVariant.destructive : QeVariant.primary,
              size: QeSize.md,
              fullWidth: true,
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ),
        ]),
      ],
    ),
  );
  return ok ?? false;
}

// ─── Empty / message card ─────────────────────────────────────────────────────

class QeEmptyCard extends StatelessWidget {
  final String title;
  final String message;
  final IconData? icon;
  final List<Widget> actions;
  const QeEmptyCard({super.key, required this.title, required this.message, this.icon, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: AppTheme.card(shadow: null),
      child: Column(children: [
        if (icon != null) ...[
          QeIconTile(icon: icon!, size: 44, iconSize: 20, radius: 16),
          const SizedBox(height: 10),
        ],
        Text(title, textAlign: TextAlign.center, style: AppTheme.sans(15, weight: FontWeight.w700, color: AppTheme.ink)),
        const SizedBox(height: 4),
        Text(message, textAlign: TextAlign.center, style: AppTheme.sans(12.5, color: AppTheme.body)),
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: actions),
        ],
      ]),
    );
  }
}
