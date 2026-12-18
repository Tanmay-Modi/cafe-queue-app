import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../models/app_account.dart';

class StorageService {
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _keyToken    = 'jwt_token';
  static const _keyCafeId   = 'cafe_id';
  static const _keyCafeName = 'cafe_name';
  static const _keyTableMode = 'table_mode_enabled';
  static const _keyAccount  = 'app_account';

  /// The token is attached to every API call (several a minute while a screen is live), so it is
  /// read from secure storage once and kept in memory; saving or clearing the login updates it.
  static String? _cachedToken;
  static bool _tokenLoaded = false;

  Future<void> saveAuth({
    required String token,
    required int cafeId,
    required String cafeName,
    required AppAccount account,
  }) async {
    _cachedToken = token;
    _tokenLoaded = true;
    await Future.wait([
      _storage.write(key: _keyToken,    value: token),
      _storage.write(key: _keyCafeId,   value: cafeId.toString()),
      _storage.write(key: _keyCafeName, value: cafeName),
      _storage.write(key: _keyAccount,  value: jsonEncode(account.toJson())),
    ]);
  }

  /// Who signed in on this phone; the owner for sessions saved before staff accounts existed.
  Future<AppAccount> readAccount() async {
    final value = await _storage.read(key: _keyAccount);
    if (value == null) return AppAccount.owner;
    try {
      return AppAccount.fromJson((jsonDecode(value) as Map).cast<String, dynamic>());
    } catch (_) {
      return AppAccount.owner;
    }
  }

  Future<String?> getToken() async {
    if (_tokenLoaded) return _cachedToken;
    final token = await _storage.read(key: _keyToken);
    _cachedToken = token;
    _tokenLoaded = true;
    return token;
  }

  Future<String?> getCafeName() => _storage.read(key: _keyCafeName);

  Future<int?> getCafeId() async {
    final val = await _storage.read(key: _keyCafeId);
    return val != null ? int.tryParse(val) : null;
  }

  /// Table management as last loaded from the server; null when never saved. Removed with the
  /// login (clearAuth deletes everything).
  Future<bool?> readTableModeEnabled() async {
    final value = await _storage.read(key: _keyTableMode);
    return value == null ? null : value == '1';
  }

  /// Saves the Table management setting the server just sent.
  Future<void> saveTableModeEnabled(bool enabled) => _storage.write(key: _keyTableMode, value: enabled ? '1' : '0');

  Future<void> clearAuth() {
    _cachedToken = null;
    _tokenLoaded = true;
    return _storage.deleteAll();
  }
}
