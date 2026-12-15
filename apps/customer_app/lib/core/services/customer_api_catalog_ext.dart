part of 'customer_api_service.dart';

extension CustomerApiCatalogExt on CustomerApiService {
  Future<List<PublicStore>> getStores() async {
    final data = await _requestJson('GET', '/v1/stores');
    final raw = data['stores'] as List? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(PublicStore.fromJson)
        .toList();
  }

  Future<PublicStore> getStoreDetail(String storeId) async {
    final data = await _requestJson('GET', '/v1/stores/$storeId');
    final map = data['store'] as Map<String, dynamic>? ?? data;
    return PublicStore.fromJson(map);
  }

  Future<List<PublicMenuItem>> getPublicMenus({
    String? query,
    String? category,
    String? storeId,
  }) async {
    final params = <String, String>{};
    if (query != null && query.trim().isNotEmpty) params['q'] = query.trim();
    if (category != null && category.trim().isNotEmpty) {
      params['category'] = category.trim();
    }
    if (storeId != null && storeId.trim().isNotEmpty) {
      params['store_id'] = storeId.trim();
    }
    final q = Uri(queryParameters: params).query;
    final path = q.isNotEmpty ? '/v1/menus?$q' : '/v1/menus';
    final data = await _requestJson('GET', path);
    final raw = data['menus'] as List? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(PublicMenuItem.fromJson)
        .toList();
  }

  Future<List<PromotionItem>> getPromotions() async {
    final data = await _requestJson('GET', '/v1/promotions');
    final raw = data['promotions'] as List? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(PromotionItem.fromJson)
        .toList();
  }

  Future<List<TourismDestination>> getTourismDestinations() async {
    final data = await _requestJson('GET', '/v1/tourism');
    final raw = (data['destinations'] ?? data['tourism']) as List? ?? const [];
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

  Future<void> syncGuestFavoritesToServer() async {
    if (!hasSession || _isSyncingGuestFavorites) return;
    _isSyncingGuestFavorites = true;
    try {
      final guestItems = await _loadGuestFavoritesRaw();
      if (guestItems.isEmpty) return;

      final remaining = <Map<String, dynamic>>[];
      var syncedAny = false;
      for (final item in guestItems) {
        final tType =
            (item['target_type'] ?? 'MENU').toString().trim().toUpperCase();
        final sId = (item['store_id'] ?? '').toString().trim();
        final mId = (item['menu_id'] ?? '').toString().trim();
        if (tType.isEmpty || (sId.isEmpty && mId.isEmpty)) continue;

        final body = <String, dynamic>{'target_type': tType};
        if (_userId != null && _userId!.isNotEmpty) body['user_id'] = _userId;
        if (sId.isNotEmpty) body['store_id'] = sId;
        if (mId.isNotEmpty) body['menu_id'] = mId;

        try {
          await _requestJson('POST', '/v1/favorites', body: body);
          syncedAny = true;
        } catch (_) {
          remaining.add(item);
        }
      }
      await _saveGuestFavoritesRaw(remaining);
      if (syncedAny) {
        CustomerApiService.favoriteChangeNotifier.value++;
      }
    } finally {
      _isSyncingGuestFavorites = false;
    }
  }

  Future<List<UserFavorite>> getFavorites({String? userId}) async {
    await getToken();
    final uid = userId ?? _userId;
    if (!hasSession && (uid == null || uid.isEmpty)) {
      final guestItems = await _loadGuestFavoritesRaw();
      return guestItems.map(UserFavorite.fromJson).toList();
    }
    if (hasSession) {
      await syncGuestFavoritesToServer();
    }
    final path = (uid != null && uid.isNotEmpty)
        ? '/v1/favorites?user_id=$uid'
        : '/v1/favorites';
    final data = await _requestJson('GET', path);
    final raw = data['favorites'] as List? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(UserFavorite.fromJson)
        .toList();
  }

  Future<Map<String, dynamic>> addFavorite({
    required String targetType,
    String? storeId,
    String? menuId,
  }) async {
    await getToken();
    final tType = targetType.trim().toUpperCase();
    final sId = (storeId ?? '').trim();
    final mId = (menuId ?? '').trim();

    if (!hasSession) {
      final items = await _loadGuestFavoritesRaw();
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
    await getToken();
    if (!hasSession || favoriteId.startsWith('guest_')) {
      final items = await _loadGuestFavoritesRaw();
      items.removeWhere((e) => (e['id'] ?? '').toString() == favoriteId);
      await _saveGuestFavoritesRaw(items);
      CustomerApiService.favoriteChangeNotifier.value++;
      return;
    }
    await _requestJson('DELETE', '/v1/favorites/$favoriteId');
    CustomerApiService.favoriteChangeNotifier.value++;
  }
}

