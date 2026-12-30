part of 'customer_api_service.dart';

extension CustomerApiCatalogExt on CustomerApiService {
  List<Map<String, dynamic>>? _decodeCachedList(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return null;
    }
  }

  void _persistCacheList(String key, List<dynamic> rawList) {
    if (clientOverride != null) return;
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(key, jsonEncode(rawList));
      } catch (_) {}
    }());
  }

  /// Hydrates in-memory catalog caches from disk so Home & FlexFood render in 0ms.
  Future<void> restoreCatalogCache() async {
    if (clientOverride != null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final menusRaw = _decodeCachedList(
        prefs.getString(CustomerApiService._kCacheMenusKey),
      );
      if (menusRaw != null) {
        _cachedMenus = menusRaw.map(PublicMenuItem.fromJson).toList();
      }
      final storesRaw = _decodeCachedList(
        prefs.getString(CustomerApiService._kCacheStoresKey),
      );
      if (storesRaw != null) {
        _cachedStores = storesRaw.map(PublicStore.fromJson).toList();
      }
      final promosRaw = _decodeCachedList(
        prefs.getString(CustomerApiService._kCachePromosKey),
      );
      if (promosRaw != null) {
        _cachedPromotions = promosRaw.map(PromotionItem.fromJson).toList();
      }
      final tourismRaw = _decodeCachedList(
        prefs.getString(CustomerApiService._kCacheTourismKey),
      );
      if (tourismRaw != null) {
        _cachedTourism = tourismRaw.map(TourismDestination.fromJson).toList();
      }
      final favsRaw = _decodeCachedList(
        prefs.getString(CustomerApiService._kCacheFavoritesKey),
      );
      if (favsRaw != null) {
        _cachedFavorites = favsRaw.map(UserFavorite.fromJson).toList();
      }
    } catch (_) {}
  }

  /// Warms TLS connection and refreshes Home/FlexFood catalogs in parallel during Splash.
  Future<void> prefetchHomeCatalog({
    void Function(List<PublicMenuItem>)? onMenusReady,
  }) async {
    if (CustomerApiService.enableLocalFallback || clientOverride != null) {
      return;
    }
    await Future.wait<void>([
      getPublicMenus().then<void>((menus) {
        onMenusReady?.call(menus);
      }, onError: (_) {}),
      getStores().then((_) {}, onError: (_) {}),
      getPromotions().then((_) {}, onError: (_) {}),
      getTourismDestinations().then((_) {}, onError: (_) {}),
      getFavorites().then((_) {}, onError: (_) {}),
    ]);
  }

  Future<List<PublicStore>> getStores() {
    final inflight = _inflightStores;
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final data = await _requestJson('GET', '/v1/stores');
        final raw = data['stores'] as List? ?? const [];
        final list = raw
            .whereType<Map<String, dynamic>>()
            .map(PublicStore.fromJson)
            .toList();
        _cachedStores = list;
        _persistCacheList(CustomerApiService._kCacheStoresKey, raw);
        return list;
      } finally {
        _inflightStores = null;
      }
    }();
    _inflightStores = future;
    return future;
  }

  Future<PublicStore> getStoreDetail(String storeId) async {
    final data = await _requestJson('GET', '/v1/stores/$storeId');
    final map = data['store'] as Map<String, dynamic>? ?? data;
    final store = PublicStore.fromJson(map);
    if (storeId.trim().isNotEmpty) {
      _cachedStoreDetails[storeId.trim()] = store;
    }
    if (store.id.isNotEmpty) {
      _cachedStoreDetails[store.id] = store;
    }
    return store;
  }

  Future<Map<String, dynamic>> getMenuReviews(String menuId) =>
      _requestJson('GET', '/v1/menus/reviews?menu_id=${Uri.encodeQueryComponent(menuId)}');

  Future<List<PublicMenuItem>> getPublicMenus({
    String? query,
    String? category,
    String? storeId,
  }) {
    final params = <String, String>{};
    if (query != null && query.trim().isNotEmpty) params['q'] = query.trim();
    if (category != null && category.trim().isNotEmpty) {
      params['category'] = category.trim();
    }
    if (storeId != null && storeId.trim().isNotEmpty) {
      params['store_id'] = storeId.trim();
    }
    final isUnfiltered = params.isEmpty;
    if (isUnfiltered && _inflightAllMenus != null) {
      return _inflightAllMenus!;
    }
    final future = () async {
      try {
        final q = Uri(queryParameters: params).query;
        final path = q.isNotEmpty ? '/v1/menus?$q' : '/v1/menus';
        final data = await _requestJson('GET', path);
        final raw = data['menus'] as List? ?? const [];
        final list = raw
            .whereType<Map<String, dynamic>>()
            .map(PublicMenuItem.fromJson)
            .toList();
        if (isUnfiltered) {
          _cachedMenus = list;
          _persistCacheList(CustomerApiService._kCacheMenusKey, raw);
        }
        return list;
      } finally {
        if (isUnfiltered) _inflightAllMenus = null;
      }
    }();
    if (isUnfiltered) _inflightAllMenus = future;
    return future;
  }

  Future<List<PromotionItem>> getPromotions() {
    final inflight = _inflightPromotions;
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final data = await _requestJson('GET', '/v1/promotions');
        final raw = data['promotions'] as List? ?? const [];
        final list = raw
            .whereType<Map<String, dynamic>>()
            .map(PromotionItem.fromJson)
            .toList();
        _cachedPromotions = list;
        _persistCacheList(CustomerApiService._kCachePromosKey, raw);
        return list;
      } finally {
        _inflightPromotions = null;
      }
    }();
    _inflightPromotions = future;
    return future;
  }

  Future<List<TourismDestination>> getTourismDestinations() {
    final inflight = _inflightTourism;
    if (inflight != null) return inflight;
    final future = () async {
      try {
        final data = await _requestJson('GET', '/v1/tourism');
        final raw =
            (data['destinations'] ?? data['tourism']) as List? ?? const [];
        final list = raw
            .whereType<Map<String, dynamic>>()
            .map(TourismDestination.fromJson)
            .toList();
        _cachedTourism = list;
        _persistCacheList(CustomerApiService._kCacheTourismKey, raw);
        return list;
      } finally {
        _inflightTourism = null;
      }
    }();
    _inflightTourism = future;
    return future;
  }

  Future<List<TourismDestination>> getNearbyTourism({
    required double lat,
    required double lng,
    String query = '',
    double radiusKm = 25,
    int limit = 10,
  }) async {
    final params = <String, String>{
      'lat': lat.toStringAsFixed(5),
      'lng': lng.toStringAsFixed(5),
      'radius_km': radiusKm.toStringAsFixed(0),
      'limit': limit.toString(),
      if (query.trim().isNotEmpty) 'q': query.trim(),
    };
    final qs = Uri(queryParameters: params).query;
    final data = await _requestJson('GET', '/v1/tourism/nearby?$qs');
    final raw = (data['destinations'] ?? data['tourism']) as List? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(TourismDestination.fromJson)
        .toList();
  }

  Future<String> submitTourismPhoto({
    required String id,
    required String title,
    required String subtitle,
    required String locationLabel,
    required String description,
    required String imageUrl,
    double lat = 0,
    double lng = 0,
  }) async {
    final data = await _requestJson(
      'POST',
      '/v1/tourism/photo-submit',
      body: {
        'id': id,
        'title': title,
        'subtitle': subtitle,
        'location_label': locationLabel,
        'description': description,
        'image_url': imageUrl,
        'lat': lat,
        'lng': lng,
      },
    );
    return (data['image_url'] ?? imageUrl).toString();
  }

  Future<Map<String, dynamic>> getTourismReviews(String placeId) async {
    final pid = placeId.trim();
    if (pid.isEmpty) {
      return {'reviews': const <Map<String, dynamic>>[]};
    }
    final data = await _requestJson(
      'GET',
      '/v1/tourism/reviews?place_id=${Uri.encodeQueryComponent(pid)}',
    );
    return data;
  }

  Future<Map<String, dynamic>> submitTourismReview({
    required String placeId,
    required int rating,
    required String comment,
    String photoUrl = '',
  }) async {
    final data = await _requestJson(
      'POST',
      '/v1/tourism/reviews',
      body: {
        'place_id': placeId.trim(),
        'rating': rating,
        'comment': comment.trim(),
        if (photoUrl.trim().isNotEmpty) 'photo_url': photoUrl.trim(),
      },
    );
    return (data['review'] as Map<String, dynamic>?) ?? data;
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

  Future<List<UserFavorite>> getFavorites({String? userId}) {
    final isDefaultUser = userId == null || userId.isEmpty;
    if (isDefaultUser && _inflightFavorites != null) {
      return _inflightFavorites!;
    }
    final future = () async {
      try {
        await getToken();
        final uid = userId ?? _userId;
        if (!hasSession && (uid == null || uid.isEmpty)) {
          final guestItems = await _loadGuestFavoritesRaw();
          final list = guestItems.map(UserFavorite.fromJson).toList();
          if (isDefaultUser) _cachedFavorites = list;
          return list;
        }
        if (hasSession) {
          await syncGuestFavoritesToServer();
        }
        final path = (uid != null && uid.isNotEmpty)
            ? '/v1/favorites?user_id=$uid'
            : '/v1/favorites';
        final data = await _requestJson('GET', path);
        final raw = data['favorites'] as List? ?? const [];
        final list = raw
            .whereType<Map<String, dynamic>>()
            .map(UserFavorite.fromJson)
            .toList();
        if (isDefaultUser) {
          _cachedFavorites = list;
          _persistCacheList(CustomerApiService._kCacheFavoritesKey, raw);
        }
        return list;
      } finally {
        if (isDefaultUser) _inflightFavorites = null;
      }
    }();
    if (isDefaultUser) _inflightFavorites = future;
    return future;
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

