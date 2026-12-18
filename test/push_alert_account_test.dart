// Which phones register for pushes: the owner and staff who call guests, never a table-only phone.
import 'package:cafe_queue_app/models/app_account.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('owner and queue manager phones get push alerts; a table manager phone does not', () {
    expect(AppAccount.owner.getsPushAlerts, isTrue);
    expect(const AppAccount(isOwner: false, name: 'Meena', canManageQueue: true, canManageTables: false).getsPushAlerts, isTrue);
    expect(const AppAccount(isOwner: false, name: 'Ravi', canManageQueue: false, canManageTables: true).getsPushAlerts, isFalse);
  });
}
