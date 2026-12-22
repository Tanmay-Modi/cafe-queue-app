import 'package:cafe_queue_app/models/ai_call_info.dart';
import 'package:cafe_queue_app/models/queue_entry.dart';
import 'package:cafe_queue_app/screens/widgets/ai_call_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Builds a called guest from API json with the given "ai_call" (left out when null).
QueueEntry buildCalledGuest(Object? aiCall) => QueueEntry.fromJson({
      'id': 1,
      'queue_number': 12,
      'phone': '9876543210',
      'status': 'called',
      'position': 0,
      'created_at': '2026-12-21T12:00:00+00:00',
      'ai_call': ?aiCall,
    });

void main() {
  group('AI call in the guest list', () {
    test('an older server or AI calls off gives no badge', () {
      expect(buildCalledGuest(null).aiCall, isNull);
      expect(buildCalledGuest('coming').aiCall, isNull);
    });

    test('the state, due time and reason are read', () {
      final due = buildCalledGuest({'state': 'scheduled', 'due_at': '2026-12-21T12:01:08+00:00'}).aiCall!;
      expect(due.state, 'scheduled');
      expect(due.dueAt, DateTime.utc(2026, 12, 21, 12, 1, 8).toLocal());

      final notCalled = buildCalledGuest({'state': 'not_called', 'reason': 'outside_hours'}).aiCall!;
      expect(notCalled.reason, 'outside_hours');
    });

    test('a changed badge counts as a change, so the list redraws', () {
      expect(buildCalledGuest({'state': 'calling'}), isNot(buildCalledGuest({'state': 'coming'})));
      expect(buildCalledGuest({'state': 'coming'}), buildCalledGuest({'state': 'coming'}));
    });

    test('every state has staff words', () {
      String label(Map<String, dynamic> json) => AiCallBadge.label(AiCallInfo.fromJson(json)!);

      expect(label({'state': 'scheduled'}), 'AI call soon');
      expect(label({'state': 'calling'}), 'AI calling…');
      expect(label({'state': 'coming'}), 'Coming');
      expect(label({'state': 'left'}), 'Left on AI call');
      expect(label({'state': 'not_picked'}), "Didn't pick up");
      expect(label({'state': 'no_reply'}), 'Picked up, no reply');
      expect(label({'state': 'not_called', 'reason': 'outside_hours'}), 'Not called: after 9 PM');
      expect(label({'state': 'not_called', 'reason': 'weekly_limit'}), 'Not called: weekly limit');
      expect(label({'state': 'not_called', 'reason': 'no_table'}), 'Not called: no table');
      expect(label({'state': 'not_called', 'reason': 'something_new'}), 'Not called: line problem');
    });

    testWidgets('the badge shows its words', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Center(child: AiCallBadge(info: AiCallInfo(state: 'coming')))),
      ));

      expect(find.text('Coming'), findsOneWidget);
    });
  });
}
