import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../config/app_theme.dart';
import '../../models/cafe_settings.dart';
import '../../providers/providers.dart';
import '../../providers/queue_provider.dart';
import '../widgets/qe_ui.dart';
import '../widgets/shared.dart';
import 'widgets/settings_skeleton.dart';
import 'widgets/support_contacts.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsProvider);

    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: const QePageHeader(title: 'Settings', subtitle: 'Manage your cafe and queue preferences.'),
      body: settingsAsync.when(
        loading: () => const SettingsSkeleton(),
        error: (_, _) => Padding(
          padding: const EdgeInsets.all(16),
          child: Align(
            alignment: Alignment.topCenter,
            child: QeEmptyCard(
              icon: LucideIcons.wifiOff,
              title: 'Could not load settings',
              message: 'Check your connection and try again.',
              actions: [
                QeButton(
                  label: 'Try again',
                  variant: QeVariant.secondary,
                  size: QeSize.sm,
                  icon: LucideIcons.rotateCw,
                  onPressed: () => ref.invalidate(settingsProvider),
                ),
              ],
            ),
          ),
        ),
        data: (settings) => _SettingsForm(settings: settings),
      ),
    );
  }
}

class _SettingsForm extends ConsumerStatefulWidget {
  final CafeSettings settings;
  const _SettingsForm({required this.settings});

