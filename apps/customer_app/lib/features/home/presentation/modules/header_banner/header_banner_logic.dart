import 'package:rideon/core/services/customer_api_service.dart';

/// Logika & state management untuk Header Banner Beranda.
class HeaderBannerLogic {
  static String? resolvePhotoUrl({String? explicitUrl}) {
    final api = CustomerApiService();
    if (explicitUrl != null && explicitUrl.trim().isNotEmpty) {
      final trimmed = explicitUrl.trim();
      if (trimmed.startsWith('/uploads/') || trimmed.startsWith('uploads/')) {
        return api.resolveUrl(trimmed.startsWith('/') ? trimmed : '/$trimmed');
      }
      return trimmed;
    }
    final cachedAvatar = (api.cachedAvatarUrl ?? '').trim();
    if (cachedAvatar.isNotEmpty) {
      if (cachedAvatar.startsWith('/uploads/') ||
          cachedAvatar.startsWith('uploads/')) {
        return api.resolveUrl(
          cachedAvatar.startsWith('/') ? cachedAvatar : '/$cachedAvatar',
        );
      }
      return cachedAvatar;
    }
    return null;
  }

  static String? resolveUserName({String? explicitName}) {
    if (explicitName != null && explicitName.trim().isNotEmpty) {
      return explicitName.trim();
    }
    final cachedName = (CustomerApiService().cachedUserName ?? '').trim();
    if (cachedName.isNotEmpty) return cachedName;
    return null;
  }

  static bool checkIsLoggedIn({bool? explicitStatus}) {
    if (explicitStatus != null) return explicitStatus;
    if (CustomerApiService().hasSession) return true;
    return false;
  }
}
