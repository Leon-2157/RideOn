import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/driver_model.dart';
import '../models/order_model.dart';
import '../models/wallet_model.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  ApiException(this.message, [this.statusCode]);

  bool get isForbidden => statusCode == 403;
  bool get isConflict => statusCode == 409;

  @override
  String toString() =>
      'ApiException($statusCode): $message';
}

/// REST client for `rideon-api`, `payg`, and `ai-service` behind Nginx (`:8088`).
class DriverApiService {
  static final DriverApiService _instance = DriverApiService._();
  factory DriverApiService() => _instance;
  DriverApiService._();

  /// Test-only switch allowing legacy UI widget tests without network to proceed.
  static bool enableLocalFallback = false;

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const List<String> _fallbackUrls = [
    'https://rideon.my.id',
    'http://10.0.2.2:8088',
    'http://127.0.0.1:8088',
    'http://localhost:8088',
  ];

  static const String _kToken = 'driver_jwt_token';
  static const String _kUserId = 'driver_user_id';
  static const String _kDriverId = 'driver_profile_id';
  static const String _kUserName = 'driver_user_name';
  static const String _kUserStatus = 'driver_user_status';
  static const String _kAvatarUrl = 'driver_avatar_url';
  static const String _kVehicleType = 'driver_vehicle_type';
  static const String _kVehiclePlate = 'driver_vehicle_plate';
  static const String _kBaseUrl = 'driver_api_base_url';
  static const String _kRejectedOrderIds = 'driver_rejected_order_ids';
  static const Duration _timeout = Duration(seconds: 10);
  static const Duration _localFallbackTimeout = Duration(seconds: 2);

  final http.Client _sharedClient = http.Client();
  http.Client? clientOverride;
  final ValueNotifier<int> profileRevision = ValueNotifier<int>(0);
  String? _resolvedBaseUrl;
  String? _token;
  String? _userId;
  String? _driverId;
  String? _userName;
  String? _userStatus;
  String? _avatarUrl;
  String? _vehicleType;
  String? _vehiclePlate;
  List<String> _rejectedOrderIds = [];

  bool get hasSession => (_token ?? '').isNotEmpty;
  String? get cachedUserId => _userId;
  String? get cachedDriverId => _driverId;
  String? get cachedUserName => _userName;
  String? get cachedUserStatus => _userStatus;
  String? get cachedAvatarUrl => _avatarUrl;
  String? get cachedVehicleType => _vehicleType;
  String? get cachedVehiclePlate => _vehiclePlate;
  Set<String> get cachedRejectedOrderIds => _rejectedOrderIds.toSet();

  List<String> get _baseCandidates {
    final list = <String>[];
    if (_envBaseUrl.isNotEmpty) list.add(_envBaseUrl);
    if (_resolvedBaseUrl != null && !list.contains(_resolvedBaseUrl)) {
      list.add(_resolvedBaseUrl!);
    }
    for (final url in _fallbackUrls) {
      if (!list.contains(url)) list.add(url);
    }
    return list;
  }

  String resolveUrl(String path) {
    if (path.isEmpty || path.startsWith('http')) return path;
    final base = _resolvedBaseUrl ??
        (_envBaseUrl.isNotEmpty ? _envBaseUrl : _fallbackUrls.first);
    return path.startsWith('/') ? '$base$path' : '$base/$path';
  }

  /// Clears in-memory and mock-override state for isolated unit/widget tests.
  void resetForTest({http.Client? client}) {
    clientOverride = client;
    _resolvedBaseUrl = 'http://127.0.0.1:8088';
    _token = null;
    _userId = null;
    _driverId = null;
    _userName = null;
    _userStatus = null;
    _avatarUrl = null;
    _vehicleType = null;
    _vehiclePlate = null;
    _rejectedOrderIds = [];
    profileRevision.value++;
  }

  void _evictImageFromCache(String? rawUrl) {
    final raw = rawUrl?.trim() ?? '';
    if (raw.isEmpty) return;
    final resolved = resolveUrl(raw);
    if (!resolved.startsWith('http://') && !resolved.startsWith('https://')) {
      return;
    }
    try {
      PaintingBinding.instance.imageCache.evict(NetworkImage(resolved));
    } catch (_) {
      // Safe no-op when Flutter binding is not initialized in pure Dart unit tests.
    }
  }