  @override
  ConsumerState<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends ConsumerState<_SettingsForm> {
  late int    _avgMinutes;
  late bool   _smsEnabled;
  late String _notificationChannel;
  late bool   _queueEnabled;
  late bool   _tableModeEnabled;
  late bool   _aiCallEnabled;

  /// Saves run one after another, so quick taps reach the server in the order they were made.
  Future<void> _saveQueue = Future.value();

  @override
  void initState() {
    super.initState();
    _avgMinutes          = widget.settings.averageMinutesPerParty;
    _smsEnabled          = widget.settings.smsEnabled;
    _notificationChannel = widget.settings.notificationChannel;
    _queueEnabled        = widget.settings.queueEnabled;
    _tableModeEnabled    = widget.settings.tableModeEnabled;
    _aiCallEnabled       = widget.settings.aiCallEnabled;
  }

  /// Saves one changed setting at once (no Save button). The screen already shows the new value;
  /// if the server refuses it, [revert] puts the old value back and an error is shown.
  ///
  /// The server answers with the saved settings, and the screen is checked against that answer, so
  /// what is shown is always what was stored. A save keeps going if the screen is closed meanwhile.
  void _saveChange(String field, Object value, String savedMessage, VoidCallback revert) {
    final api = ref.read(apiServiceProvider);
    final container = ProviderScope.containerOf(context, listen: false);
    _saveQueue = _saveQueue.then((_) async {
      try {
        final saved = await api.updateSettings({field: value});
        // Reopening Settings and the QR screen (can customers join?) read the stored values.
        container.invalidate(settingsProvider);
        if (field == 'queue_enabled') container.invalidate(qrCodeProvider);
        if (!mounted) return;
        if (_storedValue(saved, field) != value) {
          setState(() => _applyStored(saved, field));
          AppSnackBar.error(context, 'This setting was not saved. Please try again.');
          return;
        }
        AppSnackBar.success(context, savedMessage);
      } catch (_) {
        if (!mounted) return;
        setState(revert);
        AppSnackBar.error(context, 'Could not save. Please try again.');
      }
    });
  }

  static Object _storedValue(CafeSettings saved, String field) => switch (field) {
        'queue_enabled'             => saved.queueEnabled,
        'average_minutes_per_party' => saved.averageMinutesPerParty,
        'sms_enabled'               => saved.smsEnabled,
        'table_mode_enabled'        => saved.tableModeEnabled,
        'ai_call_enabled'           => saved.aiCallEnabled,
        _                           => saved.notificationChannel,
      };

  void _applyStored(CafeSettings saved, String field) {
    switch (field) {
      case 'queue_enabled':
        _queueEnabled = saved.queueEnabled;
      case 'average_minutes_per_party':
        _avgMinutes = saved.averageMinutesPerParty;
      case 'sms_enabled':
        _smsEnabled = saved.smsEnabled;
      case 'table_mode_enabled':
        _tableModeEnabled = saved.tableModeEnabled;
      case 'ai_call_enabled':
        _aiCallEnabled = saved.aiCallEnabled;
      default:
        _notificationChannel = saved.notificationChannel;
    }
  }

  void _setQueueEnabled(bool value) {
    final old = _queueEnabled;
    setState(() => _queueEnabled = value);
    _saveChange('queue_enabled', value, value ? 'Queue turned on' : 'Queue turned off', () => _queueEnabled = old);
  }

  /// Called when the slider is released, so one drag is one save.
  void _saveAvgMinutes(int value, int old) {
    if (value == old) return;
    _saveChange('average_minutes_per_party', value, 'Avg. time set to $value min', () => _avgMinutes = old);
  }

  void _setTableModeEnabled(bool value) {
    final old = _tableModeEnabled;
    setState(() => _tableModeEnabled = value);
    _saveChange('table_mode_enabled', value, value ? 'Table management turned on' : 'Table management turned off',
        () => _tableModeEnabled = old);
  }

  void _setAiCallEnabled(bool value) {
    final old = _aiCallEnabled;
    setState(() => _aiCallEnabled = value);
    _saveChange('ai_call_enabled', value, value ? 'AI calls turned on' : 'AI calls turned off', () => _aiCallEnabled = old);
  }

  void _setSmsEnabled(bool value) {
    final old = _smsEnabled;
    setState(() => _smsEnabled = value);
    _saveChange('sms_enabled', value, value ? 'Notifications turned on' : 'Notifications turned off', () => _smsEnabled = old);
  }

  void _setChannel(String value, String label) {
    final old = _notificationChannel;
    if (value == old) return;
    setState(() => _notificationChannel = value);
    _saveChange('notification_channel', value, 'Notifications will be sent via $label', () => _notificationChannel = old);
  }

  /// The value before a slider drag, to put back if saving fails.
  int _avgMinutesAtDragStart = 0;

  @override
  Widget build(BuildContext context) {
    final support = widget.settings.support;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
      children: [
        _SettingsCard(title: 'Queue Settings', children: [
          _queueStatusRow(),
          const _Divider(),
          _avgTimeBlock(),
        ]),
        const SizedBox(height: 16),
        _SettingsCard(title: 'Tables', children: [
          _tableModeRow(),
          // Shown only when an admin made AI calls available to this cafe.
          if (widget.settings.aiCallAvailable) ...[
            const SizedBox(height: 14),
            const _Divider(),
            const SizedBox(height: 14),
            _aiCallRow(),
          ],
        ]),
        const SizedBox(height: 16),
        _SettingsCard(title: 'Customer Messages', children: [
          _customerNotificationsRow(),
          if (_smsEnabled) ...[
            const _Divider(),
            _channelBlock(),
          ],
        ]),
        if (support.isNotEmpty) ...[
          const SizedBox(height: 16),
          _SettingsCard(title: 'Support', children: [SupportContactList(support: support)]),
        ],
      ],
    );
  }

