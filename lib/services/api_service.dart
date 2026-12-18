import 'package:dio/dio.dart';
import 'package:image_picker/image_picker.dart';
import '../config/app_config.dart';
import '../models/cafe_profile.dart';
import '../models/cafe_settings.dart';
import '../models/cafe_table.dart';
import '../models/table_next_action.dart';
import '../models/table_suggestion.dart';
import '../models/dashboard_stats.dart';
import '../models/owner_notification.dart';
import '../models/queue_action_result.dart';
import '../models/queue_entry.dart';
import '../models/staff_member.dart';
import 'storage_service.dart';

class ApiService {
  late final Dio _dio;
  final StorageService _storage;
  final void Function()? _onUnauthorized;
  /// Called with the suspension state, its reason and the support contacts the server sends with it.
  final void Function(bool suspended, String? reason, Map<String, dynamic> support)? _onSuspensionChanged;

  ApiService(
    this._storage, {
    void Function()? onUnauthorized,
    void Function(bool suspended, String? reason, Map<String, dynamic> support)? onSuspensionChanged,
  })  : _onUnauthorized = onUnauthorized,
        _onSuspensionChanged = onSuspensionChanged {
    _dio = Dio(BaseOptions(
      baseUrl: AppConfig.baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
    ));

    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        final token = await _storage.getToken();
        if (token != null) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        return handler.next(options);
      },
      onResponse: (response, handler) {
        // A successful protected call proves the account is active again.
        if (!_isPublicPath(response.requestOptions.path) &&
            response.requestOptions.path != '/cafe-push-device' &&
            !response.requestOptions.path.startsWith('/owner-notifications')) {
          _onSuspensionChanged?.call(false, null, const {});
        }
        return handler.next(response);
      },
      onError: (error, handler) {
        if (isSuspendedResponse(error.response?.statusCode, error.response?.data)) {
          _onSuspensionChanged?.call(true, suspensionReason(error.response?.data), suspensionSupport(error.response?.data));
        }
        if (error.response?.statusCode == 401) {
          // Only treat 401 as "session expired" for protected API calls.
          // A 401 on /auth/* means a wrong code — do NOT
          // trigger logout, which would rebuild the screen and swallow the error toast.
          final path = error.requestOptions.path;
          if (!_isPublicPath(path) && path != '/cafe-push-device') {
            _onUnauthorized?.call();
          }
        }
        return handler.next(error);
      },
    ));
  }

  static bool _isPublicPath(String path) =>
      path == '/register' || path.startsWith('/auth/');

  Future<void> updateCafePushDevice(String token, {bool revoke = false}) async {
    await _dio.request<void>(
      '/cafe-push-device',
      data: {'token': token},
      options: Options(
        method: revoke ? 'DELETE' : 'POST',
        sendTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 3),
      ),
    );
  }

  /// True when the server blocked the call because the account is suspended.
  static bool isSuspendedResponse(int? statusCode, Object? data) =>
      statusCode == 403 && data is Map && data['code'] == 'account_suspended';

  static String? suspensionReason(Object? data) {
    final reason = data is Map ? data['suspension_reason'] : null;
    return reason is String && reason.trim().isNotEmpty ? reason.trim() : null;
  }

  /// Support contacts sent with a suspension, so an owner already signed in can reach support.
  static Map<String, dynamic> suspensionSupport(Object? data) {
    final support = data is Map ? data['support'] : null;
    return support is Map ? support.cast<String, dynamic>() : const {};
  }

  // ── Auth ────────────────────────────────────────────────────────────────────
  // Owners have no email or password: sign-in, registration and account deletion
  // all use a 6-digit code sent to the owner's mobile number.

  /// Sends a code to sign in ([purpose] "login") or to register ("register").
  /// Returns the seconds before another code can be asked for.
  Future<int> sendOwnerOtp({required String phone, required String purpose}) async {
    final res = await _dio.post('/auth/otp/send', data: {'phone': phone, 'purpose': purpose});
    final seconds = (res.data as Map)['resend_after_seconds'];
    return seconds is int ? seconds : 60;
  }

  Future<Map<String, dynamic>> loginWithOtp({required String phone, required String otp}) async {
    final res = await _dio.post('/auth/otp/login', data: {'phone': phone, 'otp': otp});
    return res.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> register({
    required String cafeName,
    required String managerName,
    required String phone,
    required String otp,
  }) async {
    final res = await _dio.post('/register', data: {
      'cafe_name':    cafeName,
      'manager_name': managerName,
      'phone':        phone,
      'otp':          otp,
    });
    return res.data as Map<String, dynamic>;
  }

  /// Ends the owner's session on every phone. [token] is sent as given, because
  /// sign-out clears the saved token at the same time.
  Future<void> logoutOwner(String token) async {
    await _dio.post<void>(
      '/auth/logout',
      options: Options(
        headers: {'Authorization': 'Bearer $token'},
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ),
    );
  }

  /// Sends the code that confirms deleting the account. Returns the seconds before another.
  Future<int> sendAccountDeletionCode() async {
    final res = await _dio.post('/account/delete-code');
    final seconds = (res.data as Map)['resend_after_seconds'];
    return seconds is int ? seconds : 60;
  }

  Future<void> deleteAccount({required String otp}) async {
    await _dio.delete('/account', data: {'otp': otp, 'confirmation': 'DELETE'});
  }

  // ── Profile & Logo ──────────────────────────────────────────────────────────

  Future<CafeProfile> getProfile() async {
    final res = await _dio.get('/profile');
    return CafeProfile.fromJson(res.data as Map<String, dynamic>);
  }

  Future<CafeProfile> updateProfile({
    String? name,
    String? phone,
    String? address,
  }) async {
    final res = await _dio.patch('/profile', data: {
      if (name    != null) 'name':    name,
      if (phone   != null) 'phone':   phone,
      if (address != null) 'address': address,
    });
    return CafeProfile.fromJson(res.data as Map<String, dynamic>);
  }

  Future<String> uploadLogo(XFile image) async {
    final form = FormData.fromMap({
      'logo': await MultipartFile.fromFile(image.path, filename: image.name),
    });
    final res = await _dio.post(
      '/profile/logo',
      data: form,
      options: Options(headers: {'Content-Type': 'multipart/form-data'}),
    );
    return (res.data as Map<String, dynamic>)['logo_url'] as String;
  }

  Future<void> deleteLogo() async {
    await _dio.delete('/profile/logo');
  }

  // ── Dashboard ───────────────────────────────────────────────────────────────

  // ── Polled screens ─────────────────────────────────────────────────────────

  /// Last answer of each polled GET with its ETag, kept per login so another cafe never sees it.
  final Map<String, ({String? token, String etag, Object value})> _pollCache = {};

  /// GET for screens re-checked every few seconds. Sends back the last ETag; when nothing changed
  /// the server answers "304 Not Modified" with no body and the same parsed object is returned,
  /// so there is nothing to download, parse or redraw.
  Future<T> _getPolled<T extends Object>(String path, T Function(dynamic data) parse) async {
    final token = await _storage.getToken();
    final cached = _pollCache[path];
    final usable = cached != null && cached.token == token ? cached : null;
    final res = await _dio.get(
      path,
      options: Options(
        headers: {if (usable != null) 'If-None-Match': usable.etag},
        validateStatus: (status) => status != null && ((status >= 200 && status < 300) || status == 304),
      ),
    );
    if (res.statusCode == 304) {
      if (usable != null) return usable.value as T;
      throw DioException(requestOptions: res.requestOptions, response: res, message: 'Unexpected 304 for $path');
    }
    final value = parse(res.data);
    final etag = res.headers.value('etag');
    if (etag != null) {
      _pollCache[path] = (token: token, etag: etag, value: value);
    } else {
      _pollCache.remove(path);
    }
    return value;
  }

  Future<DashboardStats> getDashboard() => _getPolled('/dashboard', (data) {
        final json = data as Map<String, dynamic>;
        final payload = json['data'] is Map<String, dynamic>
            ? json['data'] as Map<String, dynamic>
            : json;
        return DashboardStats.fromJson(payload);
      });

  // ── Owner notifications ─────────────────────────────────────────────────────

  Future<OwnerNotificationPage> listOwnerNotifications({int? before}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/owner-notifications',
      queryParameters: {'before': ?before},
    );
    final data = response.data!;
    return (
      items: (data['items'] as List<dynamic>)
          .map((item) => OwnerNotification.fromJson(item as Map<String, dynamic>))
          .toList(),
      nextCursor: data['next_cursor'] as int?,
    );
  }

  Future<int> countUnreadOwnerNotifications() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/owner-notifications/unread-count',
    );
    return response.data!['count'] as int;
  }

  Future<void> markOwnerNotificationRead(int id) async {
    await _dio.post<void>('/owner-notifications/$id/read');
  }

  /// Marks every unread notification of the signed-in owner as read.
  Future<void> markAllOwnerNotificationsRead() async {
    await _dio.post<void>('/owner-notifications/read-all');
  }

  // ── Queue ───────────────────────────────────────────────────────────────────

  Future<List<QueueEntry>> getQueueHistory({required String date}) async {
    final res = await _dio.get('/queue/history', queryParameters: {'date': date});
    final data = (res.data as Map<String, dynamic>)['data'] as List<dynamic>;
    return data.map((e) => QueueEntry.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<QueueEntry>> getTodayQueue() => _getPolled('/queue/today', (data) {
        final list = (data as Map<String, dynamic>)['data'] as List<dynamic>;
        return list.map((e) => QueueEntry.fromJson(e as Map<String, dynamic>)).toList();
      });

  Future<Map<String, dynamic>> addCustomer({
    required String phone,
    required int partySize,
    String? customerName,
    bool forceDuplicate = false,
  }) async {
    final res = await _dio.post('/queue', data: {
      'phone':           phone,
      'party_size':      partySize,
      if (customerName != null) 'customer_name': customerName,
      if (forceDuplicate) 'force_duplicate': true,
    });
    return res.data as Map<String, dynamic>;
  }

  /// Corrects a guest's phone, party size and name; throws a DioException with 409 for a phone already in the queue.
  Future<QueueEntry> updateCustomer(int id, {
    required String phone,
    required int partySize,
    String? customerName,
  }) async {
    final res = await _dio.patch('/queue/$id', data: {
      'phone':         phone,
      'party_size':    partySize,
      'customer_name': customerName ?? '',
    });
    return QueueEntry.fromJson((res.data as Map<String, dynamic>)['entry'] as Map<String, dynamic>);
  }

  Future<QueueEntry> getEntry(int id) async {
    final res = await _dio.get('/queue/$id');
    return QueueEntry.fromJson(res.data as Map<String, dynamic>);
  }

  /// Call, Cancel and No-show can be undone: the answer says how long, and the guest's message waits that long.
  /// [tableIds] holds those free tables for the guest in the same step; empty is the plain call.
  Future<QueueActionResult> callCustomer(int id, {List<int> tableIds = const []}) =>
      _patchUndoableAction(id, 'call', data: tableIds.isEmpty ? null : {'table_ids': tableIds});
  Future<QueueEntry> seatCustomer(int id)          => _patchAction(id, 'seat');
  Future<QueueEntry> skipCustomer(int id)          => _patchAction(id, 'skip');
  Future<QueueActionResult> cancelCustomer(int id) => _patchUndoableAction(id, 'cancel');
  Future<QueueActionResult> noShowCustomer(int id) => _patchUndoableAction(id, 'no-show');
  /// Undoes a call made by mistake (guest keeps token and place).
  Future<QueueEntry> undoCall(int id)       => _patchAction(id, 'undo-call');
  /// Brings a guest cancelled, skipped or marked no-show by mistake back to the queue.
  Future<QueueEntry> restoreCustomer(int id) => _patchAction(id, 'restore');

  Future<QueueEntry> _patchAction(int id, String action) async {
    final res = await _dio.patch('/queue/$id/$action');
    return QueueEntry.fromJson((res.data as Map<String, dynamic>)['entry'] as Map<String, dynamic>);
  }

  Future<QueueActionResult> _patchUndoableAction(int id, String action, {Map<String, dynamic>? data}) async {
    final res = await _dio.patch('/queue/$id/$action', data: data);
    return QueueActionResult.fromJson(res.data as Map<String, dynamic>);
  }

  // ── Tables ──────────────────────────────────────────────────────────────────

  /// The cafe's tables with status and minutes seated (polled while the Tables tab is open).
  Future<List<CafeTable>> getTables() => _getPolled('/tables', (data) {
        final list = (data as Map<String, dynamic>)['data'] as List<dynamic>;
        return [for (final item in list) CafeTable.fromJson(item as Map<String, dynamic>)];
      });

  Future<CafeTable> createTable({required String name, required int seats}) async {
    final res = await _dio.post('/tables', data: {'name': name, 'seats': seats});
    return CafeTable.fromJson(res.data as Map<String, dynamic>);
  }

  Future<CafeTable> updateTable(int id, {required String name, required int seats}) async {
    final res = await _dio.patch('/tables/$id', data: {'name': name, 'seats': seats});
    return CafeTable.fromJson(res.data as Map<String, dynamic>);
  }

  Future<void> deleteTable(int id) => _dio.delete('/tables/$id');

  // ── Staff (owner only) ──────────────────────────────────────────────────────

  /// The cafe's staff: queue managers and table managers.
  Future<List<StaffMember>> getStaff() async {
    final res = await _dio.get('/staff');
    final list = (res.data as Map<String, dynamic>)['data'] as List<dynamic>;
    return [for (final item in list) StaffMember.fromJson(item as Map<String, dynamic>)];
  }

  /// Adds a staff member; 422 with errors.phone when the number already has an account.
  Future<StaffMember> addStaffMember({required String name, required String phone, required bool canManageQueue, required bool canManageTables}) async {
    final res = await _dio.post('/staff', data: {'name': name, 'phone': phone, 'can_manage_queue': canManageQueue, 'can_manage_tables': canManageTables});
    return StaffMember.fromJson(res.data as Map<String, dynamic>);
  }

  /// Changes a staff member; new jobs or a new number sign them out on their phone.
  Future<StaffMember> updateStaffMember(int id, {required String name, required String phone, required bool canManageQueue, required bool canManageTables}) async {
    final res = await _dio.patch('/staff/$id', data: {'name': name, 'phone': phone, 'can_manage_queue': canManageQueue, 'can_manage_tables': canManageTables});
    return StaffMember.fromJson(res.data as Map<String, dynamic>);
  }

  /// Removes a staff member and signs them out.
  Future<void> removeStaffMember(int id) => _dio.delete('/staff/$id');

  /// Seats guests who did not join the queue; [partySize] is optional.
  Future<CafeTable> seatWalkInAtTable(int id, {int? partySize}) =>
      _patchTableAction(id, 'seat', data: {'party_size': ?partySize});
  Future<CafeTable> freeTable(int id)    => _patchTableAction(id, 'free');
  Future<CafeTable> blockTable(int id)   => _patchTableAction(id, 'block');
  Future<CafeTable> unblockTable(int id) => _patchTableAction(id, 'unblock');

  /// Up to three waiting guests that fit the table, best first.
  Future<List<TableSuggestion>> getTableSuggestions(int id) async {
    final res = await _dio.get('/tables/$id/suggestions');
    final list = (res.data as Map<String, dynamic>)['data'] as List? ?? const [];
    return [for (final item in list) TableSuggestion.fromJson(item as Map<String, dynamic>)];
  }

  /// Frees an occupied table and calls the guest to it in one step; the answer also has the undo window.
  Future<({CafeTable table, QueueActionResult call})> freeTableAndCall(int tableId, int queueEntryId) async {
    final res = await _dio.patch('/tables/$tableId/free-and-call', data: {'queue_entry_id': queueEntryId});
    final body = res.data as Map<String, dynamic>;
    return (table: CafeTable.fromJson(body['table'] as Map<String, dynamic>), call: QueueActionResult.fromJson(body));
  }

  /// Whose turn this table is: call a guest, keep it for a big group, or call them to joined tables.
  Future<TableNextAction> getTableNextAction(int tableId) async {
    final res = await _dio.get('/tables/$tableId/next-action');
    return TableNextAction.fromJson((res.data as Map<String, dynamic>)['data'] as Map<String, dynamic>);
  }

  /// Frees the table if guests sat there and calls the guest to it (with the tables kept for them).
  Future<({CafeTable table, QueueActionResult call})> giveTableToGuest(int tableId, int queueEntryId) async {
    final res = await _dio.patch('/tables/$tableId/give', data: {'queue_entry_id': queueEntryId});
    final body = res.data as Map<String, dynamic>;
    return (table: CafeTable.fromJson(body['table'] as Map<String, dynamic>), call: QueueActionResult.fromJson(body));
  }

  /// Frees the table if guests sat there and keeps it for a waiting big group.
  Future<CafeTable> keepTableForGuest(int tableId, int queueEntryId) =>
      _patchTableAction(tableId, 'keep', data: {'queue_entry_id': queueEntryId});

  /// "Change table": moves the guests of a held or occupied table (with its joined tables) to [tableIds];
  /// no message goes to the guest. Answers the group's tables after the move.
  Future<List<CafeTable>> moveTableGuests(int tableId, List<int> tableIds) async {
    final res = await _dio.patch('/tables/$tableId/move', data: {'table_ids': tableIds});
    return [
      for (final t in ((res.data as Map<String, dynamic>)['data'] as List).cast<Map<String, dynamic>>()) CafeTable.fromJson(t),
    ];
  }

  Future<CafeTable> _patchTableAction(int id, String action, {Map<String, dynamic>? data}) async {
    final res = await _dio.patch('/tables/$id/$action', data: data);
    return CafeTable.fromJson(res.data as Map<String, dynamic>);
  }

  // ── QR Code ─────────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>> getQrCode() async {
    final res = await _dio.get('/qr-code');
    return res.data as Map<String, dynamic>;
  }

  // ── Settings ─────────────────────────────────────────────────────────────────

  Future<CafeSettings> getSettings() async {
    final res = await _dio.get('/settings');
    return CafeSettings.fromJson(res.data as Map<String, dynamic>);
  }

  Future<CafeSettings> updateSettings(Map<String, dynamic> data) async {
    final res = await _dio.patch('/settings', data: data);
    return CafeSettings.fromJson(res.data as Map<String, dynamic>);
  }
}
