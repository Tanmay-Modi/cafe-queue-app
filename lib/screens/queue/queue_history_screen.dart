import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../config/app_theme.dart';
import '../../models/queue_entry.dart';
import '../../providers/queue_provider.dart';
import '../widgets/qe_ui.dart';
import 'widgets/queue_list_skeleton.dart';

class QueueHistoryScreen extends ConsumerStatefulWidget {
  const QueueHistoryScreen({super.key});

  @override
  ConsumerState<QueueHistoryScreen> createState() => _QueueHistoryScreenState();
}

class _QueueHistoryScreenState extends ConsumerState<QueueHistoryScreen> {
  DateTime _date = DateTime.now();
  String   _statusFilter = 'all';
  String   _search = '';
  final _searchCtrl = TextEditingController();

  String get _dateKey => DateFormat('yyyy-MM-dd').format(_date);

  bool get _isToday => DateUtils.isSameDay(_date, DateTime.now());

  /// "Today", "Yesterday" or "28 Nov 2026".
  String get _dateLabel {
    if (_isToday) return 'Today';
    if (DateUtils.isSameDay(_date, DateTime.now().subtract(const Duration(days: 1)))) return 'Yesterday';
    return DateFormat('d MMM yyyy').format(_date);
  }

  void _prevDay() => setState(() => _date = _date.subtract(const Duration(days: 1)));

  void _nextDay() {
    if (!_isToday) setState(() => _date = _date.add(const Duration(days: 1)));
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: AppTheme.brown,
            onPrimary: Colors.white,
            surface: Colors.white,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null) setState(() => _date = picked);
  }

  /// Status chip, then a search on name, phone or token ("#40" or "40").
  List<QueueEntry> _applyFilters(List<QueueEntry> entries) {
    var list = entries;
    if (_statusFilter != 'all') {
      list = list.where((e) => e.status == _statusFilter).toList();
    }
    final q = _search.trim().toLowerCase();
    if (q.isNotEmpty) {
      final token = q.startsWith('#') ? q.substring(1) : q;
      list = list.where((e) =>
        e.phone.contains(q) ||
        (e.customerName?.toLowerCase().contains(q) ?? false) ||
        (token.isNotEmpty && '${e.queueNumber}'.startsWith(token)),
      ).toList();
    }
    return list;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final historyAsync = ref.watch(historyProvider(_dateKey));
    Future<void> refresh() => ref.refresh(historyProvider(_dateKey).future);

    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: const QePageHeader(
        title: 'Queue History',
        subtitle: 'Review your previous customer activity.',
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: _DateNavigator(
              label: _dateLabel,
              isoDate: _dateKey,
              onPrev: _prevDay,
              onNext: _isToday ? null : _nextDay,
              onPick: _pickDate,
            ),
          ),
          Expanded(
            child: historyAsync.when(
              loading: () => const QueueListSkeleton(label: 'Loading history'),
              error: (_, _) => _scrollable(onRefresh: refresh, children: [
                QeEmptyCard(
                  icon: LucideIcons.wifiOff,
                  title: 'Could not load history',
                  message: 'Check your connection and try again.',
                  actions: [
                    QeButton(label: 'Try Again', size: QeSize.sm, onPressed: () => ref.invalidate(historyProvider(_dateKey))),
                  ],
                ),
              ]),
              data: (entries) {
                final filtered = _applyFilters(entries);
                return _scrollable(onRefresh: refresh, children: [
                  _SummaryGrid(entries: entries),
                  const SizedBox(height: 16),
                  _SearchField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _search = v),
                  ),
                  const SizedBox(height: 10),
                  _FilterChips(
                    selected: _statusFilter,
                    onChanged: (s) => setState(() => _statusFilter = s),
                  ),
                  const SizedBox(height: 16),
                  if (filtered.isEmpty)
                    QeEmptyCard(
                      title: 'No history records',
                      message: entries.isEmpty
                          ? 'No queue activity for $_dateLabel.'
                          : 'No queue activity matches your search or filter.',
                    )
                  else
                    for (var i = 0; i < filtered.length; i++) ...[
                      if (i > 0) const SizedBox(height: 10),
                      _HistoryRow(entry: filtered[i]),
                    ],
                ]);
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Pull-to-refresh list body (always scrollable, so a short or empty day can still be pulled).
  Widget _scrollable({required Future<void> Function() onRefresh, required List<Widget> children}) {
    return RefreshIndicator(
      color: AppTheme.brown,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
        children: children,
      ),
    );
  }
}

