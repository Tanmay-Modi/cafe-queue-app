import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../config/app_theme.dart';
import '../../config/indian_mobile.dart';
import '../../models/staff_member.dart';
import '../../providers/providers.dart';
import '../widgets/qe_ui.dart';
import '../widgets/shared.dart';

/// The cafe's staff, as the server last sent them.
final staffProvider = FutureProvider.autoDispose<List<StaffMember>>((ref) => ref.watch(apiServiceProvider).getStaff());

/// The owner's staff list: who may use the app, as queue manager (outside, calls guests) or
/// table manager (inside, frees tables). Staff sign in with a code sent to their own number.
class StaffScreen extends ConsumerWidget {
  const StaffScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staffAsync = ref.watch(staffProvider);

    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: QePageHeader(
        title: 'Staff',
        subtitle: 'People who use the app at your cafe.',
        actions: [
          if (staffAsync.hasValue) QeIconButton(icon: LucideIcons.plus, label: 'Add staff', tone: QeTone.light, onTap: () => _openStaffForm(context, ref)),
        ],
      ),
      body: staffAsync.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppTheme.brown)),
        error: (_, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: QeEmptyCard(
              icon: LucideIcons.wifiOff,
              title: 'Could not load your staff',
              message: 'Check your connection and try again.',
              actions: [QeButton(label: 'Try Again', size: QeSize.md, onPressed: () => ref.invalidate(staffProvider))],
            ),
          ),
        ),
        data: (staff) => staff.isEmpty ? _emptyView(context, ref) : _staffList(context, ref, staff),
      ),
    );
  }

  Widget _emptyView(BuildContext context, WidgetRef ref) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: QeEmptyCard(
            icon: LucideIcons.usersRound,
            title: 'Add your staff',
            message: 'Give your host and your table staff their own sign-in. Each one sees only the work of their job.',
            actions: [QeButton(label: 'Add Staff', icon: LucideIcons.plus, size: QeSize.md, onPressed: () => _openStaffForm(context, ref))],
          ),
        ),
      );

  Widget _staffList(BuildContext context, WidgetRef ref, List<StaffMember> staff) => RefreshIndicator(
        color: AppTheme.brown,
        onRefresh: () => ref.refresh(staffProvider.future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            for (final member in staff) ...[
              _StaffTile(member: member, onTap: () => _openStaffForm(context, ref, member: member)),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 6),
            Text(
              'Queue manager: adds guests and calls them to a table.\nTable manager: seats walk-ins, frees and moves tables.\nGive both jobs to someone who does everything.',
              style: AppTheme.sans(12.5, color: AppTheme.muted).copyWith(height: 1.5),
            ),
          ],
        ),
      );

  /// Opens the add or edit sheet and reloads the list when something changed.
  Future<void> _openStaffForm(BuildContext context, WidgetRef ref, {StaffMember? member}) async {
    final changed = await qeShowModal<String>(context, builder: (_) => StaffFormSheet(member: member));
    if (changed == null || !context.mounted) return;
    ref.invalidate(staffProvider);
    AppSnackBar.success(context, changed);
  }
}

class _StaffTile extends StatelessWidget {
  final StaffMember member;
  final VoidCallback onTap;
  const _StaffTile({required this.member, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return QePressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppTheme.card(),
        child: Row(children: [
          QeIconTile(icon: member.canManageQueue ? LucideIcons.clipboardList : LucideIcons.armchair, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(member.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.sans(15, weight: FontWeight.w800, color: AppTheme.ink)),
              const SizedBox(height: 2),
              Text(member.jobLabel, style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.brown)),
              Text(
                '${IndianMobile.prefix}${member.phone} · ${member.lastLoginAt == null ? 'not signed in yet' : 'signed in'}',
                style: AppTheme.sans(12, color: AppTheme.muted),
              ),
            ]),
          ),
          const Icon(LucideIcons.chevronRight, size: 18, color: AppTheme.muted),
        ]),
      ),
    );
  }
}

/// Add or change a staff member: name, mobile number and jobs; editing also offers Remove.
/// Pops with the message to show when something was saved or removed.
class StaffFormSheet extends ConsumerStatefulWidget {
  final StaffMember? member;
  const StaffFormSheet({super.key, this.member});

  @override
  ConsumerState<StaffFormSheet> createState() => _StaffFormSheetState();
}

