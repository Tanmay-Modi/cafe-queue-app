import 'package:cafe_queue_app/models/cafe_settings.dart';
import 'package:cafe_queue_app/providers/providers.dart';
import 'package:cafe_queue_app/screens/settings/settings_screen.dart';
import 'package:cafe_queue_app/services/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// API double for Settings: answers with the stored settings and records each change.
class _SettingsApi implements ApiService {
  _SettingsApi({required this.smsAvailable});

  final bool smsAvailable;
  String channel = 'whatsapp';
  final changes = <Map<String, dynamic>>[];

  CafeSettings get _settings => CafeSettings(
        averageMinutesPerParty: 10, smsEnabled: true, notificationChannel: channel, queueEnabled: true,
        smsAvailable: smsAvailable,
      );

  @override
  Future<CafeSettings> getSettings() async => _settings;

  @override
  Future<CafeSettings> updateSettings(Map<String, dynamic> data) async {
    changes.add(data);
    if (data['notification_channel'] is String) channel = data['notification_channel'] as String;
    return _settings;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_SettingsApi> _openSettings(WidgetTester tester, {required bool smsAvailable}) async {
  final api = _SettingsApi(smsAvailable: smsAvailable);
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
  test('sms_available is read from the settings answer and is off when missing', () {
    final base = {'average_minutes_per_party': 10, 'notification_channel': 'whatsapp'};

    expect(CafeSettings.fromJson({...base, 'sms_available': true}).smsAvailable, isTrue);
    expect(CafeSettings.fromJson(base).smsAvailable, isFalse);
  });

  testWidgets('while SMS is not available, SMS and Both say Coming soon and cannot be picked', (tester) async {
    final api = await _openSettings(tester, smsAvailable: false);

    expect(find.text('Coming soon'), findsNWidgets(2));
    await tester.tap(find.bySemanticsLabel('Both'));
    await tester.pumpAndSettle();

    expect(api.changes, isEmpty);
  });

  testWidgets('once SMS is available the owner picks Both and the change is saved', (tester) async {
    final api = await _openSettings(tester, smsAvailable: true);

    expect(find.text('Coming soon'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Both'));
    await tester.pumpAndSettle();

    expect(api.changes, [
      {'notification_channel': 'both'},
    ]);
    await tester.pump(const Duration(seconds: 5));
  });
}
