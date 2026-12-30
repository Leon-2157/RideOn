import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import '../services/driver_api_service.dart';

/// Displays the driver's profile photo from in-memory bytes, a backend URL
/// (resolved against `DriverApiService().resolveUrl`), a local file fallback,
/// or the default bundled asset.
class DriverAvatarImage extends StatelessWidget {
  final String? avatarUrl;
  final Uint8List? memoryBytes;
  final String fallbackAsset;
  final double size;
  final BoxFit fit;

  const DriverAvatarImage({
    super.key,
    this.avatarUrl,
    this.memoryBytes,
    this.fallbackAsset = 'assets/images/driver_avatar.png',
    required this.size,
    this.fit = BoxFit.cover,
  });

  Widget _buildFallback() {
    return Image.asset(
      fallbackAsset,
      width: size,
      height: size,
      fit: fit,
      errorBuilder: (context, error, stackTrace) => Container(
        width: size,
        height: size,
        color: AppColors.primary,
        child: Icon(
          Icons.person,
          color: AppColors.white,
          size: size * 0.55,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (memoryBytes != null) {
      return Image.memory(
        memoryBytes!,
        width: size,
        height: size,
        fit: fit,
        errorBuilder: (_, _, _) => _buildFallback(),
      );
    }

    final raw = avatarUrl?.trim() ?? '';
    if (raw.isEmpty) {
      return _buildFallback();
    }

    if (raw.startsWith('http://') ||
        raw.startsWith('https://') ||
        raw.startsWith('/')) {
      final resolved = DriverApiService().resolveUrl(raw);
      return Image.network(
        resolved,
        key: ValueKey<String>(resolved),
        width: size,
        height: size,
        fit: fit,
        errorBuilder: (_, _, _) => _buildFallback(),
      );
    }

    if (!kIsWeb) {
      final file = File(raw);
      if (file.existsSync()) {
        return Image.file(
          file,
          key: ValueKey<String>(raw),
          width: size,
          height: size,
          fit: fit,
          errorBuilder: (_, _, _) => _buildFallback(),
        );
      }
    }

    return _buildFallback();
  }
}