// ── Date navigator ────────────────────────────────────────────────────────────

class _DateNavigator extends StatelessWidget {
  final String label;
  final String isoDate;
  final VoidCallback onPrev;
  final VoidCallback? onNext;
  final VoidCallback onPick;

  const _DateNavigator({
    required this.label,
    required this.isoDate,
    required this.onPrev,
    required this.onNext,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: AppTheme.card(),
      child: Row(children: [
        QeIconButton(icon: LucideIcons.arrowLeft, iconSize: 16, label: 'Previous day', onTap: onPrev),
        const SizedBox(width: 8),
        Expanded(
          child: Center(
            child: Semantics(
              button: true,
              label: 'Pick a date, $label',
              child: InkWell(
                onTap: onPick,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(LucideIcons.calendarDays, size: 16, color: AppTheme.brown),
                    const SizedBox(width: 8),
                    Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(label, style: AppTheme.sans(14, weight: FontWeight.w800, color: AppTheme.ink).copyWith(height: 1.25)),
                      Text(isoDate, style: AppTheme.mono(10.5, weight: FontWeight.w500, color: AppTheme.muted)),
                    ]),
                  ]),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        QeIconButton(icon: LucideIcons.arrowRight, iconSize: 16, label: 'Next day', onTap: onNext),
      ]),
    );
  }
}

// ── Summary grid ──────────────────────────────────────────────────────────────

/// Whole-day counts (ignore search and filter). Average wait = minutes from joining to seated.
class _SummaryGrid extends StatelessWidget {
  final List<QueueEntry> entries;
  const _SummaryGrid({required this.entries});

  int _count(String status) => entries.where((e) => e.status == status).length;

  int get _averageWait {
    final waits = [
      for (final e in entries)
        if (e.status == 'seated' && e.seatedAt != null) e.seatedAt!.difference(e.createdAt).inMinutes,
    ];
    return waits.isEmpty ? 0 : (waits.reduce((a, b) => a + b) / waits.length).round();
  }

  @override
  Widget build(BuildContext context) {
    final cards = [
      _SummaryCard(label: 'Total Served', value: _count('seated'), icon: LucideIcons.armchair, bg: AppTheme.greenBg, fg: AppTheme.green),
      _SummaryCard(label: 'Cancelled', value: _count('cancelled'), icon: LucideIcons.xCircle, bg: AppTheme.redBg, fg: AppTheme.red),
      _SummaryCard(label: 'No-shows', value: _count('no_show'), icon: LucideIcons.userX, bg: AppTheme.violetBg, fg: AppTheme.violet),
      _SummaryCard(label: 'Average Wait', value: _averageWait, suffix: ' min', icon: LucideIcons.timer, bg: AppTheme.accentSoft, fg: AppTheme.brown),
    ];
    return Column(children: [
      for (var row = 0; row < 2; row++) ...[
        if (row > 0) const SizedBox(height: 10),
        Row(children: [
          Expanded(child: cards[row * 2]),
          const SizedBox(width: 10),
          Expanded(child: cards[row * 2 + 1]),
        ]),
      ],
    ]);
  }
}

class _SummaryCard extends StatelessWidget {
  final String label;
  final int value;
  final String suffix;
  final IconData icon;
  final Color bg;
  final Color fg;

  const _SummaryCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.bg,
    required this.fg,
    this.suffix = '',
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.card(
        shadow: const [BoxShadow(offset: Offset(0, 4), blurRadius: 14, spreadRadius: -6, color: Color(0x0D0F172A))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          QeIconTile(icon: icon, bg: bg, fg: fg),
          const Spacer(),
          QeAnimatedNumber(value: value, suffix: suffix, style: AppTheme.mono(20, weight: FontWeight.w800, color: AppTheme.ink)),
        ]),
        const SizedBox(height: 8),
        Text(label, style: AppTheme.sans(11.5, weight: FontWeight.w600, color: AppTheme.muted)),
      ]),
    );
  }
}

