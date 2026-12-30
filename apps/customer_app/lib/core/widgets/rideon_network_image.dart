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
      : CustomerApiService().resolveUrl(path.startsWith('/') ? path : '/$path');

  // Every new upload gets a unique URL. Match it exactly so a replacement
  // photo never picks up the old asset, even if the dish name stays the same.
  static const bundledMenuPhotos = <String, String>{
    'https://rideon.my.id/uploads/menu/1798312538-a3545982.png':
        'bihun_goreng.webp',
    'https://rideon.my.id/uploads/menu/1798310760-a3cbfbf0.png':
        'nasi_goreng.webp',
    'https://rideon.my.id/uploads/menu/1798306928-36f1bdab.png':
        'mie_aceh.webp',
    'https://rideon.my.id/uploads/menu/1798311403-edef19a9.png':
        'martabak_telur.webp',
    'https://rideon.my.id/uploads/menu/1798311436-53b073c1.png':
        'roti_canai.webp',
    'https://rideon.my.id/uploads/menu/1798312695-beb242f7.png':
        'tahu_crispy.webp',
    'https://rideon.my.id/uploads/menu/1798311641-b4e1f21a.png':
        'kwetiau_goreng.webp',
    'https://rideon.my.id/uploads/menu/1798304897-ec800c66.png':
        'jus_lemon.webp',
    'https://rideon.my.id/uploads/menu/1798311780-15945981.png':
        'teh_tarik.webp',
    'https://rideon.my.id/uploads/menu/1798311890-ab914365.png':
        'kopi_sanger.webp',
    'https://rideon.my.id/uploads/menu/1798310890-2bb6d961.png':
        'kentang_goreng.webp',
    'https://rideon.my.id/uploads/menu/1798304795-16295c9f.png':
        'jus_stoberi.webp',
  };

  static ImageProvider thumbnailProvider(String path) {
    final url = _resolve(path.trim());
    final asset = bundledMenuPhotos[url];
    if (asset != null) return AssetImage('assets/images/food/$asset');
    return _cachedPhoto(url);
  }

  static ImageProvider _cachedPhoto(String url) => ResizeImage(
    CachedNetworkImageProvider(url),
    width: 420,
    allowUpscaling: false,
  );

  static Future<void> preloadThumbnail(
    BuildContext context,
    String path,
  ) async {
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

    final provider = cacheThumbnail
        ? thumbnailProvider(trimmed)
        : NetworkImage(_resolve(trimmed));
    return Image(
      image: provider,
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (_, _, _) {
        if (provider is! AssetImage) return _buildFallback();
        return Image(
          image: _cachedPhoto(_resolve(trimmed)),
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (_, _, _) => _buildFallback(),
        );
      },
    );
  }
}
