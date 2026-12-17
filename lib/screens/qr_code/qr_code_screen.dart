import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../config/app_theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/providers.dart';
import '../../providers/queue_provider.dart';
import '../widgets/qe_ui.dart';
import '../widgets/shared.dart';
import 'widgets/qr_code_skeleton.dart';

/// Self check-in QR tab: a dark page with the queue on/off switch, the branded QR card and the
/// download / share / copy actions.
class QrCodeScreen extends ConsumerStatefulWidget {
  const QrCodeScreen({super.key});

  @override
  ConsumerState<QrCodeScreen> createState() => _QrCodeScreenState();
}

class _QrCodeScreenState extends ConsumerState<QrCodeScreen> {
  /// The branded card is drawn inside this boundary, so Download and Share save exactly what is shown.
  final _cardKey = GlobalKey();
  String? _activeAction; // 'download' | 'share' | null

  /// The queue value shown while a switch is being saved (null when nothing is saving).
  bool? _queuePending;

  /// "Copied" state of the copy buttons, for 2 s after a copy.
  bool _copied = false;
  Timer? _copiedTimer;

  @override
  void dispose() {
    _copiedTimer?.cancel();
    super.dispose();
  }

  // ── Capture ───────────────────────────────────────────────────────────────

  Future<Uint8List?> _captureCard() async {
    final boundary = _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  static String _fileSafe(String cafeName) => cafeName.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');

  // ── Actions ───────────────────────────────────────────────────────────────

  /// Turns the queue on or off with the settings API, then reloads the QR data and settings.
  Future<void> _setQueueEnabled(bool value) async {
    if (_queuePending != null) return;
    setState(() => _queuePending = value);
    try {
      final saved = await ref.read(apiServiceProvider).updateSettings({'queue_enabled': value});
      ref
        ..invalidate(settingsProvider)
        ..invalidate(qrCodeProvider);
      try {
        await ref.read(qrCodeProvider.future);
      } catch (_) {
        // The page shows its retry state if the reload fails.
      }
      if (!mounted) return;
      if (saved.queueEnabled != value) {
        AppSnackBar.error(context, 'This setting was not saved. Please try again.');
      } else if (value) {
        AppSnackBar.success(context, 'Queue is now OPEN for guests');
      } else {
        AppSnackBar.info(context, 'Queue is now CLOSED');
      }
    } catch (_) {
      if (mounted) AppSnackBar.error(context, 'Could not update the queue. Please try again.');
    } finally {
      if (mounted) setState(() => _queuePending = null);
    }
  }

  Future<void> _download(String cafeName) async {
    if (_activeAction != null) return;
    setState(() => _activeAction = 'download');
    try {
      final bytes = await _captureCard();
      if (bytes == null) throw Exception('Could not capture card');
      await Gal.putImageBytes(bytes, name: '${_fileSafe(cafeName)}_qr');
      if (mounted) AppSnackBar.success(context, 'Branded QR card saved to your gallery');
    } catch (_) {
      if (mounted) AppSnackBar.error(context, 'Could not save the QR code. Check storage permission and try again.');
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _share(String cafeName, String qrUrl) async {
    if (_activeAction != null) return;
    setState(() => _activeAction = 'share');
    try {
      final bytes = await _captureCard();
      if (bytes == null) throw Exception('Could not capture card');
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/${_fileSafe(cafeName)}_qr.png';
      await File(path).writeAsBytes(bytes);
      await Share.shareXFiles(
        [XFile(path, mimeType: 'image/png')],
        subject: 'Join $cafeName Queue',
        text: 'Scan or tap to join the waiting list at $cafeName via QueueEasy.\n$qrUrl',
      );
    } catch (_) {
      if (mounted) AppSnackBar.error(context, 'Could not open sharing. Try again.');
    } finally {
      if (mounted) setState(() => _activeAction = null);
    }
  }

  Future<void> _copyLink(String qrUrl) async {
    await Clipboard.setData(ClipboardData(text: qrUrl));
    if (!mounted) return;
    AppSnackBar.success(context, 'Public queue link copied');
    _copiedTimer?.cancel();
    setState(() => _copied = true);
    _copiedTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final qrAsync = ref.watch(qrCodeProvider);
    final profile = ref.watch(profileProvider).valueOrNull;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppTheme.ink,
        body: SafeArea(
          bottom: false,
          child: qrAsync.when(
            loading: () => const QrCodeSkeleton(),
            error: (_, _) => _ErrorView(onRetry: () => ref.invalidate(qrCodeProvider)),
            data: (data) => _body(data, profile?.name ?? 'Cafe'),
          ),
        ),
        bottomNavigationBar: BottomNav(currentIndex: 3),
      ),
    );
  }

  Widget _body(Map<String, dynamic> data, String cafeName) {
    final qrUrl = data['qr_url'] as String;
    final serverEnabled = data['queue_enabled'] == true || data['queue_enabled'] == 1;
    final queueEnabled = _queuePending ?? serverEnabled;
    final busy = _activeAction != null;
    final isOwner = ref.watch(appAccountProvider).isOwner;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Text('Self Check-In QR', style: AppTheme.serif(22, color: Colors.white)),
        const SizedBox(height: 2),
        Text('Share at your counter for instant waitlist signup.',
            style: AppTheme.sans(12, color: Colors.white.withValues(alpha: 0.7))),
        const SizedBox(height: 16),
        // Opening and pausing the queue is a setting, so only the owner can flip it here.
        _AvailabilityBanner(
          enabled: queueEnabled,
          onChanged: _queuePending == null && isOwner ? _setQueueEnabled : null,
        ),
        const SizedBox(height: 16),
        _CardEntrance(
          child: RepaintBoundary(
            key: _cardKey,
            child: _BrandedQrCard(
              cafeName: cafeName,
              qrUrl: qrUrl,
              queueEnabled: queueEnabled,
              copied: _copied,
              onCopy: () => _copyLink(qrUrl),
              onEnableQueue: _queuePending == null && isOwner ? () => _setQueueEnabled(true) : null,
            ),
          ),
        ),
        const SizedBox(height: 16),
        // A closed queue shows a faded QR, so saving or sharing the image waits until it is open.
        QeButton(
          label: 'Download QR',
          variant: QeVariant.caramel,
          icon: LucideIcons.download,
          fullWidth: true,
          loading: _activeAction == 'download',
          onPressed: queueEnabled && !busy ? () => _download(cafeName) : null,
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: _DarkAction(
              icon: LucideIcons.share2,
              label: 'Share QR',
              loading: _activeAction == 'share',
              onTap: queueEnabled && !busy ? () => _share(cafeName, qrUrl) : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _DarkAction(
              icon: _copied ? LucideIcons.checkCircle2 : LucideIcons.copy,
              iconColor: _copied ? const Color(0xFF4ADE80) : null,
              label: _copied ? 'Copied' : 'Copy Link',
              onTap: () => _copyLink(qrUrl),
            ),
          ),
        ]),
      ],
    );
  }
}

