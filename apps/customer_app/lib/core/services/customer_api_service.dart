import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/customer_models.dart';

part 'customer_api_catalog_ext.dart';
part 'customer_api_orders_ext.dart';

class CustomerApiException implements Exception {
  final String message;
  final int? statusCode;

  CustomerApiException(this.message, [this.statusCode]);

  @override
  String toString() => 'CustomerApiException($statusCode): $message';
}

/// REST client for `rideon-api`, `payg`, and `ai-service` behind Nginx (`:8088`).
class CustomerApiService {
  static final CustomerApiService _instance = CustomerApiService._();
  factory CustomerApiService() => _instance;
  CustomerApiService._();

  /// Test-only switch preserving deterministic offline widget test behavior.
  static bool enableLocalFallback = false;

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const List<String> _fallbackUrls = [
    'https://rideon.my.id',
    'http://10.0.2.2:8088',
    'http://127.0.0.1:8088',
    'http://localhost:8088',
  ];

  static const String _kToken = 'customer_jwt_token';
  static const String _kUserId = 'customer_user_id';
  static const String _kUserName = 'customer_user_name';
  static const String _kUserEmail = 'customer_user_email';
  static const String _kUserPhone = 'customer_user_phone';
  static const String _kAvatarUrl = 'customer_avatar_url';
  static const String _kHasPassword = 'customer_has_password';
  static const String _kGuestFavoritesKey = 'customer_guest_favorites_json';
  static const String _kCacheMenusKey = 'customer_cache_menus_v1';
  static const String _kCacheStoresKey = 'customer_cache_stores_v1';
  static const String _kCachePromosKey = 'customer_cache_promos_v1';
  static const String _kCacheTourismKey = 'customer_cache_tourism_v1';
  static const String _kCacheFavoritesKey = 'customer_cache_favorites_v1';
  static const Duration _timeout = Duration(seconds: 10);
  static const Duration _localFallbackTimeout = Duration(seconds: 2);

  static final ValueNotifier<int> favoriteChangeNotifier =
      ValueNotifier<int>(0);
  static final ValueNotifier<int> unauthorizedSessionNotifier =
      ValueNotifier<int>(0);

  final http.Client _sharedClient = http.Client();
  http.Client? clientOverride;
  String? _resolvedBaseUrl;
  String? _token;
  String? _userId;
  String? _userName;
  String? _userEmail;
  String? _userPhone;
  String? _avatarUrl;
  bool _hasPassword = true;
  bool _isSyncingGuestFavorites = false;

  // In-memory Stale-While-Revalidate catalog caches & in-flight deduplication
  List<PublicMenuItem>? _cachedMenus;
  List<PublicStore>? _cachedStores;
  final Map<String, PublicStore> _cachedStoreDetails = {};
  List<PromotionItem>? _cachedPromotions;
  List<TourismDestination>? _cachedTourism;
  List<UserFavorite>? _cachedFavorites;

  Future<List<PublicMenuItem>>? _inflightAllMenus;
  Future<List<PublicStore>>? _inflightStores;
  Future<List<PromotionItem>>? _inflightPromotions;
  Future<List<TourismDestination>>? _inflightTourism;
  Future<List<UserFavorite>>? _inflightFavorites;

  List<PublicMenuItem>? get cachedPublicMenus => _cachedMenus;
  List<PublicStore>? get cachedStores => _cachedStores;
  PublicStore? getCachedStoreDetail(String id) => _cachedStoreDetails[id];
  List<PromotionItem>? get cachedPromotions => _cachedPromotions;
  List<TourismDestination>? get cachedTourismDestinations => _cachedTourism;
  List<UserFavorite>? get cachedFavorites => _cachedFavorites;

  bool get hasSession => (_token ?? '').isNotEmpty;
  String? get cachedUserId => _userId;
  String? get cachedUserName => _userName;
  String? get cachedUserEmail => _userEmail;
  String? get cachedUserPhone => _userPhone;
  String? get cachedAvatarUrl => _avatarUrl;
  bool get cachedHasPassword => _hasPassword;

  List<String> get _baseCandidates {
    if (_envBaseUrl.isNotEmpty) {
      return [_envBaseUrl];
    }
    final list = <String>[];
    if (_resolvedBaseUrl != null && !list.contains(_resolvedBaseUrl)) {
      list.add(_resolvedBaseUrl!);
    }
    for (final url in _fallbackUrls) {
      if (!list.contains(url)) list.add(url);
    }
    return list;
  }