  Widget _queueStatusRow() {
    final stateColor = _queueEnabled ? AppTheme.green : AppTheme.red;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Queue Status', style: AppTheme.sans(14, weight: FontWeight.w700, color: AppTheme.ink)),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'Currently '),
                TextSpan(
                  text: _queueEnabled ? 'Open' : 'Closed',
                  style: TextStyle(fontWeight: FontWeight.w700, color: stateColor),
                ),
                const TextSpan(text: ' for new guests.'),
              ]),
              style: AppTheme.sans(12, color: AppTheme.body),
            ),
          ]),
        ),
        const SizedBox(width: 12),
        Text(_queueEnabled ? 'Open' : 'Closed',
            style: AppTheme.sans(11.5, weight: FontWeight.w700, color: AppTheme.muted)),
        const SizedBox(width: 8),
        QeToggle(value: _queueEnabled, onChanged: _setQueueEnabled, semanticLabel: 'Queue status'),
      ]),
    );
  }

  Widget _avgTimeBlock() {
    final tickStyle = AppTheme.mono(10.5, weight: FontWeight.w600, color: AppTheme.muted);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const QeIconTile(icon: LucideIcons.timer),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Average Waiting Time', style: AppTheme.sans(14, weight: FontWeight.w700, color: AppTheme.ink)),
              Text('Minutes per party, used for wait estimates',
                  style: AppTheme.sans(11, color: AppTheme.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: AppTheme.accentSoft, borderRadius: BorderRadius.circular(999)),
            child: Text('$_avgMinutes min', style: AppTheme.mono(12, weight: FontWeight.w800, color: AppTheme.ink)),
          ),
        ]),
        const SizedBox(height: 6),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 6,
            activeTrackColor: AppTheme.brown,
            inactiveTrackColor: AppTheme.border,
            thumbShape: const _RingThumbShape(),
            overlayShape: SliderComponentShape.noOverlay,
            trackShape: const RoundedRectSliderTrackShape(),
            showValueIndicator: ShowValueIndicator.never,
            tickMarkShape: SliderTickMarkShape.noTickMark,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Slider(
              value: _avgMinutes.toDouble(),
              min: 1,
              max: 60,
              divisions: 59,
              onChangeStart: (_) => _avgMinutesAtDragStart = _avgMinutes,
              onChanged: (v) => setState(() => _avgMinutes = v.round()),
              onChangeEnd: (v) => _saveAvgMinutes(v.round(), _avgMinutesAtDragStart),
            ),
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          for (final t in const [1, 20, 40, 60]) Text('$t min', style: tickStyle),
        ]),
      ]),
    );
  }

  Widget _tableModeRow() {
    return Row(children: [
      const QeIconTile(icon: LucideIcons.armchair),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Table Management', style: AppTheme.sans(13.5, weight: FontWeight.w700, color: AppTheme.ink)),
          const SizedBox(height: 2),
          Text(
            _tableModeEnabled
                ? 'Tap a free table and the app tells you who is next, joining tables for big groups.'
                : 'Off: queue only. Call asks guests to come to the counter.',
            style: AppTheme.sans(12, color: AppTheme.body),
          ),
        ]),
      ),
      const SizedBox(width: 12),
      QeToggle(value: _tableModeEnabled, onChanged: _setTableModeEnabled, semanticLabel: 'Table management'),
    ]);
  }

  Widget _aiCallRow() {
    final help = !_tableModeEnabled
        ? 'Needs Table Management: guests are called only when they have a table.'
        : _aiCallEnabled
            ? "If a called guest doesn't come, an AI phones them: press 1 if coming, 2 to leave the queue. 9 AM–9 PM only."
            : 'Off: guests get only the WhatsApp message when their table is ready.';
    return Row(children: [
      const QeIconTile(icon: LucideIcons.phoneCall),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text("AI call when a guest doesn't come", style: AppTheme.sans(13.5, weight: FontWeight.w700, color: AppTheme.ink)),
          const SizedBox(height: 2),
          Text(help, style: AppTheme.sans(12, color: AppTheme.body)),
        ]),
      ),
      const SizedBox(width: 12),
      QeToggle(value: _aiCallEnabled, onChanged: _setAiCallEnabled, semanticLabel: 'AI calls'),
    ]);
  }

  Widget _customerNotificationsRow() {
    return Row(children: [
      const QeIconTile(icon: LucideIcons.messageSquare),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Customer Notifications', style: AppTheme.sans(13.5, weight: FontWeight.w700, color: AppTheme.ink)),
          const SizedBox(height: 2),
          Text('Notify customers automatically on status changes.',
              style: AppTheme.sans(12, color: AppTheme.body)),
        ]),
      ),
      const SizedBox(width: 12),
      QeToggle(value: _smsEnabled, onChanged: _setSmsEnabled, semanticLabel: 'Customer notifications'),
    ]);
  }

  /// Channels a cafe can pick now. SMS waits for DLT approval; add 'sms' and 'both' back when it is approved.
  static const Set<String> _availableChannels = {'whatsapp'};

  Widget _channelBlock() {
    const options = [
      ('sms', LucideIcons.smartphone, 'SMS'),
      ('whatsapp', LucideIcons.messageCircle, 'WhatsApp'),
      ('both', LucideIcons.send, 'Both'),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Send via', style: AppTheme.sans(13.5, weight: FontWeight.w700, color: AppTheme.ink)),
        const SizedBox(height: 10),
        Row(children: [
          for (final (i, (value, icon, title)) in options.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: _ChannelTile(
                icon: icon,
                title: title,
                selected: _notificationChannel == value,
                available: _availableChannels.contains(value),
                onTap: () => _setChannel(value, title),
              ),
            ),
          ],
        ]),
      ]),
    );
  }
}

