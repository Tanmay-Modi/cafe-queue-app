import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/app_theme.dart';
import '../../config/indian_mobile.dart';
import '../../models/queue_action_result.dart';
import '../../models/queue_entry.dart';
import '../widgets/qe_ui.dart';
import '../widgets/queue_wait_labels.dart';
import 'widgets/edit_customer_sheet.dart';
import '../../providers/auth_provider.dart';
import '../../providers/queue_provider.dart';
import '../../providers/providers.dart';
import '../widgets/shared.dart';
import '../widgets/undo_snack_bar.dart';
import 'widgets/queue_detail_skeleton.dart';
import '../../providers/tables_provider.dart';
import '../tables/widgets/pick_tables_sheet.dart';
import '../tables/widgets/table_actions_card.dart';
import '../tables/widgets/table_sheets.dart';
import '../widgets/ai_call_badge.dart';

class QueueDetailScreen extends ConsumerStatefulWidget {
  final int entryId;
  const QueueDetailScreen({super.key, required this.entryId});

  @override
  ConsumerState<QueueDetailScreen> createState() => _QueueDetailScreenState();
}

class _QueueDetailScreenState extends ConsumerState<QueueDetailScreen> {
  late Future<QueueEntry> _entryFuture;
  bool _actionLoading = false;

  @override
  void initState() {
    super.initState();
    _entryFuture = ref.read(apiServiceProvider).getEntry(widget.entryId);
  }