  Future<void> _saveResolvedBaseUrl(String base) async {
    _resolvedBaseUrl = base;
    if (clientOverride != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kBaseUrl, base);
    } catch (_) {}
  }

  /// Hydrates cached JWT and profile fields from SharedPreferences.
  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_kToken);
    _userId = prefs.getString(_kUserId);
    _driverId = prefs.getString(_kDriverId);
    _userName = prefs.getString(_kUserName);
    _userStatus = prefs.getString(_kUserStatus);
    _avatarUrl = prefs.getString(_kAvatarUrl);
    final savedBase = prefs.getString(_kBaseUrl);
    if (savedBase != null && savedBase.isNotEmpty) {
      _resolvedBaseUrl = savedBase;
    }
    _vehicleType = prefs.getString(_kVehicleType);
    _vehiclePlate = prefs.getString(_kVehiclePlate);
    _rejectedOrderIds =
        List<String>.from(prefs.getStringList(_kRejectedOrderIds) ?? const []);
    profileRevision.value++;
  }

  Future<bool> hasSavedSession() async {
    if (hasSession) return true;
    try {
      await restoreSession();
    } catch (_) {}
    return hasSession;
  }

  Future<String?> getSavedAvatarUrl() async {
    if (_avatarUrl != null) return _avatarUrl;
    try {
      await restoreSession();
    } catch (_) {}
    return _avatarUrl;
  }

  Future<String?> getToken() async {
    if (_token != null) return _token;
    await restoreSession();
    return _token;
  }

  Future<String?> getSavedUserId() async {
    if (_userId != null) return _userId;
    await restoreSession();
    return _userId;
  }

  Future<String?> getSavedDriverId() async {
    if (_driverId != null) return _driverId;
    await restoreSession();
    return _driverId;
  }

  Future<String?> getSavedDriverStatus() async {
    if (_userStatus != null) return _userStatus;
    await restoreSession();
    return _userStatus;
  }

  Future<String?> getSavedDriverName() async {
    if (_userName != null) return _userName;
    await restoreSession();
    return _userName;
  }

  Future<String?> getSavedVehicleType() async {
    if (_vehicleType != null) return _vehicleType;
    await restoreSession();
    return _vehicleType;
  }

  Future<void> _persistSession({
    String? token,
    required DriverModel user,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (token != null && token.isNotEmpty) {
      _token = token;
      await prefs.setString(_kToken, token);
    }
    final previousAvatar = _avatarUrl;
    _userId = user.id;
    _userName = user.name;
    _userStatus = user.status;
    _avatarUrl = user.avatarUrl.trim();
    await prefs.setString(_kUserId, user.id);
    await prefs.setString(_kUserName, user.name);
    await prefs.setString(_kUserStatus, user.status);
    if (_avatarUrl != null && _avatarUrl!.isNotEmpty) {
      await prefs.setString(_kAvatarUrl, _avatarUrl!);
    } else {
      await prefs.remove(_kAvatarUrl);
    }
    if (previousAvatar != _avatarUrl) {
      _evictImageFromCache(previousAvatar);
      _evictImageFromCache(_avatarUrl);
    }

    final d = user.driver;
    if (d != null && d.id.isNotEmpty) {
      _driverId = d.id;
      _vehicleType = d.vehicleType;
      _vehiclePlate = d.vehiclePlate;
      await prefs.setString(_kDriverId, d.id);
      await prefs.setString(_kVehicleType, d.vehicleType);
      if (d.vehiclePlate.isNotEmpty) {
        await prefs.setString(_kVehiclePlate, d.vehiclePlate);
      }
    }
    profileRevision.value++;
  }

  Future<void> markOrderRejected(String orderId) async {
    if (orderId.isEmpty) return;
    if (!_rejectedOrderIds.contains(orderId)) {
      _rejectedOrderIds.add(orderId);
      if (_rejectedOrderIds.length > 100) {
        _rejectedOrderIds =
            _rejectedOrderIds.sublist(_rejectedOrderIds.length - 100);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kRejectedOrderIds, _rejectedOrderIds);
    }
  }

  Future<void> clearRejectedOrders() async {
    if (_rejectedOrderIds.isEmpty) return;
    _rejectedOrderIds = [];
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kRejectedOrderIds);
    } catch (_) {}
  }

  Future<void> logout() async {
    _evictImageFromCache(_avatarUrl);
    _token = null;
    _userId = null;
    _driverId = null;
    _userName = null;
    _userStatus = null;
    _avatarUrl = null;
    _vehicleType = null;
    _vehiclePlate = null;
    _rejectedOrderIds = [];
    final prefs = await SharedPreferences.getInstance();
    for (final k in const [
      _kToken,
      _kUserId,
      _kDriverId,
      _kUserName,
      _kUserStatus,
      _kAvatarUrl,
      _kVehicleType,
      _kVehiclePlate,
      _kBaseUrl,
      _kRejectedOrderIds,
    ]) {
      await prefs.remove(k);
    }
    profileRevision.value++;
  }

  Future<Map<String, String>> _headers() async {
    final t = await getToken();
    final h = <String, String>{'Content-Type': 'application/json'};
    if (t != null && t.isNotEmpty) {
      h['Authorization'] = 'Bearer $t';
    }
    return h;
  }

  Map<String, dynamic> _decodeJson(http.Response res) {
    final decoded =
        res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
    final map = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{'data': decoded};
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final msg = (map['error'] ?? map['message'] ?? 'HTTP ${res.statusCode}')
          .toString();
      throw ApiException(msg, res.statusCode);
    }
    return map;
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final headers = await _headers();
    final encoded = body != null ? jsonEncode(body) : null;
    final candidates =
        clientOverride != null ? [_baseCandidates.first] : _baseCandidates;

    Object? lastNetworkError;
    for (final base in candidates) {
      final uri = Uri.parse('$base$path');
      final isLocalCandidate = clientOverride == null &&
          (base.contains('10.0.2.2') ||
              base.contains('127.0.0.1') ||
              base.contains('localhost'));
      final reqTimeout = isLocalCandidate ? _localFallbackTimeout : _timeout;
      try {
        final client = clientOverride ?? _sharedClient;
        late final http.Response res;
        switch (method) {
          case 'GET':
            res = await client.get(uri, headers: headers).timeout(reqTimeout);
            break;
          case 'POST':
            res = await client
                .post(uri, headers: headers, body: encoded)
                .timeout(reqTimeout);
            break;
          case 'PATCH':
            res = await client
                .patch(uri, headers: headers, body: encoded)
                .timeout(reqTimeout);
            break;
          case 'PUT':
            res = await client
                .put(uri, headers: headers, body: encoded)
                .timeout(reqTimeout);
            break;
          case 'DELETE':
            res =
                await client.delete(uri, headers: headers).timeout(reqTimeout);
            break;
          default:
            throw ArgumentError('Unsupported HTTP method: $method');
        }
        await _saveResolvedBaseUrl(base);
        if (res.statusCode == 401 &&
            !path.startsWith('/v1/auth/login') &&
            !path.startsWith('/v1/auth/register') &&
            !path.startsWith('/v1/auth/password') &&
            !path.startsWith('/v1/auth/verify-password')) {
          await logout();
        }
        return _decodeJson(res);
      } on ApiException {
        rethrow;
      } catch (e) {
        lastNetworkError = e;
        debugPrint('[DriverApiService] $method $uri failed: $e');
      }
    }
    throw ApiException('Server tidak dapat dijangkau ($lastNetworkError)');
  }

  // --- Auth & Registration ---

  Future<({String token, DriverModel user})> login(
    String identifier,
    String password,
  ) async {
    final data = await _requestJson(
      'POST',
      '/v1/auth/login',
      body: {'identifier': identifier, 'password': password, 'role': 'DRIVER'},
    );
    final token = (data['token'] ?? '').toString();
    final userMap = data['user'] as Map<String, dynamic>? ?? {};
    final user = DriverModel.fromJson(userMap);
    await _persistSession(token: token, user: user);
    return (token: token, user: user);
  }

  Future<({String token, DriverModel user})> loginWithGoogle({
    required String email,
    required String googleUid,
    String? idToken,
    String? name,
    String? avatarUrl,
  }) async {
    final data = await _requestJson(
      'POST',
      '/v1/auth/google',
      body: {
        'email': email,
        'google_uid': googleUid,
        if (idToken != null && idToken.isNotEmpty) 'id_token': idToken,
        if (name != null && name.isNotEmpty) 'name': name,
        if (avatarUrl != null && avatarUrl.isNotEmpty) 'avatar_url': avatarUrl,
        'role': 'DRIVER',
      },
    );
    final token = (data['token'] ?? '').toString();
    final userMap = data['user'] as Map<String, dynamic>? ?? {};
    final user = DriverModel.fromJson(userMap);
    await _persistSession(token: token, user: user);
    return (token: token, user: user);
  }

  Future<DriverModel> getMe() async {
    final data = await _requestJson('GET', '/v1/auth/me');
    final user = DriverModel.fromJson(data['user'] as Map<String, dynamic>);
    await _persistSession(user: user);
    return user;
  }

  Future<DriverModel> updateProfile({
    String? name,
    String? avatarUrl,
  }) async {
    final body = <String, dynamic>{};
    if (name != null && name.trim().isNotEmpty) body['name'] = name.trim();
    if (avatarUrl != null && avatarUrl.trim().isNotEmpty) {
      body['avatar_url'] = avatarUrl.trim();
    }
    if (body.isEmpty) {
      throw ArgumentError('Minimal satu field profil harus diisi.');
    }
    final data = await _requestJson('PATCH', '/v1/auth/me', body: body);
    final rawUser = data['user'];
    if (rawUser is! Map<String, dynamic>) {
      throw ApiException('Respons pembaruan profil tidak valid.');
    }
    final user = DriverModel.fromJson(rawUser);
    await _persistSession(user: user);
    _evictImageFromCache(user.avatarUrl);
    return user;
  }

  Future<bool> updateFcmToken(String fcmToken) async {
    if (!hasSession || fcmToken.trim().isEmpty) return false;
    await _requestJson(
      'PATCH',
      '/v1/auth/me',
      body: {'fcm_token': fcmToken.trim()},
    );
    return true;
  }

  Future<Map<String, dynamic>> getOrderMessagesRaw(String orderId) async {
    return _requestJson('GET', '/v1/orders/$orderId/messages');
  }

  Future<void> sendCallRing(
    String orderId, {
    String action = 'RING',
    String? targetRole,
  }) async {
    if (!hasSession || orderId.isEmpty) return;
    try {
      await _requestJson(
        'POST',
        '/v1/orders/$orderId/call-ring',
        body: {
          'action': action,
          if (targetRole != null && targetRole.isNotEmpty)
            'target_role': targetRole,
        },
      );
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> getOrderMessages(String orderId) async {
    final data = await _requestJson('GET', '/v1/orders/$orderId/messages');
    final list = (data['messages'] as List<dynamic>?) ?? const [];
    return list.whereType<Map<String, dynamic>>().toList();
  }

  Future<Map<String, dynamic>> sendOrderMessage(
    String orderId,
    String message,
  ) async {
    final data = await _requestJson(
      'POST',
      '/v1/orders/$orderId/messages',
      body: {'message': message, 'sender_role': 'DRIVER'},
    );
    return (data['message'] as Map<String, dynamic>?) ?? data;
  }

  Future<Map<String, dynamic>> sendOtp({
    required String target,
    String channel = 'WHATSAPP',
    String purpose = 'REGISTER',
  }) {
    return _requestJson(
      'POST',
      '/v1/auth/otp/send',
      body: {'target': target, 'channel': channel, 'purpose': purpose},
    );
  }

  Future<bool> verifyOtp({
    required String target,
    String channel = 'WHATSAPP',
    required String code,
  }) async {
    final data = await _requestJson(
      'POST',
      '/v1/auth/otp/verify',
      body: {'target': target, 'channel': channel, 'code': code},
    );
    return data['verified'] == true || data['success'] == true;
  }

  Future<bool> resetPassword({
    required String target,
    required String code,
    required String newPassword,
    String? channel,
  }) async {
    final resolvedChannel = (channel != null && channel.isNotEmpty)
        ? channel
        : (target.contains('@') ? 'EMAIL' : 'WHATSAPP');
    final data = await _requestJson(
      'POST',
      '/v1/auth/reset-password',
      body: {
        'target': target.trim(),
        'channel': resolvedChannel,
        'code': code.trim(),
        'new_password': newPassword,
      },
    );
    return data['success'] == true || data['reset'] == true;
  }

  String _resolveUploadFilename(String filePath, String? filename) {
    final candidate = (filename != null && filename.trim().isNotEmpty)
        ? filename.trim()
        : filePath.split(RegExp(r'[/\\]')).last.trim();
    final lower = candidate.toLowerCase();
    const allowed = ['.jpg', '.jpeg', '.png', '.webp', '.pdf'];
    for (final ext in allowed) {
      if (lower.endsWith(ext) && candidate.length > ext.length) {
        return candidate;
      }
    }
    return 'profile_${DateTime.now().millisecondsSinceEpoch}.jpg';
  }

  Future<String> uploadDocument(
    String filePath, {
    String category = 'driver_doc',
    Uint8List? bytes,
    String? filename,
  }) async {
    final token = await getToken();
    final candidates =
        clientOverride != null ? [_baseCandidates.first] : _baseCandidates;

    Object? lastErr;
    for (final base in candidates) {
      final uri = Uri.parse('$base/v1/upload');
      try {
        final req = http.MultipartRequest('POST', uri);
        req.fields['category'] = category;
        if (token != null && token.isNotEmpty) {
          req.headers['Authorization'] = 'Bearer $token';
        }
        if (bytes != null) {
          req.files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename: _resolveUploadFilename(filePath, filename),
            ),
          );
        } else {
          req.files.add(await http.MultipartFile.fromPath('file', filePath));
        }
        final streamed = clientOverride != null
            ? await clientOverride!.send(req).timeout(const Duration(seconds: 25))
            : await req.send().timeout(const Duration(seconds: 25));
        final res = await http.Response.fromStream(streamed);
        final data = _decodeJson(res);
        await _saveResolvedBaseUrl(base);
        final uploadedUrl =
            (data['url'] ?? data['full_url'] ?? '').toString().trim();
        if (uploadedUrl.isEmpty) {
          throw ApiException(
            'Server tidak mengembalikan URL file yang diunggah.',
          );
        }
        return uploadedUrl;
      } on ApiException {
        rethrow;
      } catch (e) {
        lastErr = e;
      }
    }
    throw ApiException('Gagal upload file ($lastErr)');
  }

  Future<Map<String, dynamic>> registerDriver({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String vehicleType,
    required String vehicleBrand,
    required String vehiclePlate,
    String? ktpNumber,
    String? simNumber,
    String? ktpPhotoUrl,
    String? simPhotoUrl,
    String? stnkPhotoUrl,
  }) async {
    final body = <String, dynamic>{
      'role': 'DRIVER',
      'name': name,
      'email': email,
      'phone': phone,
      'password': password,
      'vehicle_type': vehicleType,
      'vehicle_brand': vehicleBrand,
      'vehicle_plate': vehiclePlate,
    };
    if (ktpNumber != null && ktpNumber.isNotEmpty) body['ktp_number'] = ktpNumber;
    if (simNumber != null && simNumber.isNotEmpty) body['sim_number'] = simNumber;
    if (ktpPhotoUrl != null && ktpPhotoUrl.isNotEmpty) {
      body['ktp_photo_url'] = ktpPhotoUrl;
    }
    if (simPhotoUrl != null && simPhotoUrl.isNotEmpty) {
      body['sim_photo_url'] = simPhotoUrl;
    }
    if (stnkPhotoUrl != null && stnkPhotoUrl.isNotEmpty) {
      body['stnk_photo_url'] = stnkPhotoUrl;
    }

    final data = await _requestJson('POST', '/v1/auth/register', body: body);
    if (data['user'] is Map<String, dynamic>) {
      await _persistSession(
        token: data['token']?.toString(),
        user: DriverModel.fromJson(data['user'] as Map<String, dynamic>),
      );
    }
    return data;
  }

  // --- Driver Status & Radar ---

  Future<DriverInfo> updateDriverStatus(
    String driverId, {
    bool? isOnline,
    int? cashFloatAmount,
    double? lastLat,
    double? lastLng,
  }) async {
    final body = <String, dynamic>{};
    if (isOnline != null) body['is_online'] = isOnline;
    if (cashFloatAmount != null) body['cash_float_amount'] = cashFloatAmount;
    if (lastLat != null) body['last_lat'] = lastLat;
    if (lastLng != null) body['last_lng'] = lastLng;

    final data = await _requestJson(
      'PATCH',
      '/v1/drivers/$driverId/status',
      body: body,
    );
    final driverMap = data['driver'] as Map<String, dynamic>? ?? data;
    return DriverInfo.fromJson(driverMap);
  }

  Future<DriverInfo> setOnlineStatus(String driverId, bool isOnline) {
    return updateDriverStatus(driverId, isOnline: isOnline);
  }

  Future<DriverInfo> updateVehicleInfo({
    String? driverId,
    required String vehicleBrand,
    required String vehicleModel,
    required String vehiclePlate,
    required String vehicleColor,
    required String vehicleYear,
    String? vehiclePhotoUrl,
  }) async {
    final targetId = (driverId != null && driverId.trim().isNotEmpty)
        ? driverId.trim()
        : (_driverId?.isNotEmpty == true ? _driverId! : (_userId ?? ''));
    if (targetId.isEmpty) {
      throw ApiException('ID driver tidak ditemukan. Silakan login ulang.');
    }
    final data = await _requestJson(
      'PATCH',
      '/v1/drivers/$targetId/vehicle',
      body: {
        'vehicle_brand': vehicleBrand.trim(),
        'vehicle_model': vehicleModel.trim(),
        'vehicle_plate': vehiclePlate.trim().toUpperCase(),
        'vehicle_color': vehicleColor.trim(),
        'vehicle_year': vehicleYear.trim(),
        if (vehiclePhotoUrl != null && vehiclePhotoUrl.trim().isNotEmpty)
          'vehicle_photo_url': vehiclePhotoUrl.trim(),
      },
    );
    final driverMap = data['driver'] as Map<String, dynamic>? ?? data;
    final info = DriverInfo.fromJson(driverMap);
    _vehiclePlate = info.vehiclePlate;
    _vehicleType = info.vehicleType.isNotEmpty ? info.vehicleType : _vehicleType;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kVehiclePlate, info.vehiclePlate);
    } catch (_) {}
    profileRevision.value++;
    return info;
  }

  // --- Orders & Trips ---

  Future<List<OrderModel>> getOrders({
    String? status,
    String? driverId,
    bool available = false,
    String? vehicleType,
  }) async {
    final params = <String, String>{};
    if (status != null && status.isNotEmpty) params['status'] = status;
    if (driverId != null && driverId.isNotEmpty) params['driver_id'] = driverId;
    if (available) params['available'] = 'true';
    if (vehicleType != null && vehicleType.isNotEmpty) {
      params['vehicle_type'] = vehicleType;
    }

    final query = Uri(queryParameters: params).query;
    final path = query.isNotEmpty ? '/v1/orders?$query' : '/v1/orders';
    final data = await _requestJson('GET', path);
    final raw = data['orders'] as List? ?? [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(OrderModel.fromJson)
        .toList();
  }

  Future<({
    List<OrderModel> orders,
    bool hasActiveOrder,
    String? activeOrderId,
    bool isVerified,
    bool cashBlocked,
    int? walletBalance,
    int? negativeBalanceLimit,
  })> getAvailableOrdersDetailed({String? vehicleType}) async {
    final params = <String, String>{
      'status': 'SEARCHING_DRIVER',
      'available': 'true',
    };
    if (vehicleType != null && vehicleType.isNotEmpty) {
      params['vehicle_type'] = vehicleType;
    }
    final query = Uri(queryParameters: params).query;
    final data = await _requestJson('GET', '/v1/orders?$query');
    final raw = data['orders'] as List? ?? [];
    final orders = raw
        .whereType<Map<String, dynamic>>()
        .map(OrderModel.fromJson)
        .toList();
    return (
      orders: orders,
      hasActiveOrder: data['has_active_order'] == true,
      activeOrderId: data['active_order_id']?.toString(),
      isVerified: data['is_verified'] != false,
      cashBlocked: data['cash_blocked'] == true,
      walletBalance: (data['wallet_balance'] as num?)?.toInt(),
      negativeBalanceLimit: (data['negative_balance_limit'] as num?)?.toInt(),
    );
  }

  Future<List<OrderModel>> getAvailableOrders({String? vehicleType}) async {
    final res = await getAvailableOrdersDetailed(vehicleType: vehicleType);
    return res.orders;
  }

  Future<List<OrderModel>> getDriverHistoryOrders(
    String driverId, {
    String? status,
  }) {
    return getOrders(driverId: driverId, status: status);
  }

  Future<OrderModel> getOrder(String orderId) async {
    final data = await _requestJson('GET', '/v1/orders/$orderId');
    final map = data['order'] as Map<String, dynamic>? ?? data;
    return OrderModel.fromJson(map);
  }

  Future<Map<String, dynamic>> acceptOrder(String orderId) async {
    final driverId = await getSavedDriverId();
    final body = <String, dynamic>{};
    if (driverId != null && driverId.isNotEmpty) body['driver_id'] = driverId;
    return _requestJson('POST', '/v1/orders/$orderId/accept-driver', body: body);
  }

  Future<void> rejectOrder(String orderId) async {
    final driverId = await getSavedDriverId();
    final body = <String, dynamic>{};
    if (driverId != null && driverId.isNotEmpty) body['driver_id'] = driverId;
    await _requestJson('POST', '/v1/orders/$orderId/driver-reject', body: body);
  }

  Future<Map<String, dynamic>> updateOrderStatus(
    String orderId,
    String status,
  ) {
    return _requestJson(
      'POST',
      '/v1/orders/$orderId/status',
      body: {'status': status},
    );
  }

  Future<Map<String, dynamic>> submitFlexSendReceipt(
    String orderId, {
    required int talanganActualAmount,
    required int parkingFee,
    String? receiptPhotoUrl,
    String? parkingPhotoUrl,
  }) {
    final body = <String, dynamic>{
      'talangan_actual_amount': talanganActualAmount,
      'parking_fee': parkingFee,
    };
    if (receiptPhotoUrl != null && receiptPhotoUrl.isNotEmpty) {
      body['receipt_photo_url'] = receiptPhotoUrl;
    }
    if (parkingPhotoUrl != null && parkingPhotoUrl.isNotEmpty) {
      body['parking_photo_url'] = parkingPhotoUrl;
    }
    return _requestJson(
      'POST',
      '/v1/orders/$orderId/flexsend-receipt',
      body: body,
    );
  }

  Future<Map<String, dynamic>> completeOrder(String orderId) {
    return _requestJson('POST', '/v1/orders/$orderId/complete', body: {});
  }

  // --- Wallet, Withdrawals & Top-Up QRIS ---

  Future<({WalletModel wallet, List<WalletTransaction> transactions})>
      getWalletWithTransactions(String driverId) async {
    final data = await _requestJson('GET', '/v1/wallets/DRIVER/$driverId');
    final walletMap = data['wallet'] as Map<String, dynamic>? ?? {};
    final rawTx = (walletMap['transactions'] as List?) ??
        (data['transactions'] as List?) ??
        const [];
    return (
      wallet: WalletModel.fromJson(walletMap),
      transactions: rawTx
          .whereType<Map<String, dynamic>>()
          .map(WalletTransaction.fromJson)
          .toList(),
    );
  }

  Future<Map<String, dynamic>> requestWithdrawal({
    required String driverId,
    String? userId,
    required int amount,
    required String bankName,
    required String bankAccountNumber,
    required String bankAccountHolder,
  }) async {
    final uid = userId ?? await getSavedUserId() ?? '';
    final body = <String, dynamic>{
      'owner_type': 'DRIVER',
      'owner_id': driverId,
      'requester_user_id': uid,
      'amount': amount,
      'bank_name': bankName,
      'bank_account_number': bankAccountNumber,
      'bank_account_holder': bankAccountHolder,
    };
    return _requestJson('POST', '/v1/withdrawals', body: body);
  }

  Future<QrisTopUpResult> generateTopUpQris({
    required int baseAmount,
    String? userId,
    String channel = 'QRIS',
  }) async {
    final uid = userId ?? await getSavedUserId() ?? '';
    final data = await _requestJson(
      'POST',
      '/pay/qris/generate',
      body: {
        'purpose': 'DRIVER_TOPUP',
        'channel': channel,
        'user_id': uid,
        'base_amount': baseAmount,
        'amount': baseAmount,
      },
    );
    return QrisTopUpResult.fromJson(data);
  }

  Future<QrisTopUpResult> getQrisStatus(String referenceId) async {
    final data = await _requestJson('GET', '/pay/qris/$referenceId/status');
    return QrisTopUpResult.fromJson(data);
  }

  // --- Talangan Claims & Support ---

  Future<Map<String, dynamic>> submitTalanganClaim({
    required String orderId,
    required String driverId,
    required int claimedAmount,
    required String goodsPhotoUrl,
    required String receiptPhotoUrl,
  }) {
    return _requestJson(
      'POST',
      '/v1/talangan-claims',
      body: {
        'order_id': orderId,
        'driver_id': driverId,
        'claimed_amount': claimedAmount,
        'goods_photo_url': goodsPhotoUrl,
        'receipt_photo_url': receiptPhotoUrl,
      },
    );
  }

  Future<Map<String, dynamic>> submitTalanganDonation({
    required String claimId,
    required String orphanageName,
    required String donationPhotoUrl,
  }) {
    return _requestJson(
      'POST',
      '/v1/talangan-claims/$claimId/donate',
      body: {
        'orphanage_name': orphanageName,
        'donation_photo_url': donationPhotoUrl,
      },
    );
  }

  Future<Map<String, dynamic>> createSupportTicket({
    String? userId,
    String? orderId,
    String channel = 'IN_APP',
    required String subject,
    required String body,
  }) async {
    final uid = userId ?? await getSavedUserId();
    final payload = <String, dynamic>{
      'channel': channel,
      'subject': subject,
      'body': body,
    };
    if (uid != null && uid.isNotEmpty) payload['user_id'] = uid;
    if (orderId != null && orderId.isNotEmpty) payload['order_id'] = orderId;
    return _requestJson('POST', '/v1/support-tickets', body: payload);
  }

  // --- AI Service ---

  Future<String> aiChat({
    required String sessionId,
    required String message,
    String? systemPrompt,
    String? userId,
  }) async {
    final uid = userId ?? await getSavedUserId();
    final body = <String, dynamic>{
      'session_id': sessionId,
      'app_role': 'DRIVER',
      'message': message,
    };
    if (uid != null && uid.isNotEmpty) body['user_id'] = uid;
    if (systemPrompt != null && systemPrompt.isNotEmpty) {
      body['system_prompt'] = systemPrompt;
    }

    final data = await _requestJson('POST', '/ai/chat', body: body);
    return (data['reply'] ?? data['message'] ?? data['content'] ?? '')
        .toString();
  }

  Future<Map<String, dynamic>> getAppVersion({
    String app = 'driver',
    int? build,
    String? abi,
  }) async {
    final params = <String>['app=$app'];
    if (build != null && build > 0) params.add('build=$build');
    if (abi != null && abi.isNotEmpty) {
      params.add('abi=${Uri.encodeQueryComponent(abi)}');
    }
    return _requestJson('GET', '/v1/app-version?${params.join('&')}');
  }
}
