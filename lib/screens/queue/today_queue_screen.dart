import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../config/app_theme.dart';
import '../../models/queue_action_result.dart';
import '../../models/queue_entry.dart';
import '../../providers/auth_provider.dart';
import '../../providers/queue_provider.dart';
import '../../providers/tables_provider.dart';
import '../dashboard/widgets/queue_open_state.dart';
import '../tables/widgets/pick_tables_sheet.dart';
import '../tables/widgets/table_sheets.dart';
import '../widgets/live_refresh.dart';
import '../widgets/qe_ui.dart';
import '../widgets/shared.dart';
import '../widgets/undo_snack_bar.dart';
import 'widgets/ready_tables_panel.dart';
import 'widgets/queue_list_skeleton.dart';
import '../widgets/ai_call_badge.dart';

/// Filter pills of the queue list. Active (the default) is everyone still in the queue: waiting, next and
/// called. Waiting includes "next"; Cancelled includes no-show and skipped.
enum QueueFilter {
  active('Active'),
  all('All'),
  waiting('Waiting'),
  called('Called'),
  seated('Seated'),
  cancelled('Cancelled');

  const QueueFilter(this.label);
  final String label;

  bool matches(String status) => switch (this) {
        QueueFilter.active => status == 'waiting' || status == 'next' || status == 'called',
        QueueFilter.all => true,
        QueueFilter.waiting => status == 'waiting' || status == 'next',
        QueueFilter.called => status == 'called',
        QueueFilter.seated => status == 'seated',
        QueueFilter.cancelled => status == 'cancelled' || status == 'no_show' || status == 'skipped',
      };
}

/// The queue list's filter. Kept while switching tabs; the Dashboard cards set it before opening the list.
final queueFilterProvider = StateProvider<QueueFilter>((ref) => QueueFilter.active);

/// Calls [entry] and offers Undo for the server's undo window. Shared with the Dashboard and the
/// Ready tables panel. When the cafe has free tables, the table(s) are picked first; the suggested ones
/// ([preselectedTableIds], else the best fit) are ticked already.
/// Notifiers are read first: the calling card may be gone by the time Undo is tapped.
Future<void> callGuestWithUndo(BuildContext context, WidgetRef ref, QueueEntry entry, {Set<int>? preselectedTableIds}) async {
  final messenger = ScaffoldMessenger.of(context);
  final queue = ref.read(queueProvider.notifier);
  // Only the owner has the Dashboard; reading it for staff would ask the server for a page they cannot open.
  final dashboard = ref.read(appAccountProvider).isOwner ? ref.read(dashboardProvider.notifier) : null;
  final tableIds = await pickTablesForCall(context, ref, entry, preselectedTableIds: preselectedTableIds);
  if (tableIds == null) return;

  final QueueActionResult result;
  try {
    result = await queue.call(entry.id, tableIds: tableIds);
  } catch (e) {
    // A table taken on another phone meanwhile: nothing changed, so say so and refresh the tables.
    if (tableIds.isNotEmpty && context.mounted && tableChangedElsewhereMessage(e) != null) {
      showTableActionError(context, ref, e);
      return;
    }
    rethrow;
  }
  if (tableIds.isNotEmpty) ref.invalidate(tablesProvider);
  final tables = result.entry.tableNames;
  UndoSnackBar.show(
    messenger,
    message: '#${entry.queueNumber} ${entry.displayName} marked as called${tables.isEmpty ? '' : ' to ${tables.join(' + ')}'}.',
    onUndo: () async {
      await queue.undoCall(entry.id);
      dashboard?.reload();
    },
    visibleFor: result.undoWindow,
    messageHoldSeconds: result.messageHoldSeconds,
  );
}

/// Minutes since [from], never negative.
int minutesSince(DateTime from) {
  final m = DateTime.now().difference(from).inMinutes;
  return m < 0 ? 0 : m;
}

