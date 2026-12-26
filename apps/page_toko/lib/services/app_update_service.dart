import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../theme/app_colors.dart';
import 'toko_api_service.dart';

/// Checks `/v1/app-version?app=toko` on app entry and downloads/installs
/// APK updates directly inside the app whenever a newer build is available.
class AppUpdateService {
  static final AppUpdateService _instance = AppUpdateService._();
  factory AppUpdateService() => _instance;
  AppUpdateService._();

  static const MethodChannel _updaterChannel =
      MethodChannel('com.rideon/app_updater');

  DateTime? _lastCheckAt;
  int? _dismissedBuild;
  bool _isDialogShowing = false;
  static const Duration _recheckCooldown = Duration(minutes: 5);

  @visibleForTesting
  void resetForTest() {
    _lastCheckAt = null;
    _dismissedBuild = null;
    _isDialogShowing = false;
  }

  /// Checks the backend version config and shows a modal update dialog only when
  /// [latestBuild] or [minBuild] exceeds the installed build.
  Future<void> checkAndPromptUpdate(BuildContext context, {bool force = false}) async {
    if (_isDialogShowing) return;
    final now = DateTime.now();
    if (!force &&
        _lastCheckAt != null &&
        now.difference(_lastCheckAt!) < _recheckCooldown) {
      return;
    }
    final api = TokoApiService();
    if ((TokoApiService.enableLocalFallback ||
            Platform.environment.containsKey('FLUTTER_TEST')) &&
        api.clientOverride == null) {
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

      String? abi;
      if (Platform.isAndroid) {
        try {
          abi = await _updaterChannel.invokeMethod<String>('getDeviceAbi');
        } catch (_) {}
      }

      final data = await api.getAppVersion(
        app: 'toko',
        build: currentBuild,
        abi: abi,
      );

      final minBuild = _asInt(data['min_build'], 1);
      final latestBuild = _asInt(data['latest_build'], minBuild);
      final latestVersion = (data['latest_version'] ?? '1.0.0').toString();
      final updateUrl = (data['update_url'] ?? '').toString().trim();
      final patchUrl = (data['patch_url'] ?? '').toString().trim();
      final patchFromBuild = _asInt(data['patch_from_build'], 0);
      final patchSize = _asInt(data['patch_size'], 0);
      final targetSha256 = (data['target_sha256'] ?? '').toString().trim();
      final message = (data['message'] ??
              'Pembaruan aplikasi RideOn Toko tersedia untuk pengalaman yang lebih baik.')
          .toString()
          .trim();

      final isForceUpdate = currentBuild < minBuild;
      final isUpdateAvailable = isForceUpdate || currentBuild < latestBuild;

      if (!isUpdateAvailable || !context.mounted) return;
      if (!force && !isForceUpdate && _dismissedBuild == latestBuild) return;

      _isDialogShowing = true;
      final dismissed = await showDialog<bool>(
        context: context,
        barrierDismissible: !isForceUpdate,
        builder: (dialogContext) => _AppUpdateDialog(
          latestVersion: latestVersion,
          latestBuild: latestBuild,
          currentBuild: currentBuild,
          message: message,
          updateUrl: updateUrl,
          patchUrl: patchUrl,
          patchFromBuild: patchFromBuild,
          patchSize: patchSize,
          targetSha256: targetSha256,
          isForceUpdate: isForceUpdate,
          updaterChannel: _updaterChannel,
        ),
      );
      if (dismissed == true && !isForceUpdate) {
        _dismissedBuild = latestBuild;
      }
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

class _AppUpdateDialog extends StatefulWidget {
  final String latestVersion;
  final int latestBuild;
  final int currentBuild;
  final String message;
  final String updateUrl;
  final String patchUrl;
  final int patchFromBuild;
  final int patchSize;
  final String targetSha256;
  final bool isForceUpdate;
  final MethodChannel updaterChannel;

  const _AppUpdateDialog({
    required this.latestVersion,
    required this.latestBuild,
    required this.currentBuild,
    required this.message,
    required this.updateUrl,
    this.patchUrl = '',
    this.patchFromBuild = 0,
    this.patchSize = 0,
    this.targetSha256 = '',
    required this.isForceUpdate,
    required this.updaterChannel,
  });

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  bool _isDownloading = false;
  double? _progress;
  String? _statusText;
  String? _errorText;
  String? _downloadedApkPath;
  http.Client? _httpClient;

  @override
  void dispose() {
    _httpClient?.close();
    super.dispose();
  }

  Future<void> _startUpdate() async {
    if (_isDownloading) return;

    final uri = Uri.tryParse(widget.updateUrl);
    if (uri == null || widget.updateUrl.isEmpty) {
      setState(() => _errorText = 'Tautan pembaruan tidak valid.');
      return;
    }

    if (_downloadedApkPath != null && File(_downloadedApkPath!).existsSync()) {
      await _installApk(_downloadedApkPath!);
      return;
    }

    final isApk = uri.path.toLowerCase().endsWith('.apk');
    if (!isApk || !Platform.isAndroid) {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched && mounted) {
        setState(() => _errorText = 'Tidak dapat membuka tautan pembaruan.');
      }
      return;
    }

    setState(() {
      _isDownloading = true;
      _progress = 0;
      _errorText = null;
      _statusText = 'Menyiapkan unduhan...';
    });

    IOSink? sink;
    try {
      final targetPath = await widget.updaterChannel.invokeMethod<String>(
        'getUpdateApkPath',
      );
      if (targetPath == null || targetPath.isEmpty) {
        throw Exception('Gagal menyiapkan direktori unduhan.');
      }
      final apkFile = File(targetPath);
      if (!apkFile.parent.existsSync()) {
        apkFile.parent.createSync(recursive: true);
      }
      if (apkFile.existsSync()) {
        apkFile.deleteSync();
      }

      final canTryPatch = widget.patchUrl.isNotEmpty &&
          (widget.patchFromBuild <= 0 ||
              widget.currentBuild == widget.patchFromBuild);
      if (canTryPatch) {
        final patchUri = Uri.tryParse(widget.patchUrl);
        if (patchUri != null) {
          final patched = await _tryDeltaPatch(patchUri, apkFile);
          if (patched) return;
          if (!mounted) return;
          setState(() {
            _progress = 0;
            _statusText = 'Mengunduh APK penuh...';
          });
        }
      }

      final client = http.Client();
      _httpClient = client;
      final request = http.Request('GET', uri);
      final response = await client.send(request);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('Server mengembalikan HTTP ${response.statusCode}');
      }

      final totalBytes = response.contentLength ?? 0;
      int receivedBytes = 0;
      sink = apkFile.openWrite();

      await for (final chunk in response.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (!mounted) {
          await sink.close();
          return;
        }
        if (totalBytes > 0) {
          final pct = (receivedBytes / totalBytes).clamp(0.0, 1.0);
          final recvMb = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          final totalMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
          setState(() {
            _progress = pct;
            _statusText = 'Mengunduh... ${(pct * 100).round()}% ($recvMb / $totalMb MB)';
          });
        } else {
          final recvMb = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          setState(() {
            _progress = null;
            _statusText = 'Mengunduh... $recvMb MB';
          });
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;
      client.close();
      _httpClient = null;

      if (!mounted) return;
      _downloadedApkPath = apkFile.path;
      setState(() {
        _isDownloading = false;
        _progress = 1.0;
        _statusText = 'Unduhan selesai. Membuka pemasang...';
      });
      await _installApk(apkFile.path);
    } catch (e) {
      await sink?.close();
      _httpClient?.close();
      _httpClient = null;
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _errorText = 'Gagal mengunduh pembaruan: $e';
        _statusText = null;
      });
    }
  }

  Future<bool> _tryDeltaPatch(Uri patchUri, File apkFile) async {
    IOSink? sink;
    File? patchFile;
    try {
      final patchPath = await widget.updaterChannel.invokeMethod<String>(
        'getUpdatePatchPath',
      );
      if (patchPath == null || patchPath.isEmpty) return false;
      patchFile = File(patchPath);
      if (!patchFile.parent.existsSync()) {
        patchFile.parent.createSync(recursive: true);
      }
      if (patchFile.existsSync()) patchFile.deleteSync();

      final client = http.Client();
      _httpClient = client;
      final response = await client.send(http.Request('GET', patchUri));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        client.close();
        _httpClient = null;
        return false;
      }

      final totalBytes = response.contentLength ?? widget.patchSize;
      int receivedBytes = 0;
      sink = patchFile.openWrite();
      await for (final chunk in response.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (!mounted) {
          await sink.close();
          return false;
        }
        if (totalBytes > 0) {
          final pct = (receivedBytes / totalBytes).clamp(0.0, 1.0);
          final recvMb = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          final totalMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
          setState(() {
            _progress = pct;
            _statusText =
                'Mengunduh patch hemat... ${(pct * 100).round()}% ($recvMb / $totalMb MB)';
          });
        } else {
          final recvMb = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
          setState(() {
            _progress = null;
            _statusText = 'Mengunduh patch hemat... $recvMb MB';
          });
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;
      client.close();
      _httpClient = null;

      if (!mounted) return false;
      setState(() {
        _progress = null;
        _statusText = 'Menerapkan patch pembaruan...';
      });

      final ok = await widget.updaterChannel.invokeMethod<bool>(
        'applyDeltaPatch',
        {
          'patchPath': patchFile.path,
          'outputPath': apkFile.path,
          if (widget.targetSha256.isNotEmpty)
            'expectedSha256': widget.targetSha256,
        },
      );
      if (patchFile.existsSync()) patchFile.deleteSync();
      if (ok != true || !apkFile.existsSync()) return false;

      if (!mounted) return false;
      _downloadedApkPath = apkFile.path;
      setState(() {
        _isDownloading = false;
        _progress = 1.0;
        _statusText = 'Patch selesai. Membuka pemasang...';
      });
      await _installApk(apkFile.path);
      return true;
    } catch (_) {
      await sink?.close();
      _httpClient?.close();
      _httpClient = null;
      try {
        if (patchFile != null && patchFile.existsSync()) patchFile.deleteSync();
        if (apkFile.existsSync()) apkFile.deleteSync();
      } catch (_) {}
      return false;
    }
  }

  Future<void> _installApk(String apkPath) async {
    try {
      final started = await widget.updaterChannel.invokeMethod<bool>(
        'installApk',
        {'path': apkPath},
      );
      if (!mounted) return;
      if (started == false) {
        setState(() {
          _statusText =
              'Izinkan "Pasang aplikasi tidak dikenal" lalu tekan Pasang Lagi.';
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorText = 'Gagal membuka pemasang: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final buttonLabel = _isDownloading
        ? 'Mengunduh...'
        : (_downloadedApkPath != null ? 'Pasang Pembaruan' : 'Update Sekarang');

    return PopScope(
      canPop: !widget.isForceUpdate && !_isDownloading,
      child: Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        backgroundColor: AppColors.card,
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
                    colors: [AppColors.primary, AppColors.primaryLight],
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
                  color: Colors.white,
                  size: 34,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                widget.isForceUpdate ? 'Pembaruan Wajib' : 'Update Tersedia',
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
                  color: AppColors.primaryLight.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'Versi ${widget.latestVersion} (${widget.latestBuild})',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                widget.message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: AppColors.textSecondary,
                ),
              ),
              if (_isDownloading || _statusText != null) ...[
                const SizedBox(height: 16),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: _progress,
                    minHeight: 8,
                    backgroundColor:
                        AppColors.primaryLight.withValues(alpha: 0.25),
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(AppColors.primary),
                  ),
                ),
                if (_statusText != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _statusText!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ],
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorText!,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Colors.red,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _isDownloading ? null : _startUpdate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    buttonLabel,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (!widget.isForceUpdate && !_isDownloading) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 42,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.textSecondary,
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