class _StaffFormSheetState extends ConsumerState<StaffFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _nameCtrl = TextEditingController(text: widget.member?.name ?? '');
  late final _phoneCtrl = TextEditingController(text: widget.member?.phone ?? '');
  late bool _queue = widget.member?.canManageQueue ?? true;
  late bool _tables = widget.member?.canManageTables ?? false;
  bool _saving = false;
  String? _phoneError;
  String? _saveError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    super.dispose();
  }

  static String? _validateName(String? value) => (value?.trim() ?? '').isEmpty ? "Enter the staff member's name." : null;

  Future<void> _save() async {
    setState(() {
      _phoneError = null;
      _saveError = null;
    });
    if (!_formKey.currentState!.validate()) return;
    if (!_queue && !_tables) {
      setState(() => _saveError = 'Choose at least one job: Queue or Tables.');
      return;
    }
    setState(() => _saving = true);
    final api = ref.read(apiServiceProvider);
    final member = widget.member;
    final name = _nameCtrl.text.trim();
    final phone = _phoneCtrl.text.trim();
    try {
      if (member == null) {
        await api.addStaffMember(name: name, phone: phone, canManageQueue: _queue, canManageTables: _tables);
      } else {
        await api.updateStaffMember(member.id, name: name, phone: phone, canManageQueue: _queue, canManageTables: _tables);
      }
      if (mounted) Navigator.pop(context, member == null ? '$name added. They can sign in with their number.' : '$name saved.');
    } on DioException catch (e) {
      if (!mounted) return;
      final data = e.response?.data;
      final errors = data is Map ? data['errors'] : null;
      setState(() {
        if (errors is Map && errors['phone'] is String) {
          _phoneError = errors['phone'] as String;
        } else if (errors is Map && errors.isNotEmpty) {
          _saveError = errors.values.first.toString();
        } else if (data is Map && data['error'] is String) {
          _saveError = data['error'] as String;
        } else {
          _saveError = 'Could not save. Check your connection and try again.';
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _remove() async {
    final member = widget.member!;
    final confirmed = await qeConfirm(
      context,
      title: 'Remove ${member.name}?',
      message: '${member.name} will be signed out at once and can no longer use the app.',
      confirmLabel: 'Remove',
      destructive: true,
      icon: LucideIcons.userX,
    );
    if (!confirmed || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(apiServiceProvider).removeStaffMember(member.id);
      if (mounted) Navigator.pop(context, '${member.name} removed.');
    } catch (_) {
      if (mounted) setState(() => _saveError = 'Could not remove. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.member != null;
    return Form(
      key: _formKey,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        QeModalHeader(title: editing ? 'Edit Staff' : 'Add Staff'),
        QeLabeledField(
          label: 'Name',
          child: TextFormField(
            controller: _nameCtrl,
            autofocus: !editing,
            style: QeInput.text,
            textCapitalization: TextCapitalization.words,
            maxLength: 100,
            validator: _validateName,
            decoration: QeInput.decoration(hint: 'e.g. Ravi', icon: LucideIcons.userRound).copyWith(counterText: ''),
          ),
        ),
        const SizedBox(height: 14),
        QeLabeledField(
          label: 'Mobile Number',
          child: TextFormField(
            controller: _phoneCtrl,
            style: QeInput.text,
            keyboardType: TextInputType.phone,
            inputFormatters: IndianMobile.inputFormatters,
            onChanged: (_) {
              if (_phoneError != null) setState(() => _phoneError = null);
            },
            validator: IndianMobile.validate,
            decoration: QeInput.decoration(hint: '98765 43210', prefix: IndianMobile.prefix.trim(), errorText: _phoneError),
          ),
        ),
        const SizedBox(height: 14),
        QeLabeledField(
          label: 'Job',
          child: Column(children: [
            _JobChoice(
              icon: LucideIcons.clipboardList,
              title: 'Queue manager',
              detail: 'Usually at the door. Adds guests, calls them to a table and marks no-shows. Sees the tables but does not change them.',
              selected: _queue,
              onTap: () => setState(() => _queue = !_queue),
            ),
            const SizedBox(height: 8),
            _JobChoice(
              icon: LucideIcons.armchair,
              title: 'Table manager',
              detail: 'Usually inside. Seats walk-ins and called guests, frees tables when guests leave, and moves guests.',
              selected: _tables,
              onTap: () => setState(() => _tables = !_tables),
            ),
          ]),
        ),
        if (editing) ...[
          const SizedBox(height: 10),
          Text('Changing the number or job signs them out. They sign in again with a code.',
              style: AppTheme.sans(12, color: AppTheme.muted).copyWith(height: 1.4)),
        ],
        if (_saveError != null) ...[
          const SizedBox(height: 12),
          Text(_saveError!, style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.red)),
        ],
        const SizedBox(height: 20),
        QeButton(
          label: editing ? 'Save Changes' : 'Add Staff',
          icon: editing ? LucideIcons.check : LucideIcons.plus,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
        if (editing) ...[
          const SizedBox(height: 10),
          QeButton(
            label: 'Remove',
            icon: LucideIcons.trash2,
            variant: QeVariant.destructive,
            size: QeSize.md,
            fullWidth: true,
            onPressed: _saving ? null : _remove,
          ),
        ],
      ]),
    );
  }
}

/// A job the owner ticks for a staff member.
class _JobChoice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final bool selected;
  final VoidCallback onTap;
  const _JobChoice({required this.icon, required this.title, required this.detail, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: selected,
      button: true,
      label: title,
      excludeSemantics: true,
      child: QePressable(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? AppTheme.accentSoft : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? AppTheme.brown : AppTheme.border, width: selected ? 1.5 : 1),
          ),
          child: Row(children: [
            Icon(icon, size: 20, color: selected ? AppTheme.brown : AppTheme.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: AppTheme.sans(14, weight: FontWeight.w800, color: AppTheme.ink)),
                Text(detail, style: AppTheme.sans(12, color: AppTheme.body)),
              ]),
            ),
            Icon(selected ? LucideIcons.squareCheck : LucideIcons.square, size: 20, color: selected ? AppTheme.brown : AppTheme.muted),
          ]),
        ),
      ),
    );
  }
}
