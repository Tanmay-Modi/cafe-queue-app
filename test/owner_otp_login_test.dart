// Owners sign in and register with their mobile number and a 6-digit code: no email or
// password, wrong codes never block, and Resend unlocks one minute after the last code.
import 'package:cafe_queue_app/models/app_account.dart';
import 'package:cafe_queue_app/providers/auth_provider.dart';
import 'package:cafe_queue_app/providers/providers.dart';
import 'package:cafe_queue_app/screens/auth/login_screen.dart';
import 'package:cafe_queue_app/services/api_service.dart';
import 'package:cafe_queue_app/services/storage_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

const _rightCode = '482913';
const _signedIn = {'token': 'jwt', 'cafe_id': 7, 'cafe_name': 'Brew Lab', 'role': 'cafe_management', 'account_status': 'active'};

/// API double: accepts only [_rightCode] and records what the screen sends.
class _OtpApi implements ApiService {
  final sentCodes = <String>[];
  final loginTries = <String>[];
  Map<String, String>? registered;

  /// When set, asking for a register code answers 409 (number already registered).
  bool phoneTaken = false;

  /// When set, asking for a sign-in code answers 404 (no account with this number).
  bool phoneUnknown = false;

  @override
  Future<int> sendOwnerOtp({required String phone, required String purpose}) async {
    if (purpose == 'register' && phoneTaken) {
      throw _error('/auth/otp/send', 409, {'error': 'This phone number is already registered. Please sign in.'});
    }
    if (purpose == 'login' && phoneUnknown) {
      throw _error('/auth/otp/send', 404, {'error': 'This phone number is not registered. Please create an account.'});
    }
    sentCodes.add('$purpose:$phone');
    return 60;
  }

  @override
  Future<Map<String, dynamic>> loginWithOtp({required String phone, required String otp}) async {
    loginTries.add(otp);
    if (otp != _rightCode) throw _error('/auth/otp/login', 401, {'error': 'Invalid or expired code.'});
    return Map.of(_signedIn);
  }

  @override
  Future<Map<String, dynamic>> register({
    required String cafeName,
    required String managerName,
    required String phone,
    required String otp,
  }) async {
    if (otp != _rightCode) throw _error('/register', 422, {'error': 'Invalid or expired code.'});
    registered = {'cafe_name': cafeName, 'manager_name': managerName, 'phone': phone, 'otp': otp};
    return Map.of(_signedIn);
  }