// ── Queue availability banner ──────────────────────────────────────────────────

class _AvailabilityBanner extends StatelessWidget {
  final bool enabled;
  final ValueChanged<bool>? onChanged;
  const _AvailabilityBanner({required this.enabled, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: AppTheme.darkSurface,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: const Color(0x38E2954B)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Queue Availability',
                style: AppTheme.sans(10.5, weight: FontWeight.w600, color: Colors.white.withValues(alpha: 0.65))),
            const SizedBox(height: 2),
            Text(enabled ? 'Queue is currently OPEN' : 'Queue is currently closed',
                style: AppTheme.sans(13, weight: FontWeight.w800, color: Colors.white)),
          ]),
        ),
        const SizedBox(width: 12),
        QeToggle(value: enabled, onChanged: onChanged, semanticLabel: 'Queue availability'),
      ]),
    );
  }
}

// ── Branded QR card ────────────────────────────────────────────────────────────

/// Fades and lifts the card in once, when the page first shows it.
class _CardEntrance extends StatelessWidget {
  final Widget child;
  const _CardEntrance({required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: c),
      ),
      child: child,
    );
  }
}

class _BrandedQrCard extends StatelessWidget {
  final String cafeName;
  final String qrUrl;
  final bool queueEnabled;
  final bool copied;
  final VoidCallback onCopy;
  final VoidCallback? onEnableQueue;

  const _BrandedQrCard({
    required this.cafeName,
    required this.qrUrl,
    required this.queueEnabled,
    required this.copied,
    required this.onCopy,
    required this.onEnableQueue,
  });

  @override
  Widget build(BuildContext context) {
    // Gradient frame (2.5px) around the white card.
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xB3E2954B), Color(0x75B85D28), AppTheme.darkSurface],
          stops: [0, 0.55, 1],
        ),
        boxShadow: const [BoxShadow(offset: Offset(0, 20), blurRadius: 50, spreadRadius: -12, color: Color(0x8C000000))],
      ),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24)),
        child: Column(children: [
          _cafePill(),
          const SizedBox(height: 12),
          Text('Join Our Queue', textAlign: TextAlign.center, style: AppTheme.serif(23, color: AppTheme.ink)),
          const SizedBox(height: 2),
          Text('Scan to join the waiting list.',
              textAlign: TextAlign.center, style: AppTheme.sans(13, color: AppTheme.body)),
          const SizedBox(height: 16),
          _QrFrame(qrUrl: qrUrl, open: queueEnabled, onEnableQueue: onEnableQueue),
          const SizedBox(height: 16),
          _footer(),
        ]),
      ),
    );
  }

  Widget _cafePill() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: AppTheme.accentSoft, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(LucideIcons.qrCode, size: 14, color: AppTheme.brown),
          const SizedBox(width: 6),
          Flexible(
            child: Text(cafeName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sans(11.5, weight: FontWeight.w800, color: AppTheme.brown)),
          ),
        ]),
      );

  Widget _footer() => Container(
        width: double.infinity,
        padding: const EdgeInsets.only(top: 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xB3E6D9CA)))),
        child: Column(children: [
          Text(cafeName,
              textAlign: TextAlign.center,
              style: AppTheme.sans(13.5, weight: FontWeight.w700, color: AppTheme.ink)),
          const SizedBox(height: 4),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 225),
              child: Text(qrUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.sans(11.5, weight: FontWeight.w600, color: AppTheme.muted)),
            ),
            const SizedBox(width: 6),
            Semantics(
              button: true,
              label: 'Copy link',
              child: QePressable(
                scale: 0.9,
                onTap: onCopy,
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(color: AppTheme.sand, borderRadius: BorderRadius.circular(8)),
                  child: Icon(copied ? LucideIcons.check : LucideIcons.copy, size: 14, color: AppTheme.brown),
                ),
              ),
            ),
          ]),
        ]),
      );
}

