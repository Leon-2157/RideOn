import 'customer_environment.dart';
import 'customer_policy.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/checkout_availability.dart';
import '../models/customer_models.dart';
import '../models/order_location.dart';

part 'customer_api_catalog_ext.dart';
part 'customer_api_orders_ext.dart';
part 'customer_order_session.dart';
part 'customer_tracking_api.dart';
part 'customer_history_api.dart';
part 'customer_order_payment.dart';

class CustomerApiException implements Exception {
  final String message;
  final int? statusCode;

  CustomerApiException(this.message, [this.statusCode]);

  @override
  String toString() => 'CustomerApiException($statusCode): $message';
}

/// REST client for the services behind the selected Nginx origin.
class CustomerApiService {
  static final CustomerApiService _instance = CustomerApiService._();
  factory CustomerApiService() => _instance;
  CustomerApiService._();

  /// Test-only switch preserving deterministic offline widget test behavior.
  static bool _testFallback = false;
  static bool get enableLocalFallback => kDebugMode && _testFallback;
  @visibleForTesting
  static set enableLocalFallback(bool value) => _testFallback = value;
  static const _envBaseUrl = CustomerEnvironment.api;

  static const String _kToken = 'customer_jwt_token';
  static const String _kUserId = 'customer_user_id';
  static const String _kUserName = 'customer_user_name';
  static const String _kUserEmail = 'customer_user_email';
  static const String _kUserPhone = 'customer_user_phone';
  static const String _kAvatarUrl = 'customer_avatar_url';
  static const String _kHasPassword = 'customer_has_password';
  static const _scope = '${CustomerEnvironment.name}:$_envBaseUrl';
  static const sessionKey = 'customer_session_v2:$_scope';
  static const _kGuestFavoritesKey = 'customer_guest_favorites_json:$_scope';
  static const Duration _timeout = Duration(seconds: 10);
  static const Duration _uploadTimeout = Duration(seconds: 25);
  static const _wrongCurrentPassword = 'Kata sandi saat ini tidak sesuai';
  static const int _maxPrivateMediaBytes = 10 * 1024 * 1024;
  static final _privateMediaReference = RegExp(
    r'^(?:(https?://[^/?#@\\]+))?(/v1/media/private/[0-9a-f]{64})$',
  );

  static final ValueNotifier<int> favoriteChangeNotifier = ValueNotifier<int>(
    0,
  );
  static final ValueNotifier<int> unauthorizedSessionNotifier =
      ValueNotifier<int>(0);

  http.Client? clientOverride;
  String? _token;
  String? _userId;
  String? _userName;
  String? _userEmail;
  String? _userPhone;
  String? _avatarUrl;
  bool _hasPassword = true;
  int _generation = 0;
  int get sessionGeneration => _generation;
  final _sessionContext = ValueNotifier((generation: 0, signedIn: false));
  Listenable get sessionChanges => _sessionContext;
  bool _restored = false;
  CustomerUser? _profile;
  bool get cachedPhoneVerified => _profile?.phoneVerified ?? false;
  bool get cachedEmailVerified => _profile?.emailVerified ?? false;
  final _pendingClients = <http.Client>{};
  final _proofs = <(String, String, String), String>{};
  Future<void>? _writes;
  _OrderSession? _orderSession;
  final _activeOrder = ValueNotifier<CustomerOrder?>(null);

  void _guard(int generation) {
    if (generation != _generation) {
      throw CustomerApiException('Sesi telah berubah');
    }
  }

  void _invalidate() {
    _generation++;
    _orderSession = null;
    _activeOrder.value = null;
    _proofs.clear();
    _pendingOtp.clear();
    for (final client in _pendingClients) {
      client.close();
    }
    _pendingClients.clear();
  }

  final _privateMediaContext = ValueNotifier<int>(0);

  ValueListenable<int> get privateMediaContext => _privateMediaContext;

  void _setSessionToken(String? token) {
    if (_token == token) return;
    _token = token;
    _privateMediaContext.value++;
  }

