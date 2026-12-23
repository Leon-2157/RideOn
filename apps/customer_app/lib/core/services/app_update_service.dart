import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/app_colors.dart';
import 'customer_api_service.dart';

/// Checks `/v1/app-version?app=customer` on app entry and greets the user
/// with an update prompt whenever a newer build is available.
class AppUpdateService {
  static final AppUpdateService _instance = AppUpdateService._();
  factory AppUpdateService() => _instance;
  AppUpdateService._();

  DateTime? _lastCheckAt;
  bool _isDialogShowing = false;
  static const Duration _recheckCooldown = Duration(seconds: 15);

  @visibleForTesting
  void resetForTest() {
    _lastCheckAt = null;
    _isDialogShowing = false;
  }

  /// Checks the backend version config (with a short cooldown) and shows a
  /// modal update dialog if [latestBuild] or [minBuild] exceeds the installed build.
  Future<void> checkAndPromptUpdate(BuildContext context, {bool force = false}) async {
    if (_isDialogShowing) return;
    final now = DateTime.now();
    if (!force &&
        _lastCheckAt != null &&
        now.difference(_lastCheckAt!) < _recheckCooldown) {
      return;
    }
    final api = CustomerApiService();
    if (CustomerApiService.enableLocalFallback && api.clientOverride == null) {
      return;
    }
    _lastCheckAt = now;

    try {
      int currentBuild = 1;
      try {
        final info = await PackageInfo.fromPlatform();
        currentBuild = int.tryParse(info.buildNumber) ?? 1;
      } catch (_) {
        // Fallback to build 1 if platform channel is unavailable (e.g. tests).
      }

      final data = await api.getAppVersion(app: 'customer');

      final minBuild = _asInt(data['min_build'], 1);
      final latestBuild = _asInt(data['latest_build'], minBuild);
      final latestVersion = (data['latest_version'] ?? '1.0.0').toString();
      final updateUrl = (data['update_url'] ??
              'https://play.google.com/store/apps/details?id=com.rideon.customer')
          .toString()
          .trim();
      final message = (data['message'] ??
              'Pembaruan aplikasi RideOn tersedia untuk pengalaman yang lebih baik.')
          .toString()
          .trim();

      final isForceUpdate = currentBuild < minBuild;
      final isUpdateAvailable = isForceUpdate || currentBuild < latestBuild;

      if (!isUpdateAvailable || !context.mounted) return;

      _isDialogShowing = true;
      await showDialog<void>(
        context: context,
        barrierDismissible: !isForceUpdate,
        builder: (dialogContext) => _AppUpdateDialog(
          latestVersion: latestVersion,
          latestBuild: latestBuild,
          message: message,
          updateUrl: updateUrl,
          isForceUpdate: isForceUpdate,
        ),
      );
      _isDialogShowing = false;
    } catch (_) {
      // Never block app usage if version check fails or times out; allow retry.
      _lastCheckAt = null;
      _isDialogShowing = false;
    }
  }

  static int _asInt(dynamic value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }
}

class _AppUpdateDialog extends StatelessWidget {
  final String latestVersion;
  final int latestBuild;
  final String message;
  final String updateUrl;
  final bool isForceUpdate;

  const _AppUpdateDialog({
    required this.latestVersion,
    required this.latestBuild,
    required this.message,
    required this.updateUrl,
    required this.isForceUpdate,
  });

  Future<void> _openUpdateUrl(BuildContext context) async {
    final uri = Uri.tryParse(updateUrl);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tidak dapat membuka tautan pembaruan.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !isForceUpdate,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: AppColors.white,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: [AppColors.primary, AppColors.secondary],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.25),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.system_update_rounded,
                  color: AppColors.white,
                  size: 34,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                isForceUpdate ? 'Pembaruan Wajib' : 'Update Tersedia',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: AppColors.dark,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.secondary.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Versi $latestVersion ($latestBuild)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => _openUpdateUrl(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Update Sekarang',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (!isForceUpdate) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 42,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textMuted,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Nanti',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