enum _Sort {
  queueOrder('Queue Order'),
  longestWait('Longest Wait Time'),
  largestParty('Largest Party Size');

  const _Sort(this.label);
  final String label;
}

class TodayQueueScreen extends ConsumerStatefulWidget {
  const TodayQueueScreen({super.key});

  @override
  ConsumerState<TodayQueueScreen> createState() => _TodayQueueScreenState();
}

class _TodayQueueScreenState extends ConsumerState<TodayQueueScreen>
    with WidgetsBindingObserver, RouteAware, LiveRefresh {
  final _searchCtrl = TextEditingController();
  String _search = '';
  bool _searchShown = true;
  _Sort _sort = _Sort.queueOrder;
  int _minute = DateTime.now().minute;

  /// Re-reads the list (and the tables, for the Ready tables panel) in the background; an error view keeps
  /// its own retry. Also redraws once a minute so "Waiting 12 min" keeps counting.
  @override
  void liveRefresh() {
    if (ref.read(queueProvider).hasValue) {
      ref.read(queueProvider.notifier).silentRefresh();
    }
    if (_showsReadyTables && ref.read(tablesProvider).hasValue) {
      ref.read(tablesProvider.notifier).silentRefresh();
    }
    final now = DateTime.now().minute;
    if (now != _minute) setState(() => _minute = now);
  }

  /// The Ready tables panel is for whoever calls guests, when the cafe uses tables.
  bool get _showsReadyTables => ref.read(appAccountProvider).canManageQueue && ref.read(tableModeProvider);

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _setSearch(String value) {
    if (_searchCtrl.text != value) _searchCtrl.text = value;
    setState(() => _search = value);
  }

  void _showAll() {
    ref.read(queueFilterProvider.notifier).state = QueueFilter.all;
    _setSearch('');
  }

  @override
  Widget build(BuildContext context) {
    final queueAsync = ref.watch(queueProvider);

    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: QePageHeader(
        title: "Today's Queue",
        subtitle: 'Manage your customers and table flow.',
        showBack: false,
        titleSize: 22,
        actions: [
          QeIconButton(
            icon: LucideIcons.search,
            label: 'Toggle search bar',
            tone: _searchShown ? QeTone.cream : QeTone.light,
            onTap: () {
              // A hidden search bar must not keep filtering the list.
              if (_searchShown) _setSearch('');
              setState(() => _searchShown = !_searchShown);
            },
          ),
          Builder(builder: (anchor) => QeIconButton(
                icon: LucideIcons.slidersHorizontal,
                label: 'Sort options',
                tone: _sort == _Sort.queueOrder ? QeTone.light : QeTone.cream,
                onTap: () => _openSortMenu(anchor),
              )),
          Builder(builder: (anchor) => QeIconButton(
                icon: LucideIcons.moreHorizontal,
                label: 'More queue options',
                tone: QeTone.light,
                onTap: () => _openMoreMenu(anchor),
              )),
        ],
      ),
      body: Stack(children: [
        Positioned.fill(
          child: queueAsync.when(
            loading: () => const QueueListSkeleton(label: 'Loading queue'),
            error: (e, _) => _errorView(e),
            data: _content,
          ),
        ),
        Positioned(right: 16, bottom: 14, child: QeAddCustomerFab(onTap: () => context.push('/queue/add'))),
      ]),
      bottomNavigationBar: const BottomNav(currentIndex: 1),
    );
  }

  // ── Menus ─────────────────────────────────────────────────────────────────

  Future<void> _openSortMenu(BuildContext anchor) async {
    final picked = await _showDropdown<_Sort>(anchor, width: 192, builder: (ctx) => [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text('SORT QUEUE BY',
                style: AppTheme.sans(10.5, weight: FontWeight.w700, color: AppTheme.muted, letterSpacing: 0.5)),
          ),
          for (final s in _Sort.values)
            _MenuItem(
              label: s.label,
              selected: s == _sort,
              onTap: () => Navigator.of(ctx).pop(s),
            ),
        ]);
    if (picked != null && mounted) setState(() => _sort = picked);
  }

  Future<void> _openMoreMenu(BuildContext anchor) async {
    final open = ref.read(queueOpenProvider).valueOrNull;
    final picked = await _showDropdown<String>(anchor, width: 208, builder: (ctx) => [
          _MenuItem(label: 'Add Customer', icon: LucideIcons.userPlus, onTap: () => Navigator.of(ctx).pop('add')),
          _MenuItem(label: 'View Queue History', icon: LucideIcons.history, onTap: () => Navigator.of(ctx).pop('history')),
          // Opening and pausing the queue is a setting, so only the owner does it.
          if (open != null && ref.read(appAccountProvider).isOwner)
            _MenuItem(
              label: open ? 'Pause Queue' : 'Open Queue',
              icon: open ? LucideIcons.pause : LucideIcons.play,
              trailing: Text(open ? 'OPEN' : 'CLOSED',
                  style: AppTheme.sans(10.5, weight: FontWeight.w800, color: open ? AppTheme.green : AppTheme.red)),
              onTap: () => Navigator.of(ctx).pop('toggle'),
            ),
        ]);
    if (!mounted) return;
    switch (picked) {
      case 'add':
        context.push('/queue/add');
      case 'history':
        context.push('/queue/history');
      case 'toggle':
        toggleQueueOpen(context, ref);
    }
  }

  // ── Content ───────────────────────────────────────────────────────────────

  List<QueueEntry> _visible(List<QueueEntry> entries, QueueFilter filter) {
    final q = _search.trim().toLowerCase();
    final token = q.startsWith('#') ? q.substring(1) : q;
    final list = entries.where((e) {
      if (!filter.matches(e.status)) return false;
      if (q.isEmpty) return true;
      return e.displayName.toLowerCase().contains(q) ||
          e.phone.contains(q) ||
          (token.isNotEmpty && '${e.queueNumber}'.startsWith(token));
    }).toList();

    // List.sort is not stable, so ties fall back to the server's queue order.
    final order = {for (var i = 0; i < entries.length; i++) entries[i].id: i};
    int byOrder(QueueEntry a, QueueEntry b) => order[a.id]!.compareTo(order[b.id]!);
    switch (_sort) {
      case _Sort.queueOrder:
        break;
      case _Sort.longestWait:
        list.sort((a, b) {
          final c = a.createdAt.compareTo(b.createdAt);
          return c != 0 ? c : byOrder(a, b);
        });
      case _Sort.largestParty:
        list.sort((a, b) {
          final c = b.partySize.compareTo(a.partySize);
          return c != 0 ? c : byOrder(a, b);
        });
    }
    return list;
  }

  Widget _content(List<QueueEntry> entries) {
    final filter = ref.watch(queueFilterProvider);
    final counts = {for (final f in QueueFilter.values) f: entries.where((e) => f.matches(e.status)).length};
    final visible = _visible(entries, filter);
    final filtered = filter != QueueFilter.all || _search.trim().isNotEmpty;

    return RefreshIndicator(
      color: AppTheme.brown,
      onRefresh: () => ref.read(queueProvider.notifier).refresh(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          _SummaryStrip(
            total: counts[QueueFilter.all]!,
            waiting: counts[QueueFilter.waiting]!,
            called: counts[QueueFilter.called]!,
            seated: counts[QueueFilter.seated]!,
          ),
          if (ref.watch(appAccountProvider).canManageQueue && ref.watch(tableModeProvider)) const ReadyTablesPanel(),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: _searchShown
                ? Padding(padding: const EdgeInsets.only(top: 14), child: _searchField())
                : const SizedBox(width: double.infinity),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: QueueFilter.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final f = QueueFilter.values[i];
                return _FilterPill(
                  label: f.label,
                  count: counts[f]!,
                  selected: f == filter,
                  onTap: () => ref.read(queueFilterProvider.notifier).state = f,
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          if (visible.isEmpty)
            QeEmptyCard(
              title: 'No matching guests found',
              message: 'Try adjusting your search or filter, or add a walk-in guest.',
              actions: [
                if (filtered)
                  QeButton(label: 'Show All', variant: QeVariant.secondary, size: QeSize.sm, onPressed: _showAll),
                QeButton(
                  label: 'Add Customer',
                  size: QeSize.sm,
                  icon: LucideIcons.userPlus,
                  onPressed: () => context.push('/queue/add'),
                ),
              ],
            )
          else
            for (final e in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _QueueCard(key: ValueKey(e.id), entry: e),
              ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(children: [
        const SizedBox(width: 14),
        const Icon(LucideIcons.search, size: 16, color: AppTheme.muted),
        Expanded(
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _search = v),
            style: AppTheme.sans(13.5, weight: FontWeight.w500, color: AppTheme.ink),
            decoration: InputDecoration(
              hintText: 'Search customer or queue number...',
              hintStyle: AppTheme.sans(13.5, weight: FontWeight.w500, color: AppTheme.ink.withValues(alpha: 0.5)),
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            ),
          ),
        ),
        if (_search.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: QeIconButton(
              icon: LucideIcons.x,
              label: 'Clear search',
              size: 32,
              iconSize: 16,
              tone: QeTone.light,
              onTap: () => _setSearch(''),
            ),
          ),
      ]),
    );
  }

  Widget _errorView(Object e) {
    scheduleRetry(() => ref.read(queueProvider.notifier).refresh());
    final raw = e.toString();
    final isNetwork = raw.contains('SocketException') || raw.contains('connection') || raw.contains('connect');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: QeEmptyCard(
          icon: isNetwork ? LucideIcons.wifiOff : LucideIcons.triangleAlert,
          title: isNetwork ? 'No connection to server' : 'Something went wrong',
          message: 'Retrying automatically...',
          actions: [
            QeButton(
              label: 'Retry Now',
              variant: QeVariant.secondary,
              size: QeSize.sm,
              icon: LucideIcons.rotateCcw,
              onPressed: () {
                cancelRetry();
                ref.read(queueProvider.notifier).refresh();
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ── Dropdown menu ─────────────────────────────────────────────────────────────

/// The design's dropdown: a white card under [anchor], right aligned, fading and scaling in.
Future<T?> _showDropdown<T>(BuildContext anchor, {required double width, required List<Widget> Function(BuildContext) builder}) {
  final box = anchor.findRenderObject()! as RenderBox;
  final rect = box.localToGlobal(Offset.zero) & box.size;
  final screenWidth = MediaQuery.sizeOf(anchor).width;

  return showGeneralDialog<T>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'Close menu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (ctx, _, _) => Stack(children: [
      Positioned(
        top: rect.bottom + 8,
        right: screenWidth - rect.right,
        width: width,
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: AppTheme.card(shadow: const [
              BoxShadow(offset: Offset(0, 20), blurRadius: 25, spreadRadius: -5, color: Color(0x1A000000)),
              BoxShadow(offset: Offset(0, 8), blurRadius: 10, spreadRadius: -6, color: Color(0x1A000000)),
            ]),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: builder(ctx),
            ),
          ),
        ),
      ),
    ]),
    transitionBuilder: (_, anim, _, child) {
      final t = Curves.easeOut.transform(anim.value);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - t)),
          child: Transform.scale(scale: 0.96 + 0.04 * t, alignment: Alignment.topRight, child: child),
        ),
      );
    },
  );
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({required this.label, required this.onTap, this.icon, this.selected = false, this.trailing});

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool selected;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: icon == null ? 8 : 10),
        decoration: BoxDecoration(
          color: selected ? AppTheme.accentSoft : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 16, color: AppTheme.brown), const SizedBox(width: 10)],
          Expanded(
            child: Text(label,
                style: AppTheme.sans(12.5, weight: FontWeight.w600, color: selected ? AppTheme.brown : AppTheme.ink)),
          ),
          ?trailing,
        ]),
      ),
    );
  }
}

