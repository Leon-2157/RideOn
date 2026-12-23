import 'dart:typed_data' show BytesBuilder;
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:rideon/core/services/customer_api_service.dart';

/// Unified image renderer supporting bundled `assets/...`, server `/uploads/...`,
/// full `http(s)://...` URLs, and base64 data URIs with a lavender fallback.
class RideOnNetworkImage extends StatelessWidget {
  final String imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final IconData fallbackIcon;
  final double fallbackIconSize;
  final String? fallbackAsset;
  final Widget? fallback;

  const RideOnNetworkImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.fallbackIcon = Icons.image_outlined,
    this.fallbackIconSize = 28,
    this.fallbackAsset,
    this.fallback,
  });

  Widget _buildFallback() {
    if (fallback != null) return fallback!;
    if (fallbackAsset != null && fallbackAsset!.isNotEmpty) {
      return Image.asset(
        fallbackAsset!,
        width: width,
        height: height,
        fit: fit,
        alignment: alignment,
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
        alignment: alignment,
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
          alignment: alignment,
          errorBuilder: (_, _, _) => _buildFallback(),
        );
      } catch (_) {
        return _buildFallback();
      }
    }

    final resolved = CustomerApiService().resolveUrl(trimmed);
    if (resolved.isEmpty) return _buildFallback();
    return Image(
      image: CustomerMediaImage(resolved),
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      errorBuilder: (_, _, _) => _buildFallback(),
    );
  }
}

/// Flutter's NetworkImage follows redirects, including to other environments.
@immutable
class CustomerMediaImage extends ImageProvider<CustomerMediaImage> {
  const CustomerMediaImage(this.url);
  final String url;

  @override
  Future<CustomerMediaImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    CustomerMediaImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final api = CustomerApiService();
    final uri = Uri.parse(url);
    if (!uri.hasAuthority ||
        api.resolveUrl(url) != url ||
        uri.path.startsWith('/v1/media/private')) {
      throw const FormatException('Alamat media publik tidak valid');
    }
    final override = api.clientOverride;
    final client = override ?? http.Client();
    try {
      await api.checkEnvironment(client);
      final request = http.Request('GET', uri)..followRedirects = false;
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) {
        throw const FormatException('Gambar tidak tersedia');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 10),
      )) {
        if (bytes.length + chunk.length > 15 * 1024 * 1024) {
          throw const FormatException('Gambar terlalu besar');
        }
        bytes.add(chunk);
      }
      return await decode(
        await ui.ImmutableBuffer.fromUint8List(bytes.takeBytes()),
      );
    } finally {
      if (override == null) client.close();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CustomerMediaImage && other.url == url;
  @override
  int get hashCode => url.hashCode;
}
