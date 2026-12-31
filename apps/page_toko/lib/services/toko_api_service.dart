import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/menu_model.dart';
import '../models/store_model.dart';
import '../models/store_order_model.dart';
import '../models/store_wallet_model.dart';

class TokoApiException implements Exception {
  final int statusCode;
  final String message;

  TokoApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class TokoApiService {
  static final TokoApiService _instance = TokoApiService._internal();
  factory TokoApiService() => _instance;
  TokoApiService._internal();

  /// Set true only inside legacy UI widget test setUp() blocks.
  static bool enableLocalFallback = false;

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: '');
  static final List<String> _fallbackBaseUrls = <String>[
    if (_envBaseUrl.isNotEmpty) _envBaseUrl,
    'https://rideon.my.id',
    'http://10.0.2.2:8088',
    'http://localhost:8088',
  ];

  static const _kToken = 'toko_jwt_token';
  static const _kUserId = 'toko_user_id';
  static const _kStoreId = 'toko_store_id';
  static const _kUserStatus = 'toko_user_status';
  static const _kStoreName = 'toko_store_name';
  static const _kOwnerName = 'toko_owner_name';
  static const _kEmail = 'toko_email';
  static const _kPhone = 'toko_phone';

  final http.Client _sharedClient = http.Client();
  http.Client? clientOverride;
  String? _token;
  String? _userId;
  String? _storeId;
  String _userStatus = 'ACTIVE';
  String _activeBaseUrl = _fallbackBaseUrls.first;

  bool get hasSession => _token != null && _token!.isNotEmpty;
  String? get savedUserId => _userId;
  String? get savedStoreId => _storeId;
  String get savedUserStatus => _userStatus;
  String get activeBaseUrl => _activeBaseUrl;

