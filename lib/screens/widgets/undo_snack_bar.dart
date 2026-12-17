import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../config/app_theme.dart';
import 'qe_ui.dart';
import 'shared.dart';

/// The design's dark Undo toast ("#5 marked as called. · Undo") after an owner action, so a mistaken
/// tap can be fixed in one tap. A caramel bar along the bottom shrinks over the time it stays.
///
/// The server holds the guest's WhatsApp/SMS until the toast closes, so an Undo tapped while it is
/// visible means the guest gets no message at all.
class UndoSnackBar {
  UndoSnackBar._();

  /// How long the toast stays when the server does not say (older servers).
  static const Duration defaultVisibleFor = Duration(seconds: 8);

  /// Shows [message] with an Undo pill that runs [onUndo].
  ///
  /// [visibleFor] is the server's undo window. With [messageHoldSeconds] the toast counts down to the
  /// guest's message; without it (the cafe sends no messages) it simply asks "Was this a mistake?".
  /// If the guest was already changed (for example restored from the detail screen), it says so calmly.
  /// [warningAfterUndo], read after a successful undo, replaces the reply when it returns a text.
  /// Takes the messenger (read before the action) because the card may be rebuilt away after it.
  ///
  /// A floating snack bar of the screen's Scaffold, so it sits just above the bottom dock.
  static void show(
    ScaffoldMessengerState messenger, {
    required String message,
    required Future<void> Function() onUndo,
    Duration? visibleFor,
    int? messageHoldSeconds,
    String? Function()? warningAfterUndo,
  }) {
    final duration = visibleFor ?? defaultVisibleFor;

    Future<void> undo() async {
      messenger.hideCurrentSnackBar();
      String reply;
      try {
        await onUndo();
        reply = messageHoldSeconds != null
            ? 'Undone. Guest is back, no message sent.'
            : 'Undone. Guest is back in place.';
      } catch (_) {
        reply = 'This guest was already updated.';
      }
      final warning = warningAfterUndo?.call();
      if (!messenger.mounted) return;
      if (warning != null) {
        AppSnackBar.error(messenger.context, warning);
      } else {
        AppSnackBar.success(messenger.context, reply);
      }
    }

    // The toast takes the small toast's place at the bottom, so the two never overlap.
    AppSnackBar.dismiss();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: duration,
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppTheme.brownDark,
        elevation: 12,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 18),
        padding: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppTheme.darkSurface),
        ),
        content: _UndoToast(
          message: message,
          duration: duration,
          messageHoldSeconds: messageHoldSeconds,
          onUndo: undo,
        ),
      ));
  }
}

class _UndoToast extends StatelessWidget {
  const _UndoToast({
    required this.message,
    required this.duration,
    required this.messageHoldSeconds,
    required this.onUndo,
  });

  final String message;
  final Duration duration;
  final int? messageHoldSeconds;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Row(children: [
          const Icon(LucideIcons.checkCircle2, size: 16, color: AppTheme.amber),
          const SizedBox(width: 10),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(message,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.sans(12.5, weight: FontWeight.w600, color: Colors.white)),
              const SizedBox(height: 2),
              _UndoHint(messageHoldSeconds: messageHoldSeconds),
            ]),
          ),
          const SizedBox(width: 12),
          // One big target and no close button next to it: a hurried tap cannot hit the wrong one.
          // The toast closes by itself when its time is up.
          Semantics(
            button: true,
            label: 'Undo',
            excludeSemantics: true,
            child: QePressable(
              onTap: onUndo,
              child: Container(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 96),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(color: AppTheme.amber, borderRadius: BorderRadius.circular(14)),
                child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(LucideIcons.rotateCcw, size: 18, color: AppTheme.ink),
                  const SizedBox(width: 6),
                  Text('Undo', style: AppTheme.sans(16, weight: FontWeight.w800, color: AppTheme.ink)),
                ]),
              ),
            ),
          ),
        ]),
      ),
      // Shrinks from full width to nothing over the time the toast stays.
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: duration,
        builder: (_, v, _) => Container(
          height: 3,
          color: AppTheme.darkSurface,
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(widthFactor: v, child: Container(color: AppTheme.amber)),
        ),
      ),
    ]);
  }
}

/// Second line of the toast: a live countdown to the guest's message, or "Was this a mistake?".
class _UndoHint extends StatefulWidget {
  const _UndoHint({required this.messageHoldSeconds});

  final int? messageHoldSeconds;

  @override
  State<_UndoHint> createState() => _UndoHintState();
}

class _UndoHintState extends State<_UndoHint> {
  Timer? _ticker;
  late int _secondsLeft = widget.messageHoldSeconds ?? 0;

  @override
  void initState() {
    super.initState();
    if (widget.messageHoldSeconds != null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) return;
        setState(() => _secondsLeft = _secondsLeft > 0 ? _secondsLeft - 1 : 0);
        if (_secondsLeft == 0) timer.cancel();
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String text;
    if (widget.messageHoldSeconds == null) {
      text = 'Was this a mistake?';
    } else if (_secondsLeft > 0) {
      text = 'Message to guest in ${_secondsLeft}s';
    } else {
      text = 'Message is being sent to the guest';
    }

    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppTheme.mono(11, weight: FontWeight.w500, color: Colors.white.withValues(alpha: 0.6)),
    );
  }
}