  bool get hasSession =>
      (_token ?? '').isNotEmpty && (_userId ?? '').isNotEmpty;
  String? get cachedUserId => _userId;
  String? get cachedUserName => _userName;
  String? get cachedUserEmail => _userEmail;
  String? get cachedUserPhone => _userPhone;
  String? get cachedAvatarUrl => _avatarUrl;
  bool get cachedHasPassword => _hasPassword;

  String resolveUrl(String path) {
    final value = path.trim();
    if (value.startsWith('assets/') || value.startsWith('data:image')) {
      return value;
    }
    const base = CustomerEnvironment.media;
    if (value.isEmpty || base.isEmpty || base != _envBaseUrl) return '';
    final uri = Uri.tryParse(value);
    if (uri == null || uri.userInfo.isNotEmpty) return '';
    final target = Uri.parse(base).resolveUri(uri);
    if (!['http', 'https'].contains(target.scheme) ||
        !target.hasAuthority ||
        target.origin != base) {
      return '';
    }
    return target.toString();
  }

  /// Resolves a canonical private reference without using fallback hosts.
  Uri? resolvePrivateMediaUri(String reference) {
    final match = _privateMediaReference.firstMatch(reference);
    if (match == null || match.end != reference.length) return null;
    final base = Uri.tryParse(_envBaseUrl);
    if (base == null ||
        (base.scheme != 'http' && base.scheme != 'https') ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty) {
      return null;
    }
    final suppliedOrigin = match.group(1);
    if (suppliedOrigin != null) {
      final supplied = Uri.tryParse(suppliedOrigin);
      if (supplied == null ||
          supplied.scheme != base.scheme ||
          supplied.host != base.host ||
          supplied.port != base.port) {
        return null;
      }
    }
    return Uri.parse('${base.origin}${match.group(2)}');
  }

  Future<Uint8List> readPrivateMedia(String reference) async {
    final uri = resolvePrivateMediaUri(reference);
    if (uri == null) {
      throw CustomerApiException('Alamat media privat tidak valid');
    }
    final token = _token;
    if (token == null || token.isEmpty) {
      throw CustomerApiException('Media privat tidak dapat diakses');
    }
    final epoch = _privateMediaContext.value;
    final request = http.Request('GET', uri)
      ..headers['Authorization'] = 'Bearer $token'
      ..followRedirects = false
      ..maxRedirects = 0;
    final override = clientOverride;
    final client = override ?? http.Client();
    if (override == null) _pendingClients.add(client);
    try {
      await checkEnvironment(client);
      if (epoch != _privateMediaContext.value) {
        throw CustomerApiException('Sesi telah berubah');
      }
      final bytes = await _readPrivateMediaResponse(
        client,
        request,
      ).timeout(_timeout);
      if (epoch != _privateMediaContext.value) {
        throw CustomerApiException('Media privat tidak dapat diakses');
      }
      return bytes;
    } finally {
      if (override == null && _pendingClients.remove(client)) client.close();
    }
  }