// ── Pieces ─────────────────────────────────────────────────────────────────────

/// White titled section card (radius 22, hairline border, soft shadow).
class _SettingsCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _SettingsCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.cardRadius),
        border: Border.all(color: const Color(0xCCE6D9CA)),
        boxShadow: const [BoxShadow(offset: Offset(0, 6), blurRadius: 18, spreadRadius: -8, color: Color(0x0F1B1310))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: AppTheme.serif(16, color: AppTheme.ink)),
        const SizedBox(height: 12),
        ...children,
      ]),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => const Divider(height: 1, color: Color(0xA6E6D9CA));
}

/// Channel option tile: icon and check on top, title below (three fit in one row).
class _ChannelTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool selected;
  /// False for a channel that is not offered yet: greyed out, not tappable, says "Coming soon".
  final bool available;
  final VoidCallback onTap;
  const _ChannelTile({required this.icon, required this.title, required this.selected, required this.available, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: title,
      excludeSemantics: true,
      enabled: available,
      child: Opacity(
        opacity: available ? 1 : 0.5,
        child: QePressable(
        onTap: available ? onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? const Color(0x99FBEAD6) : AppTheme.cream,
            borderRadius: BorderRadius.circular(AppTheme.buttonRadius),
            border: Border.all(color: selected ? AppTheme.brown : AppTheme.border, width: 2),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, size: 16, color: selected ? AppTheme.brown : AppTheme.muted),
              const Spacer(),
              if (selected) const Icon(LucideIcons.checkCircle2, size: 16, color: AppTheme.brown),
            ]),
            const SizedBox(height: 8),
            Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sans(12.5, weight: FontWeight.w700, color: AppTheme.ink)),
            if (!available)
              Text('Coming soon', style: AppTheme.sans(10.5, weight: FontWeight.w600, color: AppTheme.muted)),
          ]),
        ),
      ),
      ),
    );
  }
}

/// Slider thumb: 22px copper circle with a 3px white ring and a soft shadow.
class _RingThumbShape extends SliderComponentShape {
  const _RingThumbShape();

  static const double _radius = 11;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size.fromRadius(_radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    // Grows a little and darkens while dragged, as in the design.
    final t = activationAnimation.value;
    final r = _radius * (1 + 0.1 * t);
    canvas.drawCircle(
      center.translate(0, 2),
      r,
      Paint()
        ..color = const Color(0x401B1310)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(center, r, Paint()..color = Colors.white);
    canvas.drawCircle(center, r - 3, Paint()..color = Color.lerp(AppTheme.brown, AppTheme.brownHover, t)!);
  }
}