// ── Search + filter chips ─────────────────────────────────────────────────────

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const _SearchField({required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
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
            controller: controller,
            onChanged: onChanged,
            textInputAction: TextInputAction.search,
            style: AppTheme.sans(13.5, weight: FontWeight.w500, color: AppTheme.ink),
            decoration: InputDecoration(
              hintText: 'Search customer, phone or queue number...',
              hintStyle: AppTheme.sans(13.5, weight: FontWeight.w500, color: AppTheme.muted),
              isDense: true,
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            ),
          ),
        ),
        if (controller.text.isNotEmpty)
          QePressable(
            scale: 0.92,
            onTap: () {
              controller.clear();
              onChanged('');
            },
            child: const SizedBox(
              width: 32,
              height: 32,
              child: Icon(LucideIcons.x, size: 16, color: AppTheme.muted, semanticLabel: 'Clear search'),
            ),
          ),
        const SizedBox(width: 6),
      ]),
    );
  }
}

class _FilterChips extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onChanged;

  const _FilterChips({required this.selected, required this.onChanged});

  static const _filters = [
    ('all',       'All'),
    ('seated',    'Seated'),
    ('cancelled', 'Cancelled'),
    ('no_show',   'No-show'),
    ('skipped',   'Skipped'),
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(bottom: 2),
        itemCount: _filters.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final (key, label) = _filters[i];
          final active = selected == key;
          return Semantics(
            selected: active,
            button: true,
            child: QePressable(
              scale: 0.94,
              onTap: () => onChanged(key),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active ? AppTheme.brown : Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: active ? Colors.transparent : AppTheme.border),
                ),
                child: Text(label,
                    style: AppTheme.sans(12.5, weight: FontWeight.w700, color: active ? Colors.white : AppTheme.body)),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ── History row ───────────────────────────────────────────────────────────────

class _HistoryRow extends StatelessWidget {
  final QueueEntry entry;
  const _HistoryRow({required this.entry});

  /// Minutes from joining to the final status (seated, cancelled or no-show); null when unknown.
  int? get _waitMinutes {
    final end = entry.seatedAt ?? entry.cancelledAt ?? entry.noShowAt;
    return end?.difference(entry.createdAt).inMinutes;
  }

  @override
  Widget build(BuildContext context) {
    final wait = _waitMinutes;
    final meta = AppTheme.sans(11.5, color: AppTheme.body);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.card(),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: AppTheme.sand, borderRadius: BorderRadius.circular(12)),
          child: Text('#${entry.queueNumber}', style: AppTheme.mono(13, weight: FontWeight.w800, color: AppTheme.ink)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(entry.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sans(14.5, weight: FontWeight.w700, color: AppTheme.ink)),
            const SizedBox(height: 2),
            Row(children: [
              const Icon(LucideIcons.users, size: 12, color: AppTheme.muted),
              const SizedBox(width: 4),
              Text(guestsLabel(entry.partySize), style: meta),
              if (wait != null) ...[
                const SizedBox(width: 8),
                Text('·', style: meta.copyWith(color: AppTheme.border)),
                const SizedBox(width: 8),
                const Icon(LucideIcons.clock, size: 12, color: AppTheme.muted),
                const SizedBox(width: 4),
                Text('${wait}m', style: meta.copyWith(color: AppTheme.muted)),
              ],
              if (entry.source == 'qr') ...[
                const SizedBox(width: 8),
                Text('·', style: meta.copyWith(color: AppTheme.border)),
                const SizedBox(width: 8),
                const Icon(LucideIcons.qrCode, size: 12, color: AppTheme.muted, semanticLabel: 'Joined via QR'),
              ],
            ]),
          ]),
        ),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          QeStatusBadge(status: entry.status),
          const SizedBox(height: 4),
          Text(DateFormat('hh:mm a').format(entry.createdAt),
              style: AppTheme.mono(10.5, weight: FontWeight.w500, color: AppTheme.muted)),
        ]),
      ]),
    );
  }
}
