import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_fonts/google_fonts.dart';

import '../modules/atur_posisi_foto/profile_crop.dart';
import '../modules/atur_posisi_foto/crop_frame_painter.dart';
import '../modules/shared/sub_header_widget.dart';

class AturPosisiFotoScreen extends StatefulWidget {
  final File imageFile;

  const AturPosisiFotoScreen({super.key, required this.imageFile});

  @override
  State<AturPosisiFotoScreen> createState() => _AturPosisiFotoScreenState();
}

class _AturPosisiFotoScreenState extends State<AturPosisiFotoScreen> {
  final GlobalKey _cropKey = GlobalKey();
  final TransformationController _transformController =
      TransformationController();
  bool _isProcessing = false;
  static const double _framePadding = 24.0;

  ui.Image? _image;
  bool _decodeFailed = false;
  double? _aspectRatio;
  bool _hasInitializedTransform = false;

  @override
  void initState() {
    super.initState();
    _loadImageDimensions();
  }

  @override
  void dispose() {
    _image?.dispose();
    _transformController.dispose();
    super.dispose();
  }

  Future<void> _loadImageDimensions() async {
    try {
      final bytes = await widget.imageFile.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final frame = await codec.getNextFrame();
        if (!mounted) {
          frame.image.dispose();
          return;
        }
        setState(() {
          _image = frame.image;
          _aspectRatio = frame.image.width / frame.image.height;
        });
      } finally {
        codec.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => _decodeFailed = true);
    }
  }

  void _initTransformIfNeeded(
    double childWidth,
    double childHeight,
    double boxSize,
  ) {
    if (_hasInitializedTransform) return;
    _hasInitializedTransform = true;
    final dx = (childWidth > boxSize) ? -(childWidth - boxSize) / 2 : 0.0;
    final dy = (childHeight > boxSize) ? -(childHeight - boxSize) / 2 : 0.0;
    _transformController.value = Matrix4.translationValues(dx, dy, 0.0);
  }

  Future<void> _handleFinishCrop(double boxSize) async {
    if (_isProcessing || _image == null) return;

    setState(() {
      _isProcessing = true;
    });

    ui.Image? fullImage;
    try {
      final boundary =
          _cropKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null || boundary.size != Size.square(boxSize)) {
        throw StateError('Bingkai foto belum siap');
      }

      // 1. Tangkap seluruh viewport gambar yang terlihat
      fullImage = await boundary.toImage(pixelRatio: 2.5);
      final croppedFile = await saveProfileCrop(
        fullImage,
        inset: _framePadding * fullImage.width / boxSize,
      );

      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.of(context).pop(croppedFile);
    } catch (_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal memotong foto. Coba lagi atau pilih foto lain.'),
        ),
      );
    } finally {
      fullImage?.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          buildSubHeader(context, 'Atur Posisi Foto'),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Tentukan ukuran kotak crop agar proporsional di semua layar
                final double boxSize = (constraints.maxWidth - 40).clamp(
                  280.0,
                  350.0,
                );

                double childWidth = boxSize;
                double childHeight = boxSize;
                if (_aspectRatio != null) {
                  if (_aspectRatio! >= 1.0) {
                    // Landscape
                    childHeight = boxSize;
                    childWidth = boxSize * _aspectRatio!;
                  } else {
                    // Portrait (standar kamera HP)
                    childWidth = boxSize;
                    childHeight = boxSize / _aspectRatio!;
                  }
                  _initTransformIfNeeded(childWidth, childHeight, boxSize);
                }

                return SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 24,
                  ),
                  child: Column(
                    children: [
                      // Square Crop Container with Framing Overlay
                      Center(
                        child: Container(
                          width: boxSize,
                          height: boxSize,
                          decoration: BoxDecoration(
                            color: Colors.black,
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.15),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Stack(
                            children: [
                              // 1. Gambar interaktif yang mengisi penuh (Cover) tanpa bar hitam
                              RepaintBoundary(
                                key: _cropKey,
                                child: ClipRect(
                                  child: Container(
                                    width: boxSize,
                                    height: boxSize,
                                    color: Colors.black,
                                    child: _decodeFailed
                                        ? const Center(
                                            child: Text(
                                              'Foto tidak dapat dibuka. Pilih foto lain.',
                                              style: TextStyle(
                                                color: Colors.white,
                                              ),
                                            ),
                                          )
                                        : InteractiveViewer(
                                            constrained: false,
                                            transformationController:
                                                _transformController,
                                            minScale: 1.0,
                                            maxScale: 4.0,
                                            boundaryMargin:
                                                const EdgeInsets.all(
                                                  _framePadding,
                                                ),
                                            child: SizedBox(
                                              width: childWidth,
                                              height: childHeight,
                                              child: RawImage(
                                                image: _image,
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                          ),
                                  ),
                                ),
                              ),

                              // 2. Overlay Bingkai Crop (Siku-siku Figma + Panduan Lingkaran Avatar)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: CustomPaint(
                                    painter: CropFramePainter(
                                      padding: _framePadding,
                                      bracketLength: 28.0,
                                      strokeWidth: 3.0,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Hint microcopy
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.pinch_outlined,
                            size: 16,
                            color: const Color(0xFF17152B)
                                .withValues(alpha: 0.6),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'Geser & cubit untuk menyesuaikan foto dalam lingkaran',
                            style: GoogleFonts.roboto(
                              fontSize: 12,
                              color: const Color(0xFF17152B)
                                  .withValues(alpha: 0.7),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 36),

                      // Action Buttons: BATAL & SELESAI
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // Tombol BATAL
                          GestureDetector(
                            onTap: () => Navigator.of(context).pop(),
                            child: Container(
                              height: 44,
                              width: 120,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFE2E0EE),
                                  width: 1.2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'BATAL',
                                style: GoogleFonts.roboto(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF1B1832),
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 24),

                          // Tombol SELESAI
                          GestureDetector(
                            onTap: _isProcessing || _image == null
                                ? null
                                : () => _handleFinishCrop(boxSize),
                            child: Container(
                              height: 44,
                              width: 120,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1B1832),
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.2),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              alignment: Alignment.center,
                              child: _isProcessing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Text(
                                      'SELESAI',
                                      style: GoogleFonts.roboto(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