  Future<Uint8List> _readPrivateMediaResponse(
    http.Client client,
    http.Request request,
  ) async {
    final response = await client.send(request);
    if (response.statusCode != 200) {
      throw CustomerApiException(
        'Media privat tidak dapat dimuat',
        response.statusCode,
      );
    }
    final type = response.headers['content-type']?.split(';').first.trim();
    if ((type != 'image/jpeg' && type != 'image/png') ||
        (response.contentLength ?? 0) > _maxPrivateMediaBytes) {
      throw CustomerApiException('Berkas media privat tidak valid');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _maxPrivateMediaBytes) {
        throw CustomerApiException('Berkas media privat terlalu besar');
      }
      bytes.add(chunk);
    }
    if (bytes.isEmpty) {
      throw CustomerApiException('Berkas media privat kosong');
    }
    return bytes.takeBytes();
  }

  /// Resets in-memory state and optionally injects a mock `http.Client` for tests.
  void resetForTest({http.Client? client}) {
    _invalidate();
    _writes = null;
    clientOverride = client;
    _restored = false;
    _apply(null, null);
  }

  void _apply(String? token, CustomerUser? user) {
    _profile = user;
    _userId = user?.id;
    _userName = user?.name;
    _userEmail = user?.email;
    _userPhone = user?.phone;
    _avatarUrl = user?.avatarUrl;
    _hasPassword = user?.hasPassword ?? false;
    _setSessionToken(token);
    _sessionContext.value = (generation: _generation, signedIn: hasSession);
  }

  Future<void> restoreSession() async {
    if (_restored) return;
    final generation = _generation;
    await _writes;
    final prefs = await SharedPreferences.getInstance();
    for (final key in const [
      _kToken,
      _kUserId,
      _kUserName,
      _kUserEmail,
      _kUserPhone,
      _kAvatarUrl,
      _kHasPassword,
      'customer_saved_addresses_json',
      'customer_primary_saved_address',
    ]) {
      if (prefs.containsKey(key)) await prefs.remove(key);
    }
    if (_restored || generation != _generation) return;
    _restored = true;
    final raw = prefs.getString(sessionKey);
    if (raw == null || _envBaseUrl.isEmpty) return;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final user = CustomerUser.fromJson(data['user'] as Map<String, dynamic>);
      final token = data['token'] as String;
      _validate(token, user);
      _apply(token, user);
    } catch (_) {
      await prefs.remove(sessionKey);
    }
  }

  Future<String?> getToken() async {
    final generation = _generation;
    if (!_restored) await restoreSession();
    _guard(generation);
    return _token;
  }

  void _validate(String token, CustomerUser user) {
    if (token.trim().isEmpty ||
        user.id.trim().isEmpty ||
        user.role != 'CUSTOMER' ||
        user.status != 'ACTIVE') {
      throw CustomerApiException('Sesi customer tidak valid');
    }
    final parts = token.split('.');
    if (parts.length == 3) {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (payload['exp'] is! int ||
          payload['exp'] * 1000 <= DateTime.now().millisecondsSinceEpoch ||
          payload['user_id'] != user.id ||
          payload['role'] != 'CUSTOMER' ||
          payload['status'] != 'ACTIVE') {
        throw CustomerApiException('Sesi kedaluwarsa');
      }
    } else if (clientOverride == null) {
      throw CustomerApiException('Token tidak valid');
    }
  }

  // A single snapshot prevents a partial write pairing one account with another token.
  Future<void> _save() async {
    final generation = _generation;
    final snapshot = hasSession
        ? jsonEncode({
            'token': _token,
            'user': {
              ..._profile!.toJson(),
              'avatar_url': _avatarUrl,
              'has_password': _hasPassword,
            },
          })
        : null;
    final write = (_writes ?? Future<void>.value()).then((_) async {
      final prefs = await SharedPreferences.getInstance();
      if (generation != _generation) return;
      final ok = snapshot == null
          ? await prefs.remove(sessionKey)
          : await prefs.setString(sessionKey, snapshot);
      if (!ok) throw CustomerApiException('Gagal menyimpan sesi');
    });
    final barrier = write.catchError((Object _) {});
    _writes = barrier;
    try {
      await write;
    } finally {
      if (identical(_writes, barrier)) _writes = null;
    }
    _guard(generation);
  }

  Future<void> _persistSession({
    String? token,
    required CustomerUser user,
    required int generation,
  }) async {
    _guard(generation);
    _validate(token ?? _token ?? '', user);
    if (token == null && user.id != _userId) {
      throw CustomerApiException('Pemilik profil tidak cocok');
    }
    if (token != null) _invalidate();
    _restored = true;
    _apply(token ?? _token, user);
    try {
      await _save();
    } catch (_) {
      if (token != null &&
          _generation == generation + 1 &&
          identical(_profile, user)) {
        await logout();
      }
      rethrow;
    }
  }

  Future<void> logout() async {
    _invalidate();
    _restored = true;
    _apply(null, null);
    await _save();
  }

  Future<Map<String, String>> _headers() async {
    final token = await getToken();
    if (!hasSession || token == null) {
      throw CustomerApiException('Sesi customer diperlukan');
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  Map<String, dynamic> _decodeJson(http.Response res) {
    dynamic decoded;
    try {
      decoded = res.body.isNotEmpty
          ? jsonDecode(res.body)
          : <String, dynamic>{};
    } catch (_) {
      throw CustomerApiException('HTTP ${res.statusCode}', res.statusCode);
    }
    final map = decoded is Map<String, dynamic>
        ? decoded
        : <String, dynamic>{'data': decoded};
    if (res.statusCode < 200 || res.statusCode >= 300) {
      final msg = (map['error'] ?? map['message'] ?? 'HTTP ${res.statusCode}')
          .toString();
      // Older servers still return internal terms in these error messages.
      final message = switch (msg) {
        'Simulator QRIS belum siap. Pesanan baru ditahan.' ||
        'Pembuatan tagihan QRIS hanya tersedia di simulator QA' =>
          'QRIS belum tersedia untuk pesanan baru.',
        'Penolakan nota hanya tersedia di QA' =>
          'Nota belum dapat ditolak. Coba lagi nanti.',
        'Bantuan nota hanya tersedia di QA' =>
          'Bantuan terkait nota belum tersedia. Coba lagi nanti.',
        'Penyelesaian memerlukan kontrak QA dan bukti transaksi' ||
        'Wallet platform QA belum tersedia' => 'Penyelesaian pesanan belum dapat dikonfirmasi. Cek status di Aktivitas.',
        'Simulator refund tidak aktif' => 'Pengembalian dana belum tersedia.',
        'Konfirmasi simulator tidak lengkap' =>
          'Konfirmasi pengembalian dana belum lengkap.',
        'Hasil simulasi belum diketahui; ulangi permintaan yang sama' => 'Status pengembalian dana belum dapat dipastikan. Ulangi permintaan yang sama.',
        _ => msg,
      };
      throw CustomerApiException(message, res.statusCode);
    }
    return map;
  }

  Future<bool> checkEnvironment(
    http.Client client, {
    bool checkFinance = false,
  }) async {
    if (CustomerEnvironment.production ||
        (!checkFinance && clientOverride != null)) {
      return false;
    }
    final request = http.Request('GET', Uri.parse('$_envBaseUrl/v1/health'))
      ..followRedirects = false;
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(_timeout);
    if (response.statusCode != 200) {
      throw CustomerApiException(
        'Layanan RideOn belum dapat dihubungi. Coba lagi nanti.',
      );
    }
    final health = _decodeJson(response);
    if (health['service'] != 'rideon-api' ||
        health['environment'] != CustomerEnvironment.name ||
        health['customer_auth_contract'] is! int ||
        health['customer_auth_contract'] != 1 ||
        health['database'] != 'connected') {
      throw CustomerApiException(
        'Aplikasi belum dapat terhubung ke layanan RideOn.',
      );
    }
    // A read-only QA server can still recover existing orders.
    return CustomerEnvironment.qa &&
        health['order_contract'] is int &&
        health['order_contract'] == 2 &&
        health['finance_qa'] == true;
  }

  /// No account, address, or order data is needed to check new-order methods.
  Future<CheckoutAvailability?> checkoutAvailability() async {
    if (!CustomerEnvironment.qa) return null;
    final data = await _requestJson(
      'GET',
      '/v1/orders/capabilities',
      authenticated: false,
      onFinance: (finance) {
        if (!finance) {
          throw CustomerApiException('Pembayaran belum tersedia.', 503);
        }
      },
      expectedStatus: 200,
    );
    return CheckoutAvailability.fromJson(data, CustomerEnvironment.name);
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = true,
    bool requireFinance = false,
    ValueChanged<bool>? onFinance,
    FutureOr<void> Function()? beforeSend,
    int? expectedStatus,
  }) async {
    final generation = _generation;
    if (_envBaseUrl.isEmpty) {
      throw CustomerApiException(
        'Layanan RideOn belum dapat diakses dari aplikasi ini.',
      );
    }
    final headers = authenticated
        ? await _headers()
        : const {'Content-Type': 'application/json'};
    _guard(generation);
    final client = clientOverride ?? http.Client();
    final owned = clientOverride == null;
    if (owned) _pendingClients.add(client);
    try {
      final finance = await checkEnvironment(
        client,
        checkFinance: requireFinance || onFinance != null,
      );
      _guard(generation);
      if (requireFinance && !finance) {
        throw CustomerApiException(
          'Pembayaran belum tersedia. Cek pesanan sebelumnya di Aktivitas.',
          503,
        );
      }
      onFinance?.call(finance);
      if (beforeSend != null) {
        await beforeSend();
        _guard(generation);
      }
      final request = http.Request(method, Uri.parse('$_envBaseUrl$path'))
        ..followRedirects = false
        ..headers.addAll(headers);
      if (body != null) request.bodyBytes = utf8.encode(jsonEncode(body));
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(_timeout);
      _guard(generation);
      final data = _decodeJson(response);
      if (expectedStatus != null && response.statusCode != expectedStatus) {
        throw CustomerApiException(
          'Tindakan belum terkonfirmasi. Cek status sebelum mencoba lagi.',
        );
      }
      return data;
    } on CustomerApiException catch (e) {
      final wrongPassword =
          e.message == _wrongCurrentPassword &&
          (path == '/v1/auth/verify-password' ||
              path == '/v1/auth/password' ||
              (path == '/v1/auth/me' && method == 'PATCH'));
      if (authenticated &&
          e.statusCode == 401 &&
          generation == _generation &&
          hasSession &&
          !wrongPassword) {
        await logout();
        if (!hasSession && generation + 1 == _generation) {
          unauthorizedSessionNotifier.value++;
        }
      }
      rethrow;
    } catch (_) {
      _guard(generation);
      throw CustomerApiException(
        'Tidak dapat terhubung. Periksa koneksi internet Anda dan coba lagi.',
      );
    } finally {
      if (owned && _pendingClients.remove(client)) client.close();
    }
  }

  Future<({String token, CustomerUser user})> login(
    String identifier,
    String password,
  ) async {
    final generation = _generation;
    final data = await _requestJson(
      'POST',
      '/v1/auth/login',
      authenticated: false,
      body: {
        'role': 'CUSTOMER',
        'identifier': identifier,
        'password': password,
      },
    );
    final token = (data['token'] ?? '').toString();
    final user = CustomerUser.fromJson(
      data['user'] as Map<String, dynamic>? ?? {},
    );
    await _persistSession(token: token, user: user, generation: generation);
    return (token: token, user: user);
  }

  Future<({String token, CustomerUser user})> registerCustomer({
    required String name,
    required String phone,
    required String password,
    String? email,
    String termsVersion = 'qa-1',
    String privacyVersion = 'qa-1',
  }) async {
    final generation = _generation;
    if (!CustomerEnvironment.qa) {
      throw CustomerApiException('Pendaftaran belum tersedia');
    }
    final body = <String, dynamic>{
      'role': 'CUSTOMER',
      'terms_version': termsVersion,
      'privacy_version': privacyVersion,
      'verification_token': _proof('REGISTER', 'WHATSAPP', phone),
      'name': name,
      'phone': phone,
      'password': password,
    };
    if (email != null && email.trim().isNotEmpty) {
      body['email'] = email.trim().toLowerCase();
    }
    final data = await _requestJson(
      'POST',
      '/v1/auth/register',
      authenticated: false,
      body: body,
    );
    final token = (data['token'] ?? '').toString();
    final user = CustomerUser.fromJson(
      data['user'] as Map<String, dynamic>? ?? {},
    );
    if (!user.phoneVerified ||
        user.termsVersion != termsVersion ||
        user.privacyVersion != privacyVersion ||
        _contact(user.phone) != _contact(phone)) {
      throw CustomerApiException('Pendaftaran belum terverifikasi');
    }
    await _persistSession(token: token, user: user, generation: generation);
    return (token: token, user: user);
  }

  static bool completeGoogleProfile(CustomerUser user) {
    final terms = user.termsVersion;
    final privacy = user.privacyVersion;
    final consent = CustomerEnvironment.qa
        ? terms == CustomerPolicy.version && privacy == CustomerPolicy.version
        : CustomerEnvironment.firebase &&
              terms.trim().isNotEmpty &&
              privacy.trim().isNotEmpty &&
              terms.trim() != CustomerPolicy.version &&
              privacy.trim() != CustomerPolicy.version;
    return consent &&
        user.id.trim().isNotEmpty &&
        user.name.trim().isNotEmpty &&
        user.role == 'CUSTOMER' &&
        user.status == 'ACTIVE' &&
        user.emailVerified &&
        user.phoneVerified &&
        isValidCustomerEmail(user.email) &&
        isValidCustomerPhone(user.phone);
  }

  Future<({String token, CustomerUser user})> loginWithGoogle({
    required String email,
    required String idToken,
    String? googleUid,
    String? name,
    String? avatarUrl,
  }) async {
    final generation = _generation;
    if ((!CustomerEnvironment.firebase &&
            !(CustomerEnvironment.qa && clientOverride != null)) ||
        idToken.isEmpty ||
        RegExp(r'\s').hasMatch(idToken) ||
        !isValidCustomerEmail(email)) {
      throw CustomerApiException('Google belum tersedia');
    }
    final data = await _requestJson(
      'POST',
      '/v1/auth/google',
      authenticated: false,
      body: {'id_token': idToken, 'role': 'CUSTOMER'},
    );
    _guard(generation);
    final token = data['token'];
    final profile = data['user'];
    // The general profile decoder supplies defaults for missing role and status.
    // Neither defaults nor the provider token are a REST login.
    if (data['error'] != null ||
        (data.containsKey('success') && data['success'] != true) ||
        token is! String ||
        token.isEmpty ||
        RegExp(r'\s').hasMatch(token) ||
        token == idToken ||
        profile is! Map<String, dynamic> ||
        profile['role'] != 'CUSTOMER' ||
        profile['status'] != 'ACTIVE' ||
        profile['id'] is! String ||
        profile['name'] is! String ||
        profile['phone'] is! String ||
        profile['email'] is! String ||
        profile['terms_version'] is! String ||
        profile['privacy_version'] is! String) {
      throw CustomerApiException('Sesi Google tidak valid');
    }
    final user = CustomerUser.fromJson(profile);
    if (!completeGoogleProfile(user) ||
        user.email.trim().toLowerCase() != email.trim().toLowerCase()) {
      throw CustomerApiException('Verifikasi Google belum lengkap');
    }
    await _persistSession(token: token, user: user, generation: generation);
    _guard(generation + 1);
    return (token: token, user: user);
  }

  Future<CustomerUser> getMe() async {
    final generation = _generation;
    final data = await _requestJson('GET', '/v1/auth/me');
    final user = CustomerUser.fromJson(
      data['user'] as Map<String, dynamic>? ?? {},
    );
    await _persistSession(user: user, generation: generation);
    return user;
  }

  Future<CustomerUser> updateProfile({
    String? name,
    String? phone,
    String? email,
    String? avatarUrl,
    String? currentPassword,
  }) async {
    final generation = _generation;
    final body = <String, dynamic>{};
    if (phone != null && email != null) {
      throw CustomerApiException('Ubah satu kontak per permintaan');
    }
    if (phone != null || email != null) {
      body['verification_token'] = _proof(
        'UPDATE_CONTACT',
        phone != null ? 'WHATSAPP' : 'EMAIL',
        phone ?? email!,
      );
    }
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
    await _persistSession(user: user, generation: generation);
    return user;
  }

  Future<bool> verifyPassword(String password) async {
    try {
      final data = await _requestJson(
        'POST',
        '/v1/auth/verify-password',
        body: {'password': password},
      );
      return data['verified'] == true;
    } on CustomerApiException catch (error) {
      if (error.statusCode == 401 && error.message == _wrongCurrentPassword) {
        return false;
      }
      rethrow;
    }
  }

  static const _pushDevicePath = '/v1/auth/push-device';

  Future<void> provisionPushDevice(String key) async {
    await _requestJson('POST', _pushDevicePath, body: {'device_key': key});
  }

  Future<void> registerPushDevice(
    String key,
    int revision,
    String token,
  ) async {
    await _requestJson(
      'PUT',
      _pushDevicePath,
      body: {'device_key': key, 'revision': revision, 'token': token},
    );
  }

  Future<void> revokePushDevice(String key, int revision) async {
    // The installation key can only revoke; no old account token is retained.
    await _requestJson(
      'POST',
      '$_pushDevicePath/revoke',
      authenticated: false,
      body: {'device_key': key, 'revision': revision},
    );
  }

  Future<CustomerOrder> readPushOrder(String orderId) async {
    final generation = _generation;
    final owner = _userId;
    if (!hasSession) throw CustomerApiException('Sesi customer diperlukan');
    final data = await _requestJson(
      'GET',
      '/v1/orders/${Uri.encodeComponent(orderId)}',
    );
    _guard(generation);
    final raw = data['order'] as Map<String, dynamic>? ?? data;
    if (raw['id'] != orderId || raw['customer_id'] != owner) {
      throw CustomerApiException('Pemilik pesanan tidak cocok');
    }
    return CustomerOrder.fromJson({
      ...raw,
      if (raw['qris'] == null && data['qris'] != null) 'qris': data['qris'],
    });
  }

  // The legacy push caller cannot bind a delivery token to a revocable device
  // registration. Do not write it to the user profile.
  Future<bool> updateFcmToken(String _) async => false;

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) => updatePassword(
    currentPassword: currentPassword,
    newPassword: newPassword,
  );

  Future<void> updatePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final generation = _generation;
    await _requestJson(
      'PATCH',
      '/v1/auth/password',
      body: {'current_password': currentPassword, 'new_password': newPassword},
    );
    _guard(generation);
    _hasPassword = true;
    await _save();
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
    await _requestJson(
      'DELETE',
      '/v1/auth/addresses/${Uri.encodeComponent(id)}',
    );
  }

  final _pendingOtp = <(String, String, String), Object>{};
  static final _otpCode = RegExp(r'^[0-9]{6}$');

  String _contact(String target) {
    final value = target.trim().toLowerCase();
    return value.contains('@')
        ? value
        : value
              .replaceAll(RegExp(r'[+ -]'), '')
              .replaceFirst(RegExp('^0'), '62');
  }

  (String, String, String) _otpScope(
    String purpose,
    String channel,
    String target,
  ) {
    final intent = purpose.trim().toUpperCase();
    final via = channel.trim().toUpperCase();
    final valid = switch (via) {
      'EMAIL' => isValidCustomerEmail(target),
      'WHATSAPP' => isValidCustomerPhone(target),
      _ => false,
    };
    if (!valid ||
        !const {
          'REGISTER',
          'RESET_PASSWORD',
          'UPDATE_CONTACT',
        }.contains(intent)) {
      throw CustomerApiException('Tujuan OTP tidak valid');
    }
    return (intent, via, _contact(target));
  }

  String _proof(String purpose, String channel, String target) {
    final token = _proofs.remove(_otpScope(purpose, channel, target));
    if (token == null) throw CustomerApiException('Ulangi verifikasi kontak');
    return token;
  }

  Future<Map<String, dynamic>> sendOtp({
    required String target,
    String channel = 'WHATSAPP',
    String purpose = 'REGISTER',
  }) async {
    final data = await _requestOtp(target, channel, purpose);
    if (data == null) {
      throw CustomerApiException('Pengiriman OTP tidak tersedia');
    }
    return data;
  }

  Future<bool> verifyOtp({
    required String target,
    String channel = 'WHATSAPP',
    String purpose = 'REGISTER',
    required String code,
  }) async => await _requestOtp(target, channel, purpose, code: code) != null;

  Future<Map<String, dynamic>?> _requestOtp(
    String target,
    String channel,
    String purpose, {
    String? code,
  }) async {
    // The current /v1/auth/otp contract is simulation-only, including verify
    // (which returns a proof, not a simulation flag).
    if (!CustomerEnvironment.qa) return null;
    final generation = _generation;
    final key = _otpScope(purpose, channel, target);
    final (intent, via, canonical) = key;
    final authenticated = intent == 'UPDATE_CONTACT';
    _proofs.remove(key);
    // A late verify must not restore a proof invalidated by a newer resend.
    final request = Object();
    _pendingOtp[key] = request;
    try {
      if (code != null && !_otpCode.hasMatch(code)) return null;
      if (authenticated) {
        if (!_restored) await restoreSession();
        _guard(generation);
        if (!hasSession || _pendingOtp[key] != request) return null;
      }
      final data = await _requestJson(
        'POST',
        code == null ? '/v1/auth/otp/send' : '/v1/auth/otp/verify',
        authenticated: authenticated,
        body: {
          'target': target,
          'channel': via,
          'purpose': intent,
          'code': ?code,
        },
      );
      _guard(generation);
      if (_pendingOtp[key] != request ||
          data['success'] != true ||
          data['error'] != null ||
          data['target'] != canonical ||
          data['channel'] != via ||
          data['purpose'] != intent) {
        return null;
      }
      if (code == null) {
        final simulatedCode = data['simulated_code'];
        if (data['simulated'] != true ||
            data['provider_used'] != 'simulated_local' ||
            simulatedCode is! String ||
            !_otpCode.hasMatch(simulatedCode)) {
          return null;
        }
      } else {
        final proof = data['verification_token'];
        if (data['verified'] != true ||
            proof is! String ||
            proof.isEmpty ||
            RegExp(r'\s').hasMatch(proof)) {
          return null;
        }
        _proofs[key] = proof;
      }
      return data;
    } finally {
      if (_pendingOtp[key] == request) _pendingOtp.remove(key);
    }
  }

  Future<void> resetPassword({
    required String target,
    required String channel,
    required String newPassword,
  }) async {
    final generation = _generation;
    final data = await _requestJson(
      'POST',
      '/v1/auth/reset-password',
      expectedStatus: 200,
      authenticated: false,
      body: {
        'target': target,
        'channel': channel,
        'new_password': newPassword,
        'verification_token': _proof('RESET_PASSWORD', channel, target),
      },
    );
    _guard(generation);
    if (data['success'] != true ||
        data['updated'] != true ||
        data['error'] != null) {
      throw CustomerApiException('Perubahan kata sandi belum dikonfirmasi.');
    }
    await logout();
  }

  Future<Map<String, dynamic>> getAppVersion({String app = 'customer'}) async {
    if (!CustomerEnvironment.production && clientOverride == null) {
      throw CustomerApiException('Pembaruan aplikasi belum dapat diperiksa.');
    }
    return _requestJson(
      'GET',
      Uri(path: '/v1/app-version', queryParameters: {'app': app}).toString(),
      authenticated: false,
    );
  }

  Future<String> uploadFile(
    String filePath, {
    String category = 'profil',
  }) async {
    final generation = _generation;
    final token = await getToken();
    _guard(generation);
    if (!hasSession || _envBaseUrl.isEmpty) {
      throw CustomerApiException('Masuk untuk mengunggah berkas');
    }
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('$_envBaseUrl/v1/upload'),
    )..followRedirects = false;
    req.fields['category'] = category;
    req.headers['Authorization'] = 'Bearer $token';
    req.files.add(await http.MultipartFile.fromPath('file', filePath));
    _guard(generation);
    final client = clientOverride ?? http.Client();
    final owned = clientOverride == null;
    if (owned) _pendingClients.add(client);
    try {
      await checkEnvironment(client);
      _guard(generation);
      final res = await client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(_uploadTimeout);
      _guard(generation);
      final data = _decodeJson(res);
      final url = (data['url'] ?? data['full_url'] ?? '').toString();
      if (category == 'profil') {
        if (resolvePrivateMediaUri(url) == null) {
          throw CustomerApiException('Foto profil tidak valid');
        }
        _avatarUrl = url;
        await _save();
      }
      return url;
    } finally {
      if (owned && _pendingClients.remove(client)) client.close();
    }
  }
}