// ── Summary strip and filter pills ───────────────────────────────────────────

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({required this.total, required this.waiting, required this.called, required this.seated});

  final int total;
  final int waiting;
  final int called;
  final int seated;

  @override
  Widget build(BuildContext context) {
    final cells = [
      ('Total', total, AppTheme.ink),
      ('Waiting', waiting, AppTheme.amberNumber),
      ('Called', called, AppTheme.blue),
      ('Seated', seated, AppTheme.green),
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: AppTheme.card(),
      child: IntrinsicHeight(
        child: Row(children: [
          for (var i = 0; i < cells.length; i++) ...[
            if (i > 0) const VerticalDivider(width: 9, thickness: 1, color: AppTheme.border),
            Expanded(
              child: Column(children: [
                QeAnimatedNumber(value: cells[i].$2, style: AppTheme.mono(19, weight: FontWeight.w800, color: cells[i].$3)),
                const SizedBox(height: 2),
                Text(cells[i].$1, style: AppTheme.sans(10.5, weight: FontWeight.w600, color: AppTheme.muted)),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({required this.label, required this.count, required this.selected, required this.onTap});

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      excludeSemantics: true,
      child: QePressable(
        scale: 0.94,
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppTheme.brown : Colors.white,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? AppTheme.brown : AppTheme.border),
          ),
          child: Text.rich(TextSpan(children: [
            TextSpan(
              text: label,
              style: AppTheme.sans(12.5, weight: FontWeight.w700, color: selected ? Colors.white : AppTheme.body),
            ),
            TextSpan(
              text: ' ($count)',
              style: AppTheme.mono(11.5,
                  weight: FontWeight.w700, color: selected ? Colors.white.withValues(alpha: 0.82) : AppTheme.muted),
            ),
          ])),
        ),
      ),
    );
  }
}

// ── Queue card ───────────────────────────────────────────────────────────────

class _QueueCard extends ConsumerStatefulWidget {
  const _QueueCard({super.key, required this.entry});

  final QueueEntry entry;

  @override
  ConsumerState<_QueueCard> createState() => _QueueCardState();
}

class _QueueCardState extends ConsumerState<_QueueCard> {
  /// Swipe distance limit and the distance that triggers the action on release.
  static const double _swipeLimit = 55;
  static const double _swipeTrigger = 42;

  bool _busy = false;
  double _dragX = 0;
  bool _dragging = false;

  QueueEntry get _entry => widget.entry;
  bool get _canCall => _entry.status == 'waiting' || _entry.status == 'next';
  bool get _canSeat => _entry.status == 'called';

  /// Runs Call or Seat with the card's own loading state.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      if (mounted) AppSnackBar.error(context, 'Could not update this guest. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _call() => _run(() => callGuestWithUndo(context, ref, _entry));
  void _seat() => _run(() => ref.read(queueProvider.notifier).seat(_entry.id));

  void _onDragUpdate(DragUpdateDetails d) {
    // Elastic: the card moves a bit less than the finger, only in the direction that has an action.
    final next = _dragX + d.delta.dx * 0.6;
    setState(() {
      _dragging = true;
      _dragX = next.clamp(_canSeat ? -_swipeLimit : 0.0, _canCall ? _swipeLimit : 0.0);
    });
  }

  void _onDragEnd() {
    final x = _dragX;
    setState(() {
      _dragging = false;
      _dragX = 0;
    });
    if (x > _swipeTrigger && _canCall) _call();
    if (x < -_swipeTrigger && _canSeat) _seat();
  }

  @override
  Widget build(BuildContext context) {
    final swipeable = (_canCall || _canSeat) && !_busy;
    return GestureDetector(
      onHorizontalDragUpdate: swipeable ? _onDragUpdate : null,
      onHorizontalDragEnd: swipeable ? (_) => _onDragEnd() : null,
      onHorizontalDragCancel: swipeable ? _onDragEnd : null,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _dragX),
        duration: _dragging ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        builder: (_, x, child) => Transform.translate(offset: Offset(x, 0), child: child),
        child: QePressable(
          scale: 0.985,
          onTap: () => context.push('/queue/${_entry.id}'),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: AppTheme.card(shadow: const [
              BoxShadow(offset: Offset(0, 4), blurRadius: 16, spreadRadius: -8, color: Color(0x140F172A)),
            ]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _topRow(),
              if (_canCall || _canSeat) _actions(),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _topRow() {
    final e = _entry;
    final duration = switch (e.status) {
      'waiting' || 'next' => 'Waiting ${minutesSince(e.createdAt)} min',
      'called' => 'Called ${minutesSince(e.calledAt ?? e.createdAt)} min ago',
      _ => QeStatusBadge.label(e.status),
    };
    final meta = AppTheme.sans(11.5, weight: FontWeight.w500, color: AppTheme.body);

    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: AppTheme.sand, borderRadius: BorderRadius.circular(12)),
        child: Text('#${e.queueNumber}', style: AppTheme.mono(13.5, weight: FontWeight.w800, color: AppTheme.ink)),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.sans(15, weight: FontWeight.w700, color: AppTheme.ink)),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(LucideIcons.users, size: 14, color: AppTheme.muted),
              const SizedBox(width: 4),
              Text(guestsLabel(e.partySize), style: meta),
            ]),
            Container(
              width: 4,
              height: 4,
              decoration: const BoxDecoration(color: AppTheme.border, shape: BoxShape.circle),
            ),
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(LucideIcons.clock, size: 14, color: AppTheme.muted),
              const SizedBox(width: 4),
              Text(duration, style: meta.copyWith(color: AppTheme.muted)),
            ]),
            // The table(s) a called or seated guest was given.
            if (e.tableNames.isNotEmpty)
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(LucideIcons.armchair, size: 14, color: AppTheme.brown),
                const SizedBox(width: 4),
                Text(e.tableNames.join(' + '), style: meta.copyWith(color: AppTheme.brown, fontWeight: FontWeight.w700)),
              ]),
            // Where the guest's AI "table ready" call stands (coming, no answer...).
            if (e.aiCall != null) AiCallBadge(info: e.aiCall!),
          ]),
        ]),
      ),
      const SizedBox(width: 10),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        QeStatusBadge(status: e.status),
        const SizedBox(height: 4),
        Text(DateFormat('h:mm a').format(e.createdAt),
            style: AppTheme.sans(10.5, weight: FontWeight.w500, color: AppTheme.muted)),
      ]),
    ]);
  }

  /// Main action and "View Details". Taps in this row never open the detail by accident.
  Widget _actions() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.only(top: 12),
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppTheme.border))),
        child: Row(children: [
          if (_canCall)
            QeButton(
              label: 'Call',
              size: QeSize.sm,
              icon: LucideIcons.phoneCall,
              loading: _busy,
              onPressed: _call,
            )
          else
            QeButton(
              label: 'Seat',
              variant: QeVariant.caramel,
              size: QeSize.sm,
              icon: LucideIcons.armchair,
              loading: _busy,
              onPressed: _seat,
            ),
          const Spacer(),
          Semantics(
            button: true,
            label: 'View Details',
            excludeSemantics: true,
            child: QePressable(
              onTap: () => context.push('/queue/${_entry.id}'),
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('View Details', style: AppTheme.sans(12.5, weight: FontWeight.w700, color: AppTheme.brown)),
                  const SizedBox(width: 4),
                  const Icon(LucideIcons.arrowRight, size: 14, color: AppTheme.brown),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