  Future<void> _doAction(Future<QueueEntry> Function() action) async {
    setState(() => _actionLoading = true);
    try {
      final entry = await action();
      if (!mounted) return;
      setState(() {
        _entryFuture = Future.value(entry);
        _actionLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _actionLoading = false);
      // A table taken on another phone gets its own message; nothing was changed.
      AppSnackBar.error(context, tableChangedElsewhereMessage(e) ?? 'Action failed. Please try again.');
    }
  }

  /// Asks for the table(s) to keep when the cafe has free ones, then calls with the undo bar.
  Future<void> _callGuest(QueueEntry entry) async {
    final notifier = ref.read(queueProvider.notifier);
    final tableIds = await pickTablesForCall(context, ref, entry);
    if (tableIds == null || !mounted) return;
    await _doUndoableAction(
      action: () => notifier.call(entry.id, tableIds: tableIds),
      undo: () => notifier.undoCall(entry.id),
      doneMessage: '#${entry.queueNumber} ${entry.displayName} marked as called.',
    );
    if (tableIds.isNotEmpty) ref.invalidate(tablesProvider);
  }

  /// Runs Call, Cancel or No-show and shows the same undo bar as the queue list: an undo within
  /// the server's window takes the action back before the guest hears anything.
  Future<void> _doUndoableAction({
    required Future<QueueActionResult> Function() action,
    required Future<QueueEntry> Function() undo,
    required String doneMessage,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    QueueActionResult? result;
    await _doAction(() async => (result = await action()).entry);
    final done = result;
    if (done == null) return;
    final tableMode = ref.read(tableModeProvider);
    QueueEntry? undone;
    UndoSnackBar.show(
      messenger,
      message: doneMessage,
      warningAfterUndo: () => undone == null ? null : buildNoTableAfterRestoreWarning(undone!, tableMode: tableMode),
      onUndo: () async {
        final entry = undone = await undo();
        if (!mounted) return;
        setState(() {
          _entryFuture = Future.value(entry);
        });
      },
      visibleFor: done.undoWindow,
      messageHoldSeconds: done.messageHoldSeconds,
    );
  }

  /// Asks first with the design's confirm dialog, then runs [action].
  Future<void> _confirmThen({
    required String title,
    required String message,
    required String confirmLabel,
    required Future<void> Function() action,
    bool destructive = false,
  }) async {
    final ok = await qeConfirm(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      destructive: destructive,
    );
    if (ok && mounted) await action();
  }

  void _retry() {
    setState(() {
      _entryFuture = ref.read(apiServiceProvider).getEntry(widget.entryId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<QueueEntry>(
      future: _entryFuture,
      builder: (context, snap) {
        final entry = snap.data;
        return Scaffold(
          backgroundColor: AppTheme.cream,
          appBar: QePageHeader(
            title: 'Queue Details',
            subtitle: entry == null ? null : '#${entry.queueNumber} · Added at ${_formatTime(entry.createdAt)}',
          ),
          body: switch (snap) {
            _ when snap.hasError => _NotFound(onRetry: _retry),
            _ when entry == null => const QueueDetailSkeleton(),
            // During an action the entry stays visible; a thin bar shows progress and taps are blocked.
            _ => Stack(
                children: [
                  AbsorbPointer(absorbing: _actionLoading, child: _body(entry)),
                  if (_actionLoading)
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(minHeight: 3, semanticsLabel: 'Updating queue'),
                    ),
                ],
              ),
          },
        );
      },
    );
  }

  Widget _body(QueueEntry entry) {
    final canManageQueue = ref.watch(appAccountProvider).canManageQueue;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 64),
      children: [
        // A mistaken Call, Skip, Cancel or No-show can be undone right here, at the top.
        if ((entry.canUndoCall || entry.canRestore) && canManageQueue) ...[
          _mistakeUndoCard(entry),
          const SizedBox(height: 16),
        ],
        _infoCard(entry),
        if (entry.isActive && canManageQueue) ...[
          const SizedBox(height: 16),
          _actionsCard(entry),
        ],
        // A table manager only marks a called guest as seated.
        if (!canManageQueue && entry.status == 'called') ...[
          const SizedBox(height: 16),
          QeButton(
            label: 'Seat',
            icon: LucideIcons.checkCircle2,
            variant: QeVariant.caramel,
            fullWidth: true,
            onPressed: () => _doAction(() => ref.read(queueProvider.notifier).seat(entry.id)),
          ),
        ],
      ],
    );
  }

  // ── Info card: dark header + rows ──────────────────────────────────────────

  Widget _infoCard(QueueEntry entry) {
    final waitingNow = entry.status == 'waiting' || entry.status == 'next';
    final rows = <Widget>[
      // Tap the number to open the phone dialler with it.
      _InfoRow(
        icon: LucideIcons.phone,
        label: 'Phone',
        value: _formatPhone(entry.phone),
        valueColor: AppTheme.brown,
        onTap: () => _openDialler(entry.phone),
      ),
      _InfoRow(icon: LucideIcons.users, label: 'Party Size', value: guestsLabel(entry.partySize)),
      // The table(s) a called or seated guest was given.
      if (entry.tableNames.isNotEmpty) _InfoRow(icon: LucideIcons.armchair, label: 'Table', value: entry.tableNames.join(' + ')),
      _InfoRow(icon: LucideIcons.calendarDays, label: 'Added At', value: _formatTime(entry.createdAt)),
      _InfoRow(icon: LucideIcons.clock, label: 'Waiting Duration', valueWidget: _WaitingDuration(entry: entry)),
      // Same "ahead" and wait range the customer sees on their tracking page.
      _InfoRow(
        icon: LucideIcons.timer,
        label: 'Estimated Wait',
        value: waitingNow ? (QueueWaitLabels.buildWaitRange(entry) ?? '—') : '—',
      ),
      if (entry.isActive && entry.groupsAhead != null)
        _InfoRow(icon: LucideIcons.listOrdered, label: 'Ahead', value: QueueWaitLabels.buildGroupsAhead(entry.groupsAhead!)),
      if (entry.isActive && entry.etaSlower)
        const _InfoRow(icon: LucideIcons.hourglass, label: 'Tables', value: 'Freeing slower than usual'),
      _InfoRow(
        icon: entry.source == 'qr' ? LucideIcons.qrCode : LucideIcons.userPlus,
        label: 'Source',
        value: entry.source == 'qr' ? 'QR Scan' : 'Staff Added',
      ),
      if (entry.calledAt != null)
        _InfoRow(icon: LucideIcons.phoneCall, label: 'Called At', value: _formatTime(entry.calledAt!)),
      if (entry.aiCall != null)
        _InfoRow(icon: AiCallBadge.icon(entry.aiCall!.state), label: 'AI call', valueWidget: AiCallBadge(info: entry.aiCall!)),
      if (entry.seatedAt != null)
        _InfoRow(icon: LucideIcons.armchair, label: 'Seated At', value: _formatTime(entry.seatedAt!)),
      if (entry.cancelledAt != null)
        _InfoRow(icon: LucideIcons.xCircle, label: 'Cancelled At', value: _formatTime(entry.cancelledAt!)),
      if (entry.noShowAt != null)
        _InfoRow(icon: LucideIcons.userX, label: 'No-show At', value: _formatTime(entry.noShowAt!)),
    ];

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: AppTheme.card(
        shadow: const [BoxShadow(offset: Offset(0, 10), blurRadius: 28, spreadRadius: -10, color: Color(0x1A0F172A))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: AppTheme.ink,
          padding: const EdgeInsets.all(20),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('#${entry.queueNumber}', style: AppTheme.mono(12.5, weight: FontWeight.w800, color: AppTheme.amber)),
                const SizedBox(height: 2),
                Text(entry.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.serif(22, color: Colors.white)),
              ]),
            ),
            const SizedBox(width: 12),
            QeStatusBadge(status: entry.status, medium: true, onDark: true),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const Divider(height: 1, thickness: 1, color: AppTheme.border),
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 12, bottom: i == rows.length - 1 ? 0 : 12),
                child: rows[i],
              ),
            ],
          ]),
        ),
      ]),
    );
  }

  // ── Undo a mistake ─────────────────────────────────────────────────────────

  /// What just happened to the guest, in the owner's words.
  String _mistakeTitle(QueueEntry entry) => switch (entry.status) {
        'called' => '#${entry.queueNumber} was called',
        'skipped' => '#${entry.queueNumber} was skipped',
        'cancelled' => '#${entry.queueNumber} was cancelled',
        'no_show' => '#${entry.queueNumber} was marked no-show',
        _ => '#${entry.queueNumber}',
      };

  /// Soft card at the top: "Was this a mistake? Undo" brings the guest back to the same place.
  Widget _mistakeUndoCard(QueueEntry entry) {
    final notifier = ref.read(queueProvider.notifier);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
      decoration: BoxDecoration(
        color: AppTheme.accentSoft,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: AppTheme.amber.withValues(alpha: 0.45)),
      ),
      child: Row(children: [
        const QeIconTile(icon: LucideIcons.rotateCcw, bg: Colors.white, size: 40, iconSize: 18, radius: 14),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_mistakeTitle(entry), style: AppTheme.sans(14, weight: FontWeight.w700, color: AppTheme.ink)),
            const SizedBox(height: 2),
            Text(
              entry.canUndoCall
                  ? 'Called by mistake? Undo Call moves them back to the queue, same place.'
                  : 'Was this a mistake? Restore puts them back in the same place.',
              style: AppTheme.sans(12, color: AppTheme.body),
            ),
          ]),
        ),
        const SizedBox(width: 10),
        QeButton(
          label: entry.canUndoCall ? 'Undo Call' : 'Restore',
          size: QeSize.sm,
          icon: LucideIcons.undo2,
          onPressed: () => _undoMistake(
            () => entry.canUndoCall ? notifier.undoCall(entry.id) : notifier.restore(entry.id),
          ),
        ),
      ]),
    );
  }

  /// Opens the edit modal and shows the saved details.
  Future<void> _editDetails(QueueEntry entry) async {
    final updated = await showEditCustomerSheet(context, entry);
    if (updated == null || !mounted) return;
    // A block body: an arrow returning the Future makes setState throw before the screen redraws.
    setState(() {
      _entryFuture = Future.value(updated);
    });
    AppSnackBar.success(context, 'Customer details updated');
  }

  /// Runs the undo; if someone already changed the guest, shows the latest state instead of an error.
  Future<void> _undoMistake(Future<QueueEntry> Function() undo) async {
    setState(() => _actionLoading = true);
    try {
      final entry = await undo();
      if (!mounted) return;
      setState(() {
        _entryFuture = Future.value(entry);
        _actionLoading = false;
      });
      final warning = buildNoTableAfterRestoreWarning(entry, tableMode: ref.read(tableModeProvider));
      if (warning != null) {
        AppSnackBar.error(context, warning);
      } else {
        AppSnackBar.success(context, 'Done. #${entry.queueNumber} is back in the queue.');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _entryFuture = ref.read(apiServiceProvider).getEntry(widget.entryId);
        _actionLoading = false;
      });
      AppSnackBar.info(context, 'This guest was already updated.');
    }
  }

  // ── Actions card ───────────────────────────────────────────────────────────

  /// Call for waiting/next, Seat only once called (server rule); No-show, Cancel and Edit while in line;
  /// Skip for waiting/next.
  Widget _actionsCard(QueueEntry entry) {
    final notifier = ref.read(queueProvider.notifier);
    final inLine = entry.status == 'waiting' || entry.status == 'next';
    final token = '#${entry.queueNumber}';

    final small = <Widget>[
      if (entry.canEdit)
        QeButton(
          label: 'Edit',
          icon: LucideIcons.pencil,
          variant: QeVariant.secondary,
          size: QeSize.sm,
          fullWidth: true,
          onPressed: () => _editDetails(entry),
        ),
      QeButton(
        label: 'No-show',
        icon: LucideIcons.userX,
        iconColor: const Color(0xFF7C3AED),
        variant: QeVariant.secondary,
        size: QeSize.sm,
        fullWidth: true,
        onPressed: () => _confirmThen(
          title: 'Mark Guest as No-show?',
          message: '${entry.displayName} ($token) will be recorded as a no show.',
          confirmLabel: 'Mark No-show',
          action: () => _doUndoableAction(
            action: () => notifier.noShow(entry.id),
            undo: () => notifier.restore(entry.id),
            doneMessage: '$token ${entry.displayName} marked as no show.',
          ),
        ),
      ),
      QeButton(
        label: 'Cancel',
        icon: LucideIcons.xCircle,
        variant: QeVariant.destructive,
        size: QeSize.sm,
        fullWidth: true,
        // The screen stays open so the "Undo" card is visible if this was a mistake.
        onPressed: () => _confirmThen(
          title: 'Cancel Customer Queue?',
          message: "Are you sure you want to cancel ${entry.displayName}'s queue spot ($token)?",
          confirmLabel: 'Cancel Queue',
          destructive: true,
          action: () => _doUndoableAction(
            action: () => notifier.cancel(entry.id),
            undo: () => notifier.restore(entry.id),
            doneMessage: '$token ${entry.displayName} cancelled.',
          ),
        ),
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.card(
        shadow: const [BoxShadow(offset: Offset(0, 6), blurRadius: 18, spreadRadius: -8, color: Color(0x0F0F172A))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        QeButton(
          label: 'Call',
          icon: LucideIcons.phoneCall,
          fullWidth: true,
          onPressed: inLine ? () => _callGuest(entry) : null,
        ),
        const SizedBox(height: 10),
        QeButton(
          label: 'Seat',
          icon: LucideIcons.checkCircle2,
          variant: QeVariant.caramel,
          fullWidth: true,
          onPressed: entry.status == 'called' ? () => _doAction(() => notifier.seat(entry.id)) : null,
        ),
        const SizedBox(height: 10),
        const Divider(height: 1, thickness: 1, color: AppTheme.border),
        const SizedBox(height: 18),
        Row(children: [
          for (var i = 0; i < small.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(child: small[i]),
          ],
        ]),
        if (inLine) ...[
          const SizedBox(height: 8),
          QeButton(
            label: 'Skip for Now',
            icon: LucideIcons.skipForward,
            variant: QeVariant.tertiary,
            size: QeSize.sm,
            fullWidth: true,
            onPressed: () => _confirmThen(
              title: 'Skip This Guest?',
              message: '${entry.displayName} ($token) will be skipped. You can restore them later today.',
              confirmLabel: 'Skip',
              action: () => _doAction(() => notifier.skip(entry.id)),
            ),
          ),
        ],
      ]),
    );
  }

  /// Opens the phone dialler with the guest's number filled in (staff still tap Call themselves).
  Future<void> _openDialler(String phone) async {
    final number = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final opened = number.isNotEmpty && await launchUrl(Uri(scheme: 'tel', path: number));
    if (!opened && mounted) {
      AppSnackBar.error(context, 'Could not open the phone app on this device.');
    }
  }

  /// "+91 98765 43210"; other formats are shown as saved.
  static String _formatPhone(String phone) {
    final d = IndianMobile.localDigits(phone);
    return d.length == 10 ? '+91 ${d.substring(0, 5)} ${d.substring(5)}' : phone;
  }

  static String _formatTime(DateTime dt) {
    final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    final a = dt.hour < 12 ? 'AM' : 'PM';
    return '$h:$m $a';
  }
}

