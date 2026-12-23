import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:rideon/core/services/customer_api_service.dart';

/// Displays private image bytes for the current API origin and session only.
class PrivateMediaImage extends StatelessWidget {
  final String reference;
  final Widget fallback;
  final Widget? loading;
  final double? width;
  final double? height;
  final BoxFit fit;

  const PrivateMediaImage({
    super.key,
    required this.reference,
    required this.fallback,
    this.loading,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
  });

  @override
  Widget build(BuildContext context) {
    final api = CustomerApiService();
    return ValueListenableBuilder<int>(
      valueListenable: api.privateMediaContext,
      builder: (_, epoch, _) {
        if (!api.hasSession || api.resolvePrivateMediaUri(reference) == null) {
          return fallback;
        }
        return _PrivateMediaLoad(
          key: ValueKey((epoch, reference)),
          image: this,
        );
      },
    );
  }
}

class _PrivateMediaLoad extends StatefulWidget {
  final PrivateMediaImage image;

  const _PrivateMediaLoad({super.key, required this.image});

  @override
  State<_PrivateMediaLoad> createState() => _PrivateMediaLoadState();
}

class _PrivateMediaLoadState extends State<_PrivateMediaLoad> {
  late final _bytes = CustomerApiService().readPrivateMedia(
    widget.image.reference,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (_, snapshot) {
      final image = widget.image;
      if (snapshot.connectionState != ConnectionState.done) {
        return image.loading ?? image.fallback;
      }
      final bytes = snapshot.data;
      if (bytes == null) return image.fallback;
      return Image.memory(
        bytes,
        width: image.width,
        height: image.height,
        fit: image.fit,
        errorBuilder: (_, _, _) => image.fallback,
      );
    },
  );
}
