import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/toko_api_service.dart';
import '../theme/app_colors.dart';

/// Reusable HD Image Loader with automatic error handling,
/// anti-aliased border radius, and high-quality filtering.
class AppImage extends StatelessWidget {
  final String assetPath;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final Widget? placeholder;

  const AppImage({
    super.key,
    required this.assetPath,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.placeholder,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = assetPath.trim();
    if (trimmed.isEmpty) return _buildPlaceholder();

    final isServerUpload =
        trimmed.startsWith('/uploads/') || trimmed.startsWith('uploads/');
    final isNetwork = trimmed.startsWith('http://') ||
        trimmed.startsWith('https://') ||
        trimmed.startsWith('blob:') ||
        isServerUpload;
    final isAsset = trimmed.startsWith('assets/');

    Widget imageWidget;
    if (trimmed.startsWith('data:image')) {
      try {
        final raw = trimmed.contains(',') ? trimmed.split(',').last : trimmed;
        imageWidget = Image.memory(
          base64Decode(raw),
          width: width,
          height: height,
          fit: fit,
          filterQuality: FilterQuality.high,
          errorBuilder: (context, error, stackTrace) => _buildPlaceholder(),
        );
      } catch (_) {
        return _buildPlaceholder();
      }
    } else if (isNetwork || (kIsWeb && !isAsset)) {
      final resolvedUrl = isServerUpload
          ? TokoApiService().resolveUrl(
              trimmed.startsWith('/') ? trimmed : '/$trimmed',
            )
          : trimmed;
      imageWidget = Image.network(
        resolvedUrl,
        width: width,
        height: height,
        fit: fit,
        filterQuality: FilterQuality.high,
        errorBuilder: (context, error, stackTrace) => _buildPlaceholder(),
      );
    } else if (isAsset) {
      imageWidget = Image.asset(
        trimmed,
        width: width,
        height: height,
        fit: fit,
        filterQuality: FilterQuality.high,
        errorBuilder: (context, error, stackTrace) => _buildPlaceholder(),
      );
    } else {
      imageWidget = Image.file(
        File(trimmed),
        width: width,
        height: height,
        fit: fit,
        filterQuality: FilterQuality.high,
        errorBuilder: (context, error, stackTrace) => _buildPlaceholder(),
      );
    }

    if (borderRadius != null) {
      return ClipRRect(
        borderRadius: borderRadius!,
        clipBehavior: Clip.antiAlias,
        child: imageWidget,
      );
    }

    return imageWidget;
  }

  Widget _buildPlaceholder() {
    return placeholder ??
        Container(
          width: width,
          height: height,
          color: AppColors.primarySoft,
          alignment: Alignment.center,
          child: const Icon(
            Icons.image_not_supported_outlined,
            color: AppColors.primary,
            size: 24,
          ),
        );
  }
}
