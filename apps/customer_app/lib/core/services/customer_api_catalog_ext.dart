part of 'customer_api_service.dart';

extension CustomerApiCatalogExt on CustomerApiService {
  List<Map<String, dynamic>> _catalogRecords(dynamic raw) {
    if (raw is! List || raw.any((entry) => entry is! Map<String, dynamic>)) {
      throw CustomerApiException('Respons katalog tidak lengkap.');
    }
    return raw.cast<Map<String, dynamic>>();
  }

  Future<List<PublicStore>> getStores() async {
    final data = await _requestJson('GET', '/v1/stores', authenticated: false);
    final raw = _catalogRecords(data['stores']);
    return raw
        .whereType<Map<String, dynamic>>()
        .map(PublicStore.fromJson)
        .toList();
  }

  Future<PublicStore> getStoreDetail(String storeId) async {
    final data = await _requestJson(
      'GET',
      '/v1/stores/$storeId',
      authenticated: false,
    );
    final map = data['store'] as Map<String, dynamic>? ?? data;
    _catalogRecords(map['menus']);
    return PublicStore.fromJson(map);
  }

  Future<List<PublicMenuItem>> getPublicMenus({
    String? query,
    String? category,
    String? storeId,
    List<String> ids = const [],
    bool weekly = false,
  }) async {
    final params = <String, String>{
      if (weekly) 'sort': 'weekly',
      if (ids.isNotEmpty) 'ids': ids.join(','),
    };
    if (query != null && query.trim().isNotEmpty) params['q'] = query.trim();
    if (category != null && category.trim().isNotEmpty) {
      params['category'] = category.trim();
    }
    if (storeId != null && storeId.trim().isNotEmpty) {
      params['store_id'] = storeId.trim();
    }
    final q = Uri(queryParameters: params).query;
    final path = q.isNotEmpty ? '/v1/menus?$q' : '/v1/menus';
    final data = await _requestJson('GET', path, authenticated: false);
    final raw = _catalogRecords(data['menus']);
    return raw
        .whereType<Map<String, dynamic>>()
        .map(PublicMenuItem.fromJson)
        .toList();
  }

  Future<String> getHomeBannerUrl() async {
    final data = await _requestJson(
      'GET',
      '/v1/media/platform/beranda',
      authenticated: false,
    );
    final imageUrl = data['image_url'];
    if (imageUrl is! String) {
      throw CustomerApiException('Respons banner tidak lengkap.');
    }
    return imageUrl.trim();
  }

  Future<List<PromotionItem>> getPromotions() async {
    final data = await _requestJson(
      'GET',
      '/v1/promotions',
      authenticated: false,
    );
    final raw = _catalogRecords(data['promotions']);
    return raw
        .whereType<Map<String, dynamic>>()
        .map(PromotionItem.fromJson)
        .toList();
  }

  Future<List<TourismDestination>> getTourismDestinations() async {
    final data = await _requestJson('GET', '/v1/tourism', authenticated: false);
    final raw = _catalogRecords((data['destinations'] ?? data['tourism']));
    return raw
        .whereType<Map<String, dynamic>>()
        .map(TourismDestination.fromJson)
        .toList();
  }

  Future<List<Map<String, dynamic>>> _loadGuestFavoritesRaw() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(CustomerApiService._kGuestFavoritesKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveGuestFavoritesRaw(List<Map<String, dynamic>> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        CustomerApiService._kGuestFavoritesKey,
        jsonEncode(items),
      );
    } catch (_) {}
  }

  Future<List<UserFavorite>> getFavorites({String? userId}) async {
    final generation = sessionGeneration;
    await getToken();
    _guard(generation);
    final uid = _userId;
    if (!hasSession && (uid == null || uid.isEmpty)) {
      final guestItems = await _loadGuestFavoritesRaw();
      _guard(generation);
      return guestItems.map(UserFavorite.fromJson).toList();
    }

    final path = (uid != null && uid.isNotEmpty)
        ? '/v1/favorites?user_id=$uid'
        : '/v1/favorites';
    final data = await _requestJson('GET', path);
    return _catalogRecords(data['favorites'])
        .map(UserFavorite.fromJson)
        .toList();
  }

  Future<Map<String, dynamic>> addFavorite({
    required String targetType,
    String? storeId,
    String? menuId,
  }) async {
    final generation = sessionGeneration;
    await getToken();
    _guard(generation);
    final tType = targetType.trim().toUpperCase();
    final sId = (storeId ?? '').trim();
    final mId = (menuId ?? '').trim();

    if (!hasSession) {
      final items = await _loadGuestFavoritesRaw();
      _guard(generation);
      final existing = items.cast<Map<String, dynamic>?>().firstWhere(
        (e) =>
            e != null &&
            (e['target_type'] ?? '').toString().toUpperCase() == tType &&
            (e['store_id'] ?? '').toString() == sId &&
            (e['menu_id'] ?? '').toString() == mId,
        orElse: () => null,
      );
      if (existing != null) {
        return {'id': existing['id'], 'duplicate': true, 'guest': true};
      }
      final keyPart = mId.isNotEmpty ? mId : sId;
      final id = 'guest_${tType}_$keyPart';
      items.insert(0, {
        'id': id,
        'user_id': 'guest',
        'target_type': tType,
        'store_id': sId,
        'menu_id': mId,
        'created_at': DateTime.now().toIso8601String(),
      });
      await _saveGuestFavoritesRaw(items);
      CustomerApiService.favoriteChangeNotifier.value++;
      return {'id': id, 'target_type': tType, 'guest': true};
    }

    final body = <String, dynamic>{'target_type': tType};
    if (_userId != null && _userId!.isNotEmpty) body['user_id'] = _userId;
    if (sId.isNotEmpty) body['store_id'] = sId;
    if (mId.isNotEmpty) body['menu_id'] = mId;
    final res = await _requestJson('POST', '/v1/favorites', body: body);
    CustomerApiService.favoriteChangeNotifier.value++;
    return res;
  }

  Future<void> deleteFavorite(String favoriteId) async {
    final generation = sessionGeneration;
    await getToken();
    _guard(generation);
    if (!hasSession || favoriteId.startsWith('guest_')) {
      final items = await _loadGuestFavoritesRaw();
      _guard(generation);
      items.removeWhere((e) => (e['id'] ?? '').toString() == favoriteId);
      await _saveGuestFavoritesRaw(items);
      CustomerApiService.favoriteChangeNotifier.value++;
      return;
    }
    await _requestJson('DELETE', '/v1/favorites/$favoriteId');
    CustomerApiService.favoriteChangeNotifier.value++;
  }
}
