import 'package:cafe_queue_app/models/cafe_settings.dart';
import 'package:cafe_queue_app/providers/providers.dart';
import 'package:cafe_queue_app/screens/settings/settings_screen.dart';
import 'package:cafe_queue_app/services/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// API double for Settings: answers with the stored settings and records each change.
class _SettingsApi implements ApiService {
  _SettingsApi({required this.aiCallAvailable});

  final bool aiCallAvailable;
  bool aiCallEnabled = true;
  final changes = <Map<String, dynamic>>[];

  CafeSettings get _settings => CafeSettings(
        averageMinutesPerParty: 10, smsEnabled: true, notificationChannel: 'whatsapp', queueEnabled: true,
        tableModeEnabled: true, aiCallAvailable: aiCallAvailable, aiCallEnabled: aiCallEnabled,
      );

  @override
  Future<CafeSettings> getSettings() async => _settings;

  @override
  Future<CafeSettings> updateSettings(Map<String, dynamic> data) async {
    changes.add(data);
    if (data['ai_call_enabled'] is bool) aiCallEnabled = data['ai_call_enabled'] as bool;
    return _settings;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_SettingsApi> _openSettings(WidgetTester tester, {required bool aiCallAvailable}) async {
  final api = _SettingsApi(aiCallAvailable: aiCallAvailable);
  await tester.binding.setSurfaceSize(const Size(420, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ProviderScope(
    overrides: [apiServiceProvider.overrideWithValue(api)],
    child: const MaterialApp(home: SettingsScreen()),
  ));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('without admin availability the AI call switch is hidden', (tester) async {
    await _openSettings(tester, aiCallAvailable: false);

    expect(find.text("AI call when a guest doesn't come"), findsNothing);
  });

  testWidgets('the owner turns AI calls off and the change is saved', (tester) async {
    final api = await _openSettings(tester, aiCallAvailable: true);
    expect(find.text("AI call when a guest doesn't come"), findsOneWidget);
    expect(find.textContaining('press 1 if coming, 2 to leave the queue'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('AI calls'));
    await tester.pumpAndSettle();

    expect(api.changes, [
      {'ai_call_enabled': false},
    ]);
    expect(find.text('Off: guests get only the WhatsApp message when their table is ready.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
