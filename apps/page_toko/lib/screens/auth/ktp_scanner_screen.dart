import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../services/ktp_ocr_validator.dart';
import '../../theme/app_colors.dart';

class KtpScanResult {
  final XFile file;
  final String? detectedNik;

  const KtpScanResult({
    required this.file,
    this.detectedNik,
  });
}

/// Full-screen camera scanner with an e-KTP aspect ratio cutout (1.586:1)
/// and on-device ML Kit OCR validation that rejects non-KTP photos.
class KtpScannerScreen extends StatefulWidget {
  const KtpScannerScreen({super.key});

  @override
  State<KtpScannerScreen> createState() => _KtpScannerScreenState();
}

class _KtpScannerScreenState extends State<KtpScannerScreen> {
  CameraController? _controller;
  bool _isInitializing = true;
  bool _isValidating = false;
  bool _flashOn = false;
  String? _cameraError;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    unawaited(_initCamera());
  }

  Future<void> _initCamera() async {
    setState(() {
      _isInitializing = true;
      _cameraError = null;
    });
    CameraController? nextController;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isInitializing = false;
          _cameraError = 'Kamera tidak ditemukan pada perangkat ini.';
        });
        return;
      }
      final backCam = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      nextController = CameraController(
        backCam,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await nextController.initialize();
      await nextController.setFlashMode(FlashMode.off);
      if (!mounted) {
        await nextController.dispose();
        return;
      }
      await _controller?.dispose();
      setState(() {
        _controller = nextController;
        _isInitializing = false;
        _flashOn = false;
      });
    } catch (e) {
      await nextController?.dispose();
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _cameraError = 'Gagal membuka kamera: $e';
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _toggleFlash() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final next = !_flashOn;
    try {
      await ctrl.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _flashOn = next);
    } catch (_) {}
  }

  Future<void> _validateAndFinish(XFile file) async {
    setState(() {
      _isValidating = true;
      _validationError = null;
    });
    final res = await KtpOcrValidator.validateImageFile(file.path);
    if (!mounted) return;
    if (!res.isValid) {
      setState(() {
        _isValidating = false;
        _validationError = res.reason;
      });
      return;
    }
    Navigator.of(context).pop(
      KtpScanResult(file: file, detectedNik: res.detectedNik),
    );
  }

  Future<void> _captureAndScan() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _isValidating) return;
    setState(() {
      _isValidating = true;
      _validationError = null;
    });
    try {
      final photo = await ctrl.takePicture();
      if (!mounted) return;
      await _validateAndFinish(photo);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isValidating = false;
        _validationError = 'Gagal mengambil foto: $e';
      });
    }
  }

  Future<void> _pickFromSource(ImageSource source) async {
    if (_isValidating) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (picked == null || !mounted) return;
      await _validateAndFinish(picked);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _validationError = 'Gagal memilih foto: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (ctrl != null && ctrl.value.isInitialized)
            Center(child: CameraPreview(ctrl))
          else if (_isInitializing)
            const Center(
              child: CircularProgressIndicator(color: Colors.white),
            )
          else
            _buildCameraError(),

          if (ctrl != null && ctrl.value.isInitialized)
            const _KtpFrameOverlay(),

          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                        tooltip: 'Tutup',
                      ),
                      const Expanded(
                        child: Text(
                          'Scan e-KTP',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: (ctrl != null && ctrl.value.isInitialized)
                            ? _toggleFlash
                            : null,
                        icon: Icon(
                          _flashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                        tooltip: 'Lampu Kilat',
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    'Posisikan seluruh e-KTP di dalam bingkai\ndengan pencahayaan cukup dan tidak silau.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12.5,
                      height: 1.4,
                    ),
                  ),
                ),
                const Spacer(),
                if (_validationError != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.danger.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, color: Colors.white, size: 20),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _validationError!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      TextButton.icon(
                        key: const Key('btn_ktp_scanner_gallery'),
                        onPressed: _isValidating
                            ? null
                            : () => _pickFromSource(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined, color: Colors.white),
                        label: const Text(
                          'Pilih dari Galeri',
                          style: TextStyle(color: Colors.white, fontSize: 12),
                        ),
                      ),
                      GestureDetector(
                        key: const Key('btn_capture_ktp'),
                        onTap: (ctrl != null && ctrl.value.isInitialized && !_isValidating)
                            ? _captureAndScan
                            : null,
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 4),
                            color: _isValidating
                                ? Colors.white24
                                : AppColors.primary.withValues(alpha: 0.85),
                          ),
                          child: _isValidating
                              ? const Padding(
                                  padding: EdgeInsets.all(20),
                                  child: CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 3,
                                  ),
                                )
                              : const Icon(
                                  Icons.camera_alt_rounded,
                                  color: Colors.white,
                                  size: 30,
                                ),
                        ),
                      ),
                      const SizedBox(width: 100),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF1F2937),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 42),
              const SizedBox(height: 12),
              Text(
                _cameraError ?? 'Kamera tidak tersedia.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ElevatedButton(
                    onPressed: _initCamera,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Coba Lagi'),
                  ),
                  OutlinedButton(
                    onPressed: () => _pickFromSource(ImageSource.camera),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white54),
                    ),
                    child: const Text('Gunakan Kamera Sistem'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KtpFrameOverlay extends StatelessWidget {
  const _KtpFrameOverlay();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final frameWidth = constraints.maxWidth * 0.86;
        final frameHeight = frameWidth / 1.586;
        final left = (constraints.maxWidth - frameWidth) / 2;
        final top = (constraints.maxHeight - frameHeight) / 2 - 16;
        final frameRect = Rect.fromLTWH(left, top, frameWidth, frameHeight);

        return CustomPaint(
          size: Size(constraints.maxWidth, constraints.maxHeight),
          painter: _KtpCutoutPainter(frameRect: frameRect),
        );
      },
    );
  }
}

class _KtpCutoutPainter extends CustomPainter {
  final Rect frameRect;

  _KtpCutoutPainter({required this.frameRect});

  @override
  void paint(Canvas canvas, Size size) {
    final overlayPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRRect(RRect.fromRectAndRadius(frameRect, const Radius.circular(14)))
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.62),
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(frameRect, const Radius.circular(14)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    const cornerLen = 28.0;
    final bracketPaint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    final l = frameRect.left;
    final t = frameRect.top;
    final r = frameRect.right;
    final b = frameRect.bottom;

    // Top-left
    canvas.drawLine(Offset(l, t + cornerLen), Offset(l, t + 10), bracketPaint);
    canvas.drawLine(Offset(l + 10, t), Offset(l + cornerLen, t), bracketPaint);
    // Top-right
    canvas.drawLine(Offset(r - cornerLen, t), Offset(r - 10, t), bracketPaint);
    canvas.drawLine(Offset(r, t + 10), Offset(r, t + cornerLen), bracketPaint);
    // Bottom-left
    canvas.drawLine(Offset(l, b - cornerLen), Offset(l, b - 10), bracketPaint);
    canvas.drawLine(Offset(l + 10, b), Offset(l + cornerLen, b), bracketPaint);
    // Bottom-right
    canvas.drawLine(Offset(r - cornerLen, b), Offset(r - 10, b), bracketPaint);
    canvas.drawLine(Offset(r, b - 10), Offset(r, b - cornerLen), bracketPaint);
  }

  @override
  bool shouldRepaint(covariant _KtpCutoutPainter oldDelegate) =>
      oldDelegate.frameRect != frameRect;
}
