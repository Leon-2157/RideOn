import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:rideon/core/services/customer_api_service.dart';

/// Unified image renderer supporting bundled `assets/...`, server `/uploads/...`,
/// full `http(s)://...` URLs, and base64 data URIs with a lavender fallback.
class RideOnNetworkImage extends StatelessWidget {
  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final IconData fallbackIcon;
  final double fallbackIconSize;
  final String? fallbackAsset;
  final bool cacheThumbnail;

  static String _resolve(String path) =>
      path.startsWith('http://') || path.startsWith('https://')
          ? path
          : CustomerApiService().resolveUrl(
              path.startsWith('/') ? path : '/$path',
            );

  // Use the same image key during splash and when the food card mounts.
  static ImageProvider thumbnailProvider(String path) => ResizeImage(
        CachedNetworkImageProvider(_resolve(path.trim())),
        width: 420,
        allowUpscaling: false,
      );

  static Future<void> preloadThumbnail(BuildContext context, String path) async {
    final value = path.trim();
    if (value.isEmpty ||
        value.startsWith('assets/') ||
        value.startsWith('data:image')) {
      return;
    }
    await precacheImage(thumbnailProvider(value), context, onError: (_, _) {});
  }

  const RideOnNetworkImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.fallbackIcon = Icons.image_outlined,
    this.fallbackIconSize = 28,
    this.fallbackAsset,
    this.cacheThumbnail = false,
  });

  Widget _buildFallback() {
    if (fallbackAsset != null && fallbackAsset!.isNotEmpty) {
      return Image.asset(
        fallbackAsset!,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => _buildIconFallback(),
      );
    }
    return _buildIconFallback();
  }

  Widget _buildIconFallback() {
    return Container(
      width: width,
      height: height,
      color: const Color(0xFFF3EFFF),
      alignment: Alignment.center,
      child: Icon(
        fallbackIcon,
        size: fallbackIconSize,
        color: const Color(0xFF9F88FD),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trimmed = imageUrl.trim();
    if (trimmed.isEmpty) return _buildFallback();

    if (trimmed.startsWith('assets/')) {
      return Image.asset(
        trimmed,
        width: width,
        height: height,
        fit: fit,
        errorBuilder: (_, _, _) => _buildFallback(),
      );
    }

    if (trimmed.startsWith('data:image')) {
      try {
        final raw = trimmed.contains(',') ? trimmed.split(',').last : trimmed;
        return Image.memory(
          base64Decode(raw),
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, _, _) => _buildFallback(),
        );
      } catch (_) {
        return _buildFallback();
      }
    }

    return Image(
      image: cacheThumbnail
          ? thumbnailProvider(trimmed)
          : NetworkImage(_resolve(trimmed)),
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (_, _, _) => _buildFallback(),
    );
  }
}