  String resolveUrl(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('assets/') ||
        trimmed.startsWith('data:image')) {
      return trimmed;
    }
    final base = _envBaseUrl.isNotEmpty
        ? _envBaseUrl
        : (_resolvedBaseUrl ?? _fallbackUrls.first);
    return trimmed.startsWith('/') ? '$base$trimmed' : '$base/$trimmed';
  }

  /// Resets in-memory state and optionally injects a mock `http.Client` for tests.
  void resetForTest({http.Client? client}) {
    clientOverride = client;
    _resolvedBaseUrl = 'http://127.0.0.1:8088';
    _token = null;
    _userId = null;
    _userName = null;
    _userEmail = null;
    _userPhone = null;
    _avatarUrl = null;
    _hasPassword = true;
    _cachedMenus = null;
    _cachedStores = null;
    _cachedStoreDetails.clear();
    _cachedPromotions = null;
    _cachedTourism = null;
    _cachedFavorites = null;
    _inflightAllMenus = null;
    _inflightStores = null;
    _inflightPromotions = null;
    _inflightTourism = null;
    _inflightFavorites = null;
  }

  Future<void> restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _token = prefs.getString(_kToken);
      _userId = prefs.getString(_kUserId);
      _userName = prefs.getString(_kUserName);
      _userEmail = prefs.getString(_kUserEmail);
      _userPhone = prefs.getString(_kUserPhone);
      _avatarUrl = prefs.getString(_kAvatarUrl);
      _hasPassword = prefs.getBool(_kHasPassword) ?? true;
    } catch (_) {}
  }

  Future<String?> getToken() async {
    if (_token != null) return _token;
    await restoreSession();
    return _token;
  }

  Future<void> _persistSession({
    String? token,
    required CustomerUser user,
  }) async {
    if (token != null && token.isNotEmpty) {
      _token = token;
    }
    _userId = user.id;
    _userName = user.name;
    _userEmail = user.email;
    _userPhone = user.phone;
    _avatarUrl = user.avatarUrl;
    _hasPassword = user.hasPassword;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (token != null && token.isNotEmpty) {
        await prefs.setString(_kToken, token);
      }
      await prefs.setString(_kUserId, user.id);
      await prefs.setString(_kUserName, user.name);
      await prefs.setString(_kUserEmail, user.email);
      await prefs.setString(_kUserPhone, user.phone);
      await prefs.setString(_kAvatarUrl, user.avatarUrl);
      await prefs.setBool(_kHasPassword, user.hasPassword);
    } catch (_) {}
  }

  Future<void> logout() async {
    _token = null;
    _userId = null;
    _userName = null;
    _userEmail = null;
    _userPhone = null;
    _avatarUrl = null;
    _hasPassword = true;
    _cachedFavorites = null;
    _inflightFavorites = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in const [
        _kToken,
        _kUserId,
        _kUserName,
        _kUserEmail,
        _kUserPhone,
        _kAvatarUrl,
        _kHasPassword,
        _kCacheFavoritesKey,
      ]) {
        await prefs.remove(k);
      }
    } catch (_) {}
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
    dynamic decoded;
    try {
      decoded =
          res.body.isNotEmpty ? jsonDecode(res.body) : <String, dynamic>{};
    } catch (_) {
      throw CustomerApiException('HTTP ${res.statusCode}', res.statusCode);
    }
    final map = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{'data': decoded};
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final msg = (map['error'] ?? map['message'] ?? 'HTTP ${res.statusCode}')
          .toString();
      throw CustomerApiException(msg, res.statusCode);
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

    Object? lastErr;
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
        _resolvedBaseUrl = base;
        return _decodeJson(res);
      } on CustomerApiException catch (e) {
        if (e.statusCode == 401 &&
            hasSession &&
            path != '/v1/auth/login' &&
            path != '/v1/auth/verify-password' &&
            path != '/v1/auth/password') {
          await logout();
          unauthorizedSessionNotifier.value++;
        }
        rethrow;
      } catch (e) {
        lastErr = e;
        debugPrint('[CustomerApiService] $method $uri failed: $e');
      }
    }
    throw CustomerApiException('Server tidak dapat dijangkau ($lastErr)');
  }

  Future<({String token, CustomerUser user})> login(
    String identifier,
    String password,
  ) async {
    final data = await _requestJson(
      'POST',
      '/v1/auth/login',
      body: {'identifier': identifier, 'password': password, 'role': 'CUSTOMER'},
    );
    final token = (data['token'] ?? '').toString();
    final user = CustomerUser.fromJson(
      data['user'] as Map<String, dynamic>? ?? {},
    );
    await _persistSession(token: token, user: user);
    unawaited(syncGuestFavoritesToServer());
    return (token: token, user: user);
  }

  Future<({String token, CustomerUser user})> registerCustomer({
    required String name,
    required String phone,
    required String password,
    String? email,
  }) async {
    final body = <String, dynamic>{
      'role': 'CUSTOMER',
      'name': name,
      'phone': phone,
      'password': password,
    };
    if (email != null && email.trim().isNotEmpty) {
      body['email'] = email.trim().toLowerCase();
    }
    final data = await _requestJson('POST', '/v1/auth/register', body: body);
    final token = (data['token'] ?? '').toString();
    final user = CustomerUser.fromJson(
      data['user'] as Map<String, dynamic>? ?? {},
    );
    await _persistSession(token: token, user: user);
    unawaited(syncGuestFavoritesToServer());
    return (token: token, user: user);
  }

  Future<({String token, CustomerUser user})> loginWithGoogle({
    required String email,
    String? googleUid,
    String? idToken,
    String? name,
    String? avatarUrl,
  }) async {
    final body = <String, dynamic>{
      'email': email,
      'role': 'CUSTOMER',
    };
    if (googleUid != null && googleUid.isNotEmpty) {
      body['google_uid'] = googleUid;
    }
    if (idToken != null && idToken.isNotEmpty) {
      body['id_token'] = idToken;
    }
    if (name != null && name.isNotEmpty) body['name'] = name;
    if (avatarUrl != null && avatarUrl.isNotEmpty) {
      body['avatar_url'] = avatarUrl;
    }

    final data = await _requestJson('POST', '/v1/auth/google', body: body);
    final token = (data['token'] ?? '').toString();
    final user = CustomerUser.fromJson(
      data['user'] as Map<String, dynamic>? ?? {},
    );
    await _persistSession(token: token, user: user);
    unawaited(syncGuestFavoritesToServer());
    return (token: token, user: user);
  }

  Future<CustomerUser> getMe() async {
    final data = await _requestJson('GET', '/v1/auth/me');
    final user = CustomerUser.fromJson(
      data['user'] as Map<String, dynamic>? ?? {},
    );
    await _persistSession(user: user);
    return user;
  }

  Future<CustomerUser> updateProfile({
    String? name,
    String? phone,
    String? email,
    String? avatarUrl,
    String? currentPassword,
  }) async {
    final body = <String, dynamic>{};
    if (name != null && name.trim().isNotEmpty) body['name'] = name.trim();
    if (phone != null && phone.trim().isNotEmpty) body['phone'] = phone.trim();
    if (email != null && email.trim().isNotEmpty) body['email'] = email.trim();
    if (avatarUrl != null && avatarUrl.trim().isNotEmpty) {
      body['avatar_url'] = avatarUrl.trim();
    }
    if (currentPassword != null && currentPassword.isNotEmpty) {
      body['current_password'] = currentPassword;
    }
    final data = await _requestJson('PATCH', '/v1/auth/me', body: body);
    final user = CustomerUser.fromJson(
      data['user'] as Map<String, dynamic>? ?? {},
    );
    await _persistSession(user: user);
    return user;
  }

  Future<bool> verifyPassword(String password) async {
    final data = await _requestJson(
      'POST',
      '/v1/auth/verify-password',
      body: {'password': password},
    );
    return data['verified'] == true;
  }

  Future<bool> updateFcmToken(String fcmToken) async {
    final trimmed = fcmToken.trim();
    if (!hasSession || trimmed.isEmpty) return false;
    try {
      await _requestJson('PATCH', '/v1/auth/me', body: {'fcm_token': trimmed});
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) =>
      updatePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );

  Future<void> updatePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _requestJson(
      'PATCH',
      '/v1/auth/password',
      body: {
        'current_password': currentPassword,
        'new_password': newPassword,
      },
    );
    _hasPassword = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kHasPassword, true);
    } catch (_) {}
  }

  Future<List<SavedAddress>> getAddresses() => getSavedAddresses();

  Future<List<SavedAddress>> getSavedAddresses() async {
    final data = await _requestJson('GET', '/v1/auth/addresses');
    final list = data['addresses'] as List? ?? const [];
    return list
        .whereType<Map>()
        .map((e) => SavedAddress.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<SavedAddress> saveAddress({
    required String label,
    required String address,
    String note = '',
    double lat = 0,
    double lng = 0,
    bool isDefault = false,
  }) async {
    final data = await _requestJson(
      'POST',
      '/v1/auth/addresses',
      body: {
        'label': label.trim(),
        'address': address.trim(),
        'note': note.trim(),
        'lat': lat,
        'lng': lng,
        'is_primary': isDefault,
        'is_default': isDefault,
      },
    );
    final map = data['address'] is Map
        ? Map<String, dynamic>.from(data['address'] as Map)
        : data;
    return SavedAddress.fromJson(map);
  }

  Future<void> deleteAddress(String id) async {
    await _requestJson('DELETE', '/v1/auth/addresses/$id');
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
    String channel = 'WHATSAPP',
    required String code,
    required String newPassword,
    String role = 'CUSTOMER',
  }) async {
    final data = await _requestJson(
      'POST',
      '/v1/auth/reset-password',
      body: {
        'target': target,
        'channel': channel,
        'code': code,
        'new_password': newPassword,
        'role': role,
      },
    );
    return data['success'] == true || data['reset'] == true;
  }

  Future<String> uploadFile(
    String filePath, {
    String category = 'profil',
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
        req.files.add(await http.MultipartFile.fromPath('file', filePath));
        final streamed = clientOverride != null
            ? await clientOverride!.send(req).timeout(const Duration(seconds: 25))
            : await req.send().timeout(const Duration(seconds: 25));
        final res = await http.Response.fromStream(streamed);
        final data = _decodeJson(res);
        _resolvedBaseUrl = base;
        return (data['url'] ?? data['full_url'] ?? '').toString();
      } on CustomerApiException {
        rethrow;
      } catch (e) {
        lastErr = e;
      }
    }
    throw CustomerApiException('Gagal mengunggah berkas ($lastErr)');
  }

  /// Fetches the latest app version configuration from `/v1/app-version`.
  Future<Map<String, dynamic>> getAppVersion({
    String app = 'customer',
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