  String resolveUrl(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('blob:') ||
        trimmed.startsWith('assets/') ||
        trimmed.startsWith('data:image')) {
      return trimmed;
    }
    final base = _envBaseUrl.isNotEmpty ? _envBaseUrl : _activeBaseUrl;
    return trimmed.startsWith('/') ? '$base$trimmed' : '$base/$trimmed';
  }

  http.Client get _client => clientOverride ?? _sharedClient;

  Future<bool> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_kToken);
    _userId = prefs.getString(_kUserId);
    _storeId = prefs.getString(_kStoreId);
    _userStatus = prefs.getString(_kUserStatus) ?? 'ACTIVE';
    return hasSession;
  }

  Future<void> saveSession(String token, StoreUser user) async {
    _token = token;
    _userId = user.id;
    _storeId = user.store?.id ?? '';
    _userStatus = user.status;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kToken, token);
    await prefs.setString(_kUserId, user.id);
    if (_storeId != null && _storeId!.isNotEmpty) {
      await prefs.setString(_kStoreId, _storeId!);
    } else {
      await prefs.remove(_kStoreId);
    }
    await prefs.setString(_kUserStatus, user.status);
    if (user.store != null) {
      await prefs.setString(_kStoreName, user.store!.storeName);
    }
    await prefs.setString(_kOwnerName, user.name);
    await prefs.setString(_kEmail, user.email);
    await prefs.setString(_kPhone, user.phone);
  }

  Future<void> logout() async {
    _token = null;
    _userId = null;
    _storeId = null;
    _userStatus = 'ACTIVE';
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kToken);
    await prefs.remove(_kUserId);
    await prefs.remove(_kStoreId);
    await prefs.remove(_kUserStatus);
    await prefs.remove(_kStoreName);
    await prefs.remove(_kOwnerName);
    await prefs.remove(_kEmail);
    await prefs.remove(_kPhone);
  }

  Future<http.Response> _requestWithFallback(
    Future<http.Response> Function(String baseUrl, Map<String, String> headers) fn,
  ) async {
    final candidates = clientOverride != null
        ? <String>[_activeBaseUrl]
        : <String>[_activeBaseUrl, ..._fallbackBaseUrls.where((u) => u != _activeBaseUrl)];

    Object? lastErr;
    for (final base in candidates) {
      final headers = <String, String>{'Content-Type': 'application/json'};
      if (_token != null && _token!.isNotEmpty) {
        headers['Authorization'] = 'Bearer $_token';
      }
      final isLocalCandidate = clientOverride == null &&
          (base.contains('10.0.2.2') ||
              base.contains('127.0.0.1') ||
              base.contains('localhost'));
      final reqTimeout = isLocalCandidate
          ? const Duration(seconds: 2)
          : const Duration(seconds: 8);
      try {
        final res = await fn(base, headers).timeout(reqTimeout);
        _activeBaseUrl = base;
        return res;
      } on SocketException catch (e) {
        lastErr = e;
      } on http.ClientException catch (e) {
        lastErr = e;
      } on Exception catch (e) {
        lastErr = e;
      }
    }
    throw TokoApiException(503, 'Tidak dapat terhubung ke server RideOn: $lastErr');
  }

  Map<String, dynamic> _decodeOrThrow(http.Response res) {
    Map<String, dynamic> data = {};
    if (res.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          data = decoded;
        }
      } catch (_) {}
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final msg = (data['error'] ?? 'Permintaan gagal (HTTP ${res.statusCode})').toString();
      throw TokoApiException(res.statusCode, msg);
    }
    return data;
  }

  Future<List<Map<String,dynamic>>> storeVouchers({Map<String,dynamic>? data, bool update=false}) async {
 final response=await _requestWithFallback((base,headers) {
 final url=Uri.parse('$base/v1/store-vouchers');
 if(data==null)return _client.get(url,headers:headers);
 if(update)return _client.patch(url,headers:headers,body:jsonEncode(data));
 return _client.post(url,headers:headers,body:jsonEncode(data));
 });
 return (_decodeOrThrow(response)['vouchers'] as List? ?? []).cast<Map<String,dynamic>>();
  }

  Future<StoreUser> login(String identifier, String password) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/auth/login'),
        headers: headers,
        body: jsonEncode({'identifier': identifier, 'password': password, 'role': 'STORE'}),
      ),
    );
    final data = _decodeOrThrow(res);
    final token = (data['token'] ?? '').toString();
    final userMap = data['user'] as Map<String, dynamic>? ?? {};
    final user = StoreUser.fromJson(userMap);
    if (user.role != 'STORE' && user.role != 'ADMIN') {
      throw TokoApiException(403, 'Akun ini bukan akun Mitra Toko (${user.role}).');
    }
    if (user.status == 'PENDING_APPROVAL') {
      throw TokoApiException(403, 'Akun toko Anda masih menunggu persetujuan Admin.');
    }
    if (user.status != 'ACTIVE') {
      throw TokoApiException(403, 'Akun toko Anda berstatus ${user.status}. Hubungi Admin RideOn.');
    }
    await saveSession(token, user);
    return user;
  }

  Future<StoreUser> loginWithGoogle({
    required String email,
    required String googleUid,
    String? idToken,
    String? name,
    String? avatarUrl,
  }) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/auth/google'),
        headers: headers,
        body: jsonEncode({
          'email': email,
          'google_uid': googleUid,
          if (idToken != null && idToken.isNotEmpty) 'id_token': idToken,
          'name': name ?? '',
          'avatar_url': avatarUrl ?? '',
          'role': 'STORE',
        }),
      ),
    );
    final data = _decodeOrThrow(res);
    final token = (data['token'] ?? '').toString();
    final userMap = data['user'] as Map<String, dynamic>? ?? {};
    final user = StoreUser.fromJson(userMap);
    if (user.role != 'STORE' && user.role != 'ADMIN') {
      throw TokoApiException(403, 'Akun ini bukan akun Mitra Toko (${user.role}).');
    }
    if (user.status == 'PENDING_APPROVAL') {
      throw TokoApiException(403, 'Akun toko Anda masih menunggu persetujuan Admin.');
    }
    if (user.status != 'ACTIVE') {
      throw TokoApiException(403, 'Akun toko Anda berstatus ${user.status}. Hubungi Admin RideOn.');
    }
    await saveSession(token, user);
    return user;
  }

  Future<StoreUser> getMe() async {
    final res = await _requestWithFallback(
      (base, headers) => _client.get(Uri.parse('$base/v1/auth/me'), headers: headers),
    );
    final data = _decodeOrThrow(res);
    final user = StoreUser.fromJson(data['user'] as Map<String, dynamic>? ?? {});
    if (_token != null) {
      await saveSession(_token!, user);
    }
    return user;
  }

  Future<StoreUser> updateProfile({
    String? name,
    String? avatarUrl,
  }) async {
    final body = <String, dynamic>{};
    if (name != null && name.trim().isNotEmpty) body['name'] = name.trim();
    if (avatarUrl != null && avatarUrl.trim().isNotEmpty) {
      body['avatar_url'] = avatarUrl.trim();
    }
    final res = await _requestWithFallback(
      (base, headers) => _client.patch(
        Uri.parse('$base/v1/auth/me'),
        headers: headers,
        body: jsonEncode(body),
      ),
    );
    final data = _decodeOrThrow(res);
    final user = StoreUser.fromJson(data['user'] as Map<String, dynamic>? ?? {});
    if (_token != null) {
      await saveSession(_token!, user);
    }
    return user;
  }

  Future<bool> updateFcmToken(String fcmToken) async {
    if (!hasSession || fcmToken.trim().isEmpty) return false;
    final res = await _requestWithFallback(
      (base, headers) => _client.patch(
        Uri.parse('$base/v1/auth/me'),
        headers: headers,
        body: jsonEncode({'fcm_token': fcmToken.trim()}),
      ),
    );
    _decodeOrThrow(res);
    return true;
  }

  Future<Map<String, dynamic>> sendOtp(
    String target, {
    String channel = 'WHATSAPP',
    String purpose = 'REGISTER',
  }) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/auth/otp/send'),
        headers: headers,
        body: jsonEncode({'target': target, 'channel': channel, 'purpose': purpose}),
      ),
    );
    return _decodeOrThrow(res);
  }

  Future<bool> verifyOtp(String target, String code, {String? channel}) async {
    final body = <String, dynamic>{'target': target, 'code': code};
    if (channel != null && channel.isNotEmpty) {
      body['channel'] = channel;
    }
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/auth/otp/verify'),
        headers: headers,
        body: jsonEncode(body),
      ),
    );
    final data = _decodeOrThrow(res);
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
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/auth/reset-password'),
        headers: headers,
        body: jsonEncode({
          'target': target.trim(),
          'channel': resolvedChannel,
          'code': code.trim(),
          'new_password': newPassword,
        }),
      ),
    );
    final data = _decodeOrThrow(res);
    return data['success'] == true || data['reset'] == true;
  }

  Future<String> uploadFile(String filePath, {String category = 'store'}) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw TokoApiException(400, 'Berkas gambar tidak ditemukan di perangkat.');
    }
    final bytes = await file.readAsBytes();
    final name = filePath.split(RegExp(r'[/\\]')).last;
    return uploadBytes(bytes, name.isEmpty ? 'upload.jpg' : name, category: category);
  }

  Future<String> uploadBytes(List<int> bytes, String filename, {String category = 'store'}) async {
    final candidates = clientOverride != null
        ? <String>[_activeBaseUrl]
        : <String>[_activeBaseUrl, ..._fallbackBaseUrls.where((u) => u != _activeBaseUrl)];

    Object? lastErr;
    for (final base in candidates) {
      final uri = Uri.parse('$base/v1/upload');
      try {
        final request = http.MultipartRequest('POST', uri);
        request.fields['category'] = category;
        if (_token != null && _token!.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer $_token';
        }
        request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
        final streamed = await _client.send(request).timeout(const Duration(seconds: 25));
        final res = await http.Response.fromStream(streamed);
        final data = _decodeOrThrow(res);
        _activeBaseUrl = base;
        final fullUrl = (data['full_url'] ?? '').toString().trim();
        if (fullUrl.isNotEmpty) return fullUrl;
        return resolveUrl((data['url'] ?? '').toString());
      } on TokoApiException {
        rethrow;
      } catch (e) {
        lastErr = e;
      }
    }
    throw TokoApiException(503, 'Gagal mengunggah gambar ke server: $lastErr');
  }

  static String normalizeGeocodeQuery(String raw) => raw.trim();

  Future<Map<String, double>> geocodeAddress(String address) async {
    final cleaned = normalizeGeocodeQuery(address);
    if (cleaned.isEmpty) return {'lat': 0.0, 'lng': 0.0};
    try {
      final q = Uri.encodeQueryComponent(cleaned);
      final res = await _client
          .get(
            Uri.parse('https://nominatim.openstreetmap.org/search?format=json&limit=1&q=$q'),
            headers: {'User-Agent': 'RideOn-Toko-App/1.0'},
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List && decoded.isNotEmpty) {
          final first = decoded.first as Map<String, dynamic>;
          final lat = double.tryParse((first['lat'] ?? '').toString());
          final lon = double.tryParse((first['lon'] ?? '').toString());
          if (lat != null && lon != null) {
            return {'lat': lat, 'lng': lon};
          }
        }
      }
    } catch (_) {}
    return {'lat': 0.0, 'lng': 0.0};
  }

  /// Reverse-geocodes coordinates to a human-readable address and postal code via Nominatim.
  Future<Map<String, String>> reverseGeocode(double lat, double lng) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng&addressdetails=1&accept-language=id',
      );
      final res = await _client
          .get(uri, headers: {'User-Agent': 'RideOn-Toko-App/1.0'})
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic>) {
          final addr = decoded['address'];
          final addressMap = addr is Map<String, dynamic> ? addr : <String, dynamic>{};
          final road = (addressMap['road'] ??
                  addressMap['pedestrian'] ??
                  addressMap['suburb'] ??
                  addressMap['village'] ??
                  addressMap['city_district'] ??
                  '')
              .toString();
          final displayName = (decoded['display_name'] ?? '').toString();
          final postcode = (addressMap['postcode'] ?? '').toString();
          return {
            'title': road.isNotEmpty ? road : 'Lokasi Terpilih',
            'address': displayName,
            'postalCode': postcode,
          };
        }
      }
    } catch (_) {}
    return {
      'title': 'Lokasi Terpilih',
      'address': '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
      'postalCode': '',
    };
  }

  /// Searches Indonesian places/streets for the map picker autocomplete bar.
  Future<List<Map<String, dynamic>>> searchPlaces(String query) async {
    final cleaned = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return [];
    try {
      final q = Uri.encodeQueryComponent(cleaned);
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/search?format=json&limit=5&countrycodes=id&addressdetails=1&accept-language=id&q=$q',
      );
      final res = await _client
          .get(uri, headers: {'User-Agent': 'RideOn-Toko-App/1.0'})
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          return decoded.whereType<Map<String, dynamic>>().map((item) {
            final addr = item['address'];
            final addressMap = addr is Map<String, dynamic> ? addr : <String, dynamic>{};
            return {
              'displayName': (item['display_name'] ?? '').toString(),
              'lat': double.tryParse((item['lat'] ?? '').toString()) ?? 0.0,
              'lng': double.tryParse((item['lon'] ?? '').toString()) ?? 0.0,
              'postalCode': (addressMap['postcode'] ?? '').toString(),
            };
          }).where((e) => (e['lat'] as double) != 0.0 && (e['lng'] as double) != 0.0).toList();
        }
      }
    } catch (_) {}
    return [];
  }

  Future<StoreUser> registerStore({
    required String ownerName,
    required String email,
    required String phone,
    required String password,
    required String storeName,
    required String category,
    required String description,
    required String address,
    required double lat,
    required double lng,
    String openTime = '08:00',
    String closeTime = '22:00',
    String storePin = '123456',
    String businessDocUrl = '',
    String ktpNumber = '',
  }) async {
    final body = <String, dynamic>{
      'role': 'STORE',
      'name': ownerName,
      'email': email,
      'phone': phone,
      'password': password,
      'store_name': storeName,
      'category': category,
      'description': description,
      'address': address,
      'lat': lat,
      'lng': lng,
      'open_time': openTime,
      'close_time': closeTime,
      'store_pin': storePin,
    };
    if (businessDocUrl.isNotEmpty) {
      body['business_doc_url'] = businessDocUrl;
    }
    if (ktpNumber.isNotEmpty) {
      body['ktp_number'] = ktpNumber;
    }
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/auth/register'),
        headers: headers,
        body: jsonEncode(body),
      ),
    );
    final data = _decodeOrThrow(res);
    final token = (data['token'] ?? '').toString();
    final user = StoreUser.fromJson(data['user'] as Map<String, dynamic>? ?? {});
    if (token.isNotEmpty && user.status == 'ACTIVE') {
      await saveSession(token, user);
    }
    return user;
  }

  Future<StoreProfile> getStoreDetail(String storeId) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.get(Uri.parse('$base/v1/stores/$storeId'), headers: headers),
    );
    final data = _decodeOrThrow(res);
    return StoreProfile.fromJson(data['store'] as Map<String, dynamic>? ?? data);
  }

  Future<void> updateStoreLocation(
    String storeId, {
    required String address,
    required double lat,
    required double lng,
  }) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.put(
        Uri.parse('$base/v1/stores/$storeId'),
        headers: headers,
        body: jsonEncode({
          'address': address,
          'lat': lat,
          'lng': lng,
        }),
      ),
    );
    _decodeOrThrow(res);
  }

  Future<void> updateStoreHours(
    String storeId, {
    required String openTime,
    required String closeTime,
  }) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.put(
        Uri.parse('$base/v1/stores/$storeId'),
        headers: headers,
        body: jsonEncode({
          'open_time': openTime.replaceAll('.', ':'),
          'close_time': closeTime.replaceAll('.', ':'),
        }),
      ),
    );
    _decodeOrThrow(res);
  }

  Future<Map<String, dynamic>> updateStoreProfile(
    String storeId, {
    String? storeName,
    String? bannerUrl,
  }) async {
    final body = <String, dynamic>{};
    if (storeName != null && storeName.isNotEmpty) {
      body['store_name'] = storeName;
    }
    if (bannerUrl != null) {
      body['banner_url'] = bannerUrl;
    }
    final res = await _requestWithFallback(
      (base, headers) => _client.put(
        Uri.parse('$base/v1/stores/$storeId'),
        headers: headers,
        body: jsonEncode(body),
      ),
    );
    return _decodeOrThrow(res);
  }

  Future<bool> setStoreOpenStatus(String storeId, bool isOpen) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.patch(
        Uri.parse('$base/v1/stores/$storeId/status'),
        headers: headers,
        body: jsonEncode({'is_open': isOpen}),
      ),
    );
    final data = _decodeOrThrow(res);
    return data['is_open'] == true;
  }

  Future<List<StoreMenuModel>> getMenus(String storeId) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.get(Uri.parse('$base/v1/stores/$storeId/menus'), headers: headers),
    );
    final data = _decodeOrThrow(res);
    final list = (data['menus'] as List<dynamic>?) ?? const [];
    return list.whereType<Map<String, dynamic>>().map(StoreMenuModel.fromJson).toList();
  }

  Future<StoreMenuModel> createMenu(
    String storeId, {
    required String name,
    required String category,
    required int price,
    String description = '',
    String? photoUrl,
    Map<String, int>? toppings,
    String? customizationJson,
    bool isAvailable = true,
  }) async {
    final body = <String, dynamic>{
      'name': name,
      'category': category,
      'price': price,
      'description': description,
      'is_available': isAvailable,
    };
    if (photoUrl != null && photoUrl.isNotEmpty) {
      body['photo_url'] = photoUrl;
    }
    if (toppings != null) {
      body['toppings'] = toppings;
    }
    if (customizationJson != null) {
      body['customization_json'] = customizationJson;
    }
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/stores/$storeId/menus'),
        headers: headers,
        body: jsonEncode(body),
      ),
    );
    return StoreMenuModel.fromJson(_decodeOrThrow(res));
  }

  Future<StoreMenuModel> updateMenu(
    String storeId,
    String menuId, {
    String? name,
    String? category,
    int? price,
    String? description,
    String? photoUrl,
    Map<String, int>? toppings,
    String? customizationJson,
    bool? isAvailable,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (category != null) body['category'] = category;
    if (price != null) body['price'] = price;
    if (description != null) body['description'] = description;
    if (photoUrl != null) body['photo_url'] = photoUrl;
    if (toppings != null) body['toppings'] = toppings;
    if (customizationJson != null) body['customization_json'] = customizationJson;
    if (isAvailable != null) body['is_available'] = isAvailable;

    final res = await _requestWithFallback(
      (base, headers) => _client.put(
        Uri.parse('$base/v1/stores/$storeId/menus/$menuId'),
        headers: headers,
        body: jsonEncode(body),
      ),
    );
    return StoreMenuModel.fromJson(_decodeOrThrow(res));
  }

  Future<void> deleteMenu(String storeId, String menuId) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.delete(
        Uri.parse('$base/v1/stores/$storeId/menus/$menuId'),
        headers: headers,
      ),
    );
    _decodeOrThrow(res);
  }

  Future<List<StoreOrderModel>> getStoreOrders(String storeId, {String? status}) async {
    var path = '/v1/orders?store_id=$storeId';
    if (status != null && status.isNotEmpty) {
      path += '&status=$status';
    }
    final res = await _requestWithFallback(
      (base, headers) => _client.get(Uri.parse('$base$path'), headers: headers),
    );
    final data = _decodeOrThrow(res);
    final list = (data['orders'] as List<dynamic>?) ?? const [];
    return list.whereType<Map<String, dynamic>>().map(StoreOrderModel.fromJson).toList();
  }

  Future<void> confirmOrder(String orderId) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/orders/$orderId/store-confirm'),
        headers: headers,
        body: jsonEncode({}),
      ),
    );
    _decodeOrThrow(res);
  }

  Future<void> rejectOrder(String orderId, {String reason = 'Stok menu sedang habis'}) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/orders/$orderId/store-reject'),
        headers: headers,
        body: jsonEncode({'reason': reason}),
      ),
    );
    _decodeOrThrow(res);
  }

  Future<void> updateOrderStatus(
    String orderId,
    String status, {
    String? pickupPin,
    String? cancelReason,
  }) async {
    final body = <String, dynamic>{
      'status': status,
      if (pickupPin != null && pickupPin.isNotEmpty) 'pickup_pin': pickupPin,
      if (cancelReason != null && cancelReason.isNotEmpty)
        'cancel_reason': cancelReason,
    };
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/orders/$orderId/status'),
        headers: headers,
        body: jsonEncode(body),
      ),
    );
    _decodeOrThrow(res);
  }

  /// Triggers an immediate re-broadcast of a SEARCHING_DRIVER order to nearby drivers.
  Future<Map<String, dynamic>> rebroadcastOrder(String orderId) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/orders/$orderId/rebroadcast'),
        headers: headers,
        body: jsonEncode({}),
      ),
    );
    return _decodeOrThrow(res);
  }

  /// Safely cancels an order still waiting for confirmation or courier pickup (with QRIS refund).
  Future<Map<String, dynamic>> cancelOrder(
    String orderId, {
    String reason = 'Pesanan dibatalkan oleh toko karena belum ada kurir',
  }) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/orders/$orderId/store-cancel'),
        headers: headers,
        body: jsonEncode({'reason': reason}),
      ),
    );
    return _decodeOrThrow(res);
  }

  /// Triggers an incoming call ring/end push notification to the order's driver.
  Future<Map<String, dynamic>> sendCallRing(
    String orderId, {
    String action = 'RING',
    String targetRole = 'DRIVER',
  }) async {
    if (!hasSession || orderId.trim().isEmpty) return <String, dynamic>{};
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/orders/${orderId.trim()}/call-ring'),
        headers: headers,
        body: jsonEncode({
          'action': action,
          'target_role': targetRole,
          'caller_role': 'STORE',
          'room_id': orderId.trim(),
          if (_userId != null && _userId!.isNotEmpty) 'caller_id': _userId,
        }),
      ),
    );
    return _decodeOrThrow(res);
  }

  Future<StoreWalletModel> getStoreWallet(String storeId) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.get(Uri.parse('$base/v1/wallets/STORE/$storeId'), headers: headers),
    );
    return StoreWalletModel.fromJson(_decodeOrThrow(res));
  }

  Future<QrisTopUpResult> generateTopUpQris({
    required int baseAmount,
    String? userId,
    String channel = 'QRIS',
  }) async {
    final uid = (userId != null && userId.isNotEmpty) ? userId : (_userId ?? '');
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/pay/qris/generate'),
        headers: headers,
        body: jsonEncode({
          'purpose': 'STORE_TOPUP',
          'channel': channel,
          'user_id': uid,
          'base_amount': baseAmount,
          'amount': baseAmount,
        }),
      ),
    );
    return QrisTopUpResult.fromJson(_decodeOrThrow(res));
  }

  Future<QrisTopUpResult> getQrisStatus(String referenceId) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.get(
        Uri.parse('$base/pay/qris/$referenceId/status'),
        headers: headers,
      ),
    );
    return QrisTopUpResult.fromJson(_decodeOrThrow(res));
  }

  Future<Map<String, dynamic>> requestWithdrawal({
    required String storeId,
    required int amount,
    required String bankName,
    required String accountNumber,
    required String accountName,
    required String pin,
  }) async {
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/withdrawals'),
        headers: headers,
        body: jsonEncode({
          'owner_type': 'STORE',
          'owner_id': storeId,
          'requester_user_id': _userId ?? '',
          'amount': amount,
          'bank_name': bankName,
          'bank_account_number': accountNumber,
          'bank_account_holder': accountName,
          'pin': pin,
        }),
      ),
    );
    return _decodeOrThrow(res);
  }

  Future<String> aiChat({
    required String sessionId,
    required String message,
    String? systemPrompt,
  }) async {
    final body = <String, dynamic>{
      'session_id': sessionId,
      'user_id': _userId ?? '',
      'app_role': 'STORE',
      'message': message,
    };
    if (systemPrompt != null && systemPrompt.isNotEmpty) {
      body['system_prompt'] = systemPrompt;
    }
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/ai/chat'),
        headers: headers,
        body: jsonEncode(body),
      ),
    );
    final data = _decodeOrThrow(res);
    return (data['reply'] ?? '').toString();
  }

  Future<Map<String, dynamic>> createSupportTicket({
    required String subject,
    required String message,
    String? orderId,
  }) async {
    final body = <String, dynamic>{
      'channel': 'IN_APP',
      'subject': subject,
      'body': message,
    };
    if (_userId != null && _userId!.isNotEmpty) {
      body['user_id'] = _userId;
    }
    if (orderId != null && orderId.isNotEmpty) {
      body['order_id'] = orderId;
    }
    final res = await _requestWithFallback(
      (base, headers) => _client.post(
        Uri.parse('$base/v1/support-tickets'),
        headers: headers,
        body: jsonEncode(body),
      ),
    );
    return _decodeOrThrow(res);
  }

  /// Fetches the latest app version configuration from `/v1/app-version`.
  Future<Map<String, dynamic>> getAppVersion({
    String app = 'toko',
    int? build,
    String? abi,
  }) async {
    final params = <String>['app=$app'];
    if (build != null && build > 0) params.add('build=$build');
    if (abi != null && abi.isNotEmpty) {
      params.add('abi=${Uri.encodeQueryComponent(abi)}');
    }
    final res = await _requestWithFallback(
      (base, headers) => _client.get(
        Uri.parse('$base/v1/app-version?${params.join('&')}'),
        headers: headers,
      ),
    );
    return _decodeOrThrow(res);
  }
}

