// Old "T2 is free" notifications are cleared when the app opens and each time it comes back to the front.
import 'package:cafe_queue_app/screens/notifications/widgets/table_alert_cleaner.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('clears table alerts on open and on every return to the app', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(tableAlertsChannel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(tableAlertsChannel, null));

    await tester.pumpWidget(const TableAlertCleaner(child: SizedBox()));
    expect(calls, ['clearTableAlerts']);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(calls, ['clearTableAlerts', 'clearTableAlerts']);
  });
}