  DioException _error(String path, int status, Map<String, dynamic> data) {
    final request = RequestOptions(path: path);
    return DioException(requestOptions: request, response: Response(requestOptions: request, statusCode: status, data: data));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Storage double that keeps the saved token in memory.
class _MemoryStorage implements StorageService {
  String? token;

  @override
  Future<void> saveAuth({required String token, required int cafeId, required String cafeName, required AppAccount account}) async => this.token = token;

  @override
  Future<AppAccount> readAccount() async => AppAccount.owner;

  @override
  Future<String?> getToken() async => token;

  @override
  Future<String?> getCafeName() async => null;

  @override
  Future<int?> getCafeId() async => null;

  @override
  Future<void> clearAuth() async => token = null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  testWidgets('sign in has no password: mobile number, then the code', (tester) async {
    final (api, storage, container) = await _pumpLogin(tester);

    expect(find.text('PASSWORD'), findsNothing);
    expect(find.text('Forgot Password?'), findsNothing);
    await _sendCode(tester, '9876543210');

    expect(api.sentCodes, ['login:9876543210']);
    expect(find.text('Enter Code'), findsOneWidget);
    // The code stays valid for 10 minutes.
    expect(find.text('10:00'), findsOneWidget);
    await tester.enterText(find.byType(TextField), _rightCode);
    await _settle(tester);

    expect(api.loginTries, [_rightCode]);
    expect(storage.token, 'jwt');
    expect(container.read(authProvider).value?.status, AuthStatus.authenticated);
    await _disposeTimers(tester);
  });

  testWidgets('wrong codes show an error but never block the right one', (tester) async {
    final (api, _, container) = await _pumpLogin(tester);
    await _sendCode(tester, '9876543210');

    for (final wrong in ['111111', '222222', '333333', '444444', '555555', '666666']) {
      await tester.enterText(find.byType(TextField), wrong);
      await _settle(tester);
      expect(find.text('Invalid or expired code.'), findsOneWidget);
      // Boxes are emptied, so the next code can be typed at once.
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    }
    await tester.enterText(find.byType(TextField), _rightCode);
    await _settle(tester);

    expect(api.loginTries.length, 7);
    expect(container.read(authProvider).value?.status, AuthStatus.authenticated);
    await _disposeTimers(tester);
  });

  testWidgets('an unknown or deleted number is told to register and stays on the number step', (tester) async {
    final (api, storage, _) = await _pumpLogin(tester);
    api.phoneUnknown = true;
    await _sendCode(tester, '9876543210');

    expect(find.text('This phone number is not registered. Please create an account.'), findsOneWidget);
    expect(find.text('Enter Code'), findsNothing);
    expect(find.text('Send Code'), findsOneWidget);
    expect(api.sentCodes, isEmpty);
    expect(storage.token, isNull);
    await _disposeTimers(tester);
  });

  testWidgets('Resend unlocks one minute after the code', (tester) async {
    final (api, _, _) = await _pumpLogin(tester);
    await _sendCode(tester, '9876543210');

    expect(find.text('Resend code in 01:00'), findsOneWidget);
    await tester.tap(find.text('Resend code in 01:00'));
    await tester.pump();
    expect(api.sentCodes.length, 1);

    await tester.pump(const Duration(seconds: 30));
    expect(find.text('Resend code in 00:30'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
    await tester.tap(find.text("Didn't receive a code? Resend"));
    await tester.pump();

    expect(api.sentCodes, ['login:9876543210', 'login:9876543210']);
    expect(find.text('Resend code in 01:00'), findsOneWidget);
    await _disposeTimers(tester);
  });

  testWidgets('register has no email or password and sends the code with the café details', (tester) async {
    final (api, _, container) = await _pumpLogin(tester, initialTab: 1);

    expect(find.text('EMAIL ADDRESS'), findsNothing);
    expect(find.text('PASSWORD'), findsNothing);
    await tester.enterText(find.byType(TextFormField).at(0), 'Brew Lab');
    await tester.enterText(find.byType(TextFormField).at(1), 'Asha Patel');
    await _sendCode(tester, '9876543210', fieldIndex: 2);

    expect(api.sentCodes, ['register:9876543210']);
    expect(find.text('Verify Your Number'), findsOneWidget);
    await tester.enterText(find.byType(TextField), _rightCode);
    await _settle(tester);

    expect(api.registered, {'cafe_name': 'Brew Lab', 'manager_name': 'Asha Patel', 'phone': '9876543210', 'otp': _rightCode});
    expect(container.read(authProvider).value?.status, AuthStatus.authenticated);
    await _disposeTimers(tester);
  });

  testWidgets('a registered number is told to sign in and stays on the form', (tester) async {
    final (api, _, _) = await _pumpLogin(tester, initialTab: 1);
    api.phoneTaken = true;
    await tester.enterText(find.byType(TextFormField).at(0), 'Brew Lab');
    await tester.enterText(find.byType(TextFormField).at(1), 'Asha Patel');
    await _sendCode(tester, '9876543210', fieldIndex: 2);

    expect(find.text('This phone number is already registered. Please sign in.'), findsOneWidget);
    expect(find.text('Verify Your Number'), findsNothing);
    await _disposeTimers(tester);
  });
}

/// Login screen with the API and storage doubles and the real auth notifier.
Future<(_OtpApi, _MemoryStorage, ProviderContainer)> _pumpLogin(WidgetTester tester, {int initialTab = 0}) async {
  tester.view.physicalSize = const Size(412, 915) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final api = _OtpApi();
  final storage = _MemoryStorage();
  final container = ProviderContainer(overrides: [
    apiServiceProvider.overrideWithValue(api),
    storageServiceProvider.overrideWithValue(storage),
  ]);
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(home: LoginScreen(initialTab: initialTab)),
  ));
  await tester.pumpAndSettle();
  // The test font is wider than Manrope, so the tab row may overflow; that is not under test.
  tester.takeException();
  return (api, storage, container);
}

/// Types the mobile number and taps Send Code.
Future<void> _sendCode(WidgetTester tester, String phone, {int fieldIndex = 0}) async {
  await tester.enterText(find.byType(TextFormField).at(fieldIndex), phone);
  await tester.tap(find.text('Send Code'));
  await _settle(tester);
  tester.takeException();
}

/// Lets the request finish and the step switch animate. Not pumpAndSettle: the code
/// countdown and the blinking cursor never settle.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

/// Removes the screen so the code countdown and toasts stop before the test ends.
Future<void> _disposeTimers(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}