/// One info row: sand icon tile, muted label, bold value on the right (optionally tappable).
class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? value;
  final Widget? valueWidget;
  final Color valueColor;
  final VoidCallback? onTap;

  const _InfoRow({
    required this.icon,
    required this.label,
    this.value,
    this.valueWidget,
    this.valueColor = AppTheme.ink,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final row = Row(children: [
      QeIconTile(icon: icon),
      const SizedBox(width: 10),
      Text(label, style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.muted)),
      const SizedBox(width: 12),
      Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: valueWidget ??
              Text(value ?? '',
                  textAlign: TextAlign.right,
                  style: AppTheme.mono(14, weight: FontWeight.w700, color: valueColor)),
        ),
      ),
    ]);
    return onTap == null ? row : QePressable(onTap: onTap, scale: 0.98, child: row);
  }
}

/// Minutes from joining until now (live while in line) or until the guest's last status change.
class _WaitingDuration extends StatefulWidget {
  final QueueEntry entry;
  const _WaitingDuration({required this.entry});

  @override
  State<_WaitingDuration> createState() => _WaitingDurationState();
}

class _WaitingDurationState extends State<_WaitingDuration> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(_WaitingDuration old) {
    super.didUpdateWidget(old);
    _syncTicker();
  }

  /// Ticks every 30 s only while the guest is still in line.
  void _syncTicker() {
    if (widget.entry.isActive) {
      _ticker ??= Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final end = e.isActive ? DateTime.now() : (e.seatedAt ?? e.cancelledAt ?? e.noShowAt ?? e.calledAt ?? DateTime.now());
    final minutes = end.difference(e.createdAt).inMinutes.clamp(0, 1 << 31);
    final text = minutes < 60 ? '$minutes min' : '${minutes ~/ 60}h ${minutes % 60}m';
    return Text(text, style: AppTheme.mono(14, weight: FontWeight.w700, color: AppTheme.ink));
  }
}

/// Shown when the entry cannot be loaded (deleted, another cafe's, or offline).
class _NotFound extends StatelessWidget {
  final VoidCallback onRetry;
  const _NotFound({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('Customer record not found.', style: AppTheme.sans(14, weight: FontWeight.w600, color: AppTheme.body)),
          const SizedBox(height: 16),
          QeButton(label: 'Return to Queue', onPressed: () => context.go('/queue')),
          const SizedBox(height: 6),
          QeButton(label: 'Try Again', variant: QeVariant.tertiary, size: QeSize.sm, onPressed: onRetry),
        ]),
      ),
    );
  }
}
