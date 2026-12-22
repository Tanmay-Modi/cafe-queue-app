import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../config/app_theme.dart';
import '../../models/ai_call_info.dart';

/// Small pill telling staff where a called guest's AI phone call stands: due, calling, coming,
/// left, or no answer. Shown next to the guest; nothing is shown when the guest has no AI call.
class AiCallBadge extends StatelessWidget {
  final AiCallInfo info;
  const AiCallBadge({super.key, required this.info});

  /// "AI call at 12:01 PM", "Coming", "Didn't pick up"...
  static String label(AiCallInfo info) => switch (info.state) {
        'scheduled' => info.dueAt == null ? 'AI call soon' : 'AI call at ${DateFormat('h:mm a').format(info.dueAt!)}',
        'calling' => 'AI calling…',
        'coming' => 'Coming',
        'left' => 'Left on AI call',
        'not_picked' => "Didn't pick up",
        'no_reply' => 'Picked up, no reply',
        'not_called' => 'Not called: ${reasonLabel(info.reason)}',
        _ => 'AI call',
      };

  /// Why no call was made, in staff words.
  static String reasonLabel(String? reason) => switch (reason) {
        'outside_hours' => 'after 9 PM',
        'weekly_limit' => 'weekly limit',
        'do_not_call' => 'guest blocked calls',
        'no_table' => 'no table',
        _ => 'line problem',
      };

  static IconData icon(String state) => switch (state) {
        'scheduled' => LucideIcons.timer,
        'calling' => LucideIcons.phoneOutgoing,
        'coming' => LucideIcons.checkCircle,
        'left' => LucideIcons.xCircle,
        'not_picked' => LucideIcons.phoneMissed,
        'no_reply' => LucideIcons.micOff,
        _ => LucideIcons.phoneOff,
      };

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg) = switch (info.state) {
      'calling' => (AppTheme.blueBg, AppTheme.blueText),
      'coming' => (AppTheme.greenBg, AppTheme.green),
      'left' => (AppTheme.redBg, AppTheme.redText),
      'not_picked' || 'no_reply' => (AppTheme.amberBg, AppTheme.amberText),
      _ => (AppTheme.sand, AppTheme.body),
    };
    return Semantics(
      label: label(info),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon(info.state), size: 13, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(label(info),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sans(11, weight: FontWeight.w700, color: fg)),
          ),
        ]),
      ),
    );
  }
}