/// Ink-on-oat QR with the QueueEasy mark in the centre; faded with an "Enable Queue" overlay when closed.
class _QrFrame extends StatelessWidget {
  final String qrUrl;
  final bool open;
  final VoidCallback? onEnableQueue;
  const _QrFrame({required this.qrUrl, required this.open, required this.onEnableQueue});

  @override
  Widget build(BuildContext context) {
    final qr = Stack(alignment: Alignment.center, children: [
      QrImageView(
        data: qrUrl,
        version: QrVersions.auto,
        size: 188,
        padding: EdgeInsets.zero,
        backgroundColor: AppTheme.cream,
        // High error correction keeps the code readable under the centre logo.
        errorCorrectionLevel: QrErrorCorrectLevel.H,
        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppTheme.ink),
        dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppTheme.ink),
      ),
      Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.border),
          boxShadow: const [
            BoxShadow(offset: Offset(0, 4), blurRadius: 6, spreadRadius: -1, color: Color(0x1A000000)),
            BoxShadow(offset: Offset(0, 2), blurRadius: 4, spreadRadius: -2, color: Color(0x1A000000)),
          ],
        ),
        child: const QueueEasyMark(size: 34),
      ),
    ]);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.cream,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border, width: 2),
      ),
      child: Stack(alignment: Alignment.center, children: [
        AnimatedOpacity(
          duration: const Duration(milliseconds: 300),
          opacity: open ? 1 : 0.2,
          child: ImageFiltered(
            enabled: !open,
            imageFilter: ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2),
            child: qr,
          ),
        ),
        if (!open)
          Positioned.fill(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text('Queue is currently closed.',
                    textAlign: TextAlign.center,
                    style: AppTheme.sans(14, weight: FontWeight.w800, color: AppTheme.ink)),
                const SizedBox(height: 12),
                QeButton(label: 'Enable Queue', size: QeSize.sm, onPressed: onEnableQueue),
              ]),
            ),
          ),
      ]),
    );
  }
}

// ── Dark secondary action ──────────────────────────────────────────────────────

class _DarkAction extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final bool loading;
  final VoidCallback? onTap;

  const _DarkAction({required this.icon, required this.label, required this.onTap, this.iconColor, this.loading = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null && !loading;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: enabled || loading ? 1 : 0.5,
        child: QePressable(
          onTap: enabled ? onTap : null,
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              color: AppTheme.darkSurface,
              borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
              border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (loading)
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.amber))
              else
                Icon(icon, size: 16, color: iconColor ?? AppTheme.amber),
              const SizedBox(width: 6),
              Text(label, style: AppTheme.sans(13.5, weight: FontWeight.w600, color: Colors.white)),
            ]),
          ),
        ),
      ),
    );
  }
}

// ── Error state ────────────────────────────────────────────────────────────────

class _ErrorView extends StatelessWidget {
  final VoidCallback onRetry;
  const _ErrorView({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const QeIconTile(
            icon: LucideIcons.wifiOff,
            size: 44,
            iconSize: 20,
            radius: 16,
            bg: AppTheme.darkSurface,
            fg: AppTheme.amber,
          ),
          const SizedBox(height: 12),
          Text('Could not load QR code', style: AppTheme.sans(15, weight: FontWeight.w700, color: Colors.white)),
          const SizedBox(height: 4),
          Text('Check your connection and try again.',
              textAlign: TextAlign.center,
              style: AppTheme.sans(12.5, color: Colors.white.withValues(alpha: 0.7))),
          const SizedBox(height: 16),
          QeButton(
            label: 'Retry',
            variant: QeVariant.caramel,
            size: QeSize.sm,
            icon: LucideIcons.rotateCw,
            onPressed: onRetry,
          ),
        ]),
      ),
    );
  }
}
