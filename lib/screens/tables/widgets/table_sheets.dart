import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../config/app_theme.dart';
import '../../../models/cafe_table.dart';
import '../../../providers/tables_provider.dart';
import '../../widgets/qe_ui.dart';
import '../../widgets/shared.dart';

/// Same limits as the server (CreateEditTableRequest / SeatWalkInRequest).
const int maxTableNameLength = 20;
const int maxTableSeats = 20;
const int maxWalkInGuests = 20;

/// "1 seat" / "4 seats".
String seatsLabel(int n) => n == 1 ? '1 seat' : '$n seats';

/// The server's message for a table that another phone changed first, or null for other errors.
String? tableChangedElsewhereMessage(Object error) {
  if (error is! DioException || error.response?.statusCode != 409) return null;
  final data = error.response?.data;
  return data is Map && data['error'] is String ? data['error'] as String : 'This table was just changed on another phone.';
}

/// Shows why a table action failed; a table changed on another phone also reloads the list.
void showTableActionError(BuildContext context, WidgetRef ref, Object error) {
  final changed = tableChangedElsewhereMessage(error);
  if (changed != null) {
    ref.read(tablesProvider.notifier).reload();
    AppSnackBar.error(context, changed);
    return;
  }
  AppSnackBar.error(context, 'Could not update the table. Check your connection and try again.');
}

/// "−  4 seats  +" stepper used for seats and for walk-in guests.
class TableCountStepper extends StatelessWidget {
  final int value;
  final int max;
  final IconData icon;
  final String Function(int) label;
  final ValueChanged<int> onChanged;

  const TableCountStepper({
    super.key,
    required this.value,
    required this.max,
    required this.icon,
    required this.label,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    Widget step(IconData stepIcon, bool enabled, int to, String semantic) => Semantics(
          button: true,
          label: semantic,
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: QePressable(
              scale: 0.9,
              onTap: enabled
                  ? () {
                      HapticFeedback.selectionClick();
                      onChanged(to);
                    }
                  : null,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Icon(stepIcon, size: 16, color: AppTheme.ink),
              ),
            ),
          ),
        );

    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: AppTheme.sand,
        borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
        border: Border.all(color: AppTheme.border),
      ),
      child: Row(children: [
        step(LucideIcons.minus, value > 1, value - 1, 'Less'),
        Expanded(
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18, color: AppTheme.brown),
            const SizedBox(width: 8),
            Text(label(value), style: AppTheme.mono(15, weight: FontWeight.w800, color: AppTheme.ink)),
          ]),
        ),
        step(LucideIcons.plus, value < max, value + 1, 'More'),
      ]),
    );
  }
}

/// Add or edit a table: name and seats. Validates like the server and shows its errors under the fields.
class TableFormSheet extends ConsumerStatefulWidget {
  /// The table to edit, or null to add a new one.
  final CafeTable? table;
  const TableFormSheet({super.key, this.table});

  @override
  ConsumerState<TableFormSheet> createState() => _TableFormSheetState();
}

class _TableFormSheetState extends ConsumerState<TableFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _nameCtrl = TextEditingController(text: widget.table?.name ?? '');
  late int _seats = widget.table?.seats ?? 4;
  bool _saving = false;
  String? _nameError;
  String? _saveError;

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  static String? _validateName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Enter a table name.';
    if (name.length > maxTableNameLength) return 'Table name can be at most 20 characters.';
    return null;
  }

  Future<void> _save() async {
    setState(() {
      _nameError = null;
      _saveError = null;
    });
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final tables = ref.read(tablesProvider.notifier);
    final name = _nameCtrl.text.trim();
    try {
      final table = widget.table;
      final saved = table == null
          ? await tables.createTable(name: name, seats: _seats)
          : await tables.updateTable(table.id, name: name, seats: _seats);
      if (mounted) Navigator.pop(context, saved);
    } on DioException catch (e) {
      if (!mounted) return;
      final data = e.response?.data;
      final errors = data is Map ? data['errors'] : null;
      setState(() {
        if (errors is Map && errors['name'] is String) {
          _nameError = errors['name'] as String;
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

  @override
  Widget build(BuildContext context) {
    final editing = widget.table != null;
    return Form(
      key: _formKey,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        QeModalHeader(title: editing ? 'Edit Table' : 'Add Table'),
        QeLabeledField(
          label: 'Table Name',
          child: TextFormField(
            controller: _nameCtrl,
            autofocus: !editing,
            style: QeInput.text,
            textCapitalization: TextCapitalization.characters,
            maxLength: maxTableNameLength,
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
            validator: _validateName,
            decoration: QeInput.decoration(hint: 'e.g. T1 or Window 2', icon: LucideIcons.armchair, errorText: _nameError)
                .copyWith(counterText: ''),
          ),
        ),
        const SizedBox(height: 14),
        QeLabeledField(
          label: 'Seats',
          child: TableCountStepper(
            value: _seats,
            max: maxTableSeats,
            icon: LucideIcons.armchair,
            label: seatsLabel,
            onChanged: (v) => setState(() => _seats = v),
          ),
        ),
        if (_saveError != null) ...[
          const SizedBox(height: 12),
          Text(_saveError!, style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.red)),
        ],
        const SizedBox(height: 20),
        QeButton(
          label: editing ? 'Save Changes' : 'Add Table',
          icon: editing ? LucideIcons.check : LucideIcons.plus,
          fullWidth: true,
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ]),
    );
  }
}

/// Seat walk-in guests at a free table: pick how many, then seat.
class SeatWalkInSheet extends ConsumerStatefulWidget {
  final CafeTable table;
  const SeatWalkInSheet({super.key, required this.table});

  @override
  ConsumerState<SeatWalkInSheet> createState() => _SeatWalkInSheetState();
}

class _SeatWalkInSheetState extends ConsumerState<SeatWalkInSheet> {
  late int _guests = widget.table.seats.clamp(1, maxWalkInGuests);
  bool _saving = false;

  Future<void> _seat() async {
    setState(() => _saving = true);
    try {
      final table = await ref.read(tablesProvider.notifier).seatWalkIn(widget.table.id, partySize: _guests);
      if (mounted) Navigator.pop(context, table);
    } catch (e) {
      if (!mounted) return;
      showTableActionError(context, ref, e);
      Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final overSeats = _guests > widget.table.seats;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      QeModalHeader(title: 'Seat Walk-in', eyebrow: '${widget.table.name} · ${seatsLabel(widget.table.seats)}'),
      Text('Guests who sit down without joining the queue. The table timer starts now.',
          style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.5)),
      const SizedBox(height: 14),
      QeLabeledField(
        label: 'Guests',
        child: TableCountStepper(
          value: _guests,
          max: maxWalkInGuests,
          icon: LucideIcons.users,
          label: guestsLabel,
          onChanged: (v) => setState(() => _guests = v),
        ),
      ),
      if (overSeats) ...[
        const SizedBox(height: 8),
        Text('More guests than seats at this table.',
            style: AppTheme.sans(12, weight: FontWeight.w600, color: AppTheme.amberText)),
      ],
      const SizedBox(height: 20),
      QeButton(
        label: 'Seat ${guestsLabel(_guests)}',
        icon: LucideIcons.armchair,
        fullWidth: true,
        loading: _saving,
        onPressed: _saving ? null : _seat,
      ),
    ]);
  }
}
