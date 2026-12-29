import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';
import 'package:rideon/core/widgets/rideon_network_image.dart';
import 'package:rideon/features/flexride/presentation/pages/flexride_screen.dart';
import 'package:rideon/features/home/presentation/modules/rekomendasi_wisata/wisata_item_model.dart';

/// Halaman Detail Destinasi Wisata (Temuan A3).
class WisataDetailScreen extends StatefulWidget {
  final WisataItemModel wisata;
  final VoidCallback? onOrderFlexRide;

  const WisataDetailScreen({
    super.key,
    required this.wisata,
    this.onOrderFlexRide,
  });

  @override
  State<WisataDetailScreen> createState() => _WisataDetailScreenState();
}

class _WisataDetailScreenState extends State<WisataDetailScreen> {
  double? _distanceKm;
  late String _imageUrl;
  List<Map<String, dynamic>> _reviews = const [];
  bool _loadingReviews = false;

  @override
  void initState() {
    super.initState();
    _imageUrl = widget.wisata.imageAsset;
    _resolveDistance();
    _loadReviews();
  }

  Future<void> _loadReviews() async {
    final pid = widget.wisata.id.trim();
    if (pid.isEmpty || CustomerApiService.enableLocalFallback) {
      return;
    }
    setState(() => _loadingReviews = true);
    try {
      final res = await CustomerApiService().getTourismReviews(pid);
      if (!mounted) return;
      final raw = res['reviews'] as List? ?? const [];
      setState(() {
        _reviews = raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        _loadingReviews = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingReviews = false);
    }
  }

  Future<void> _openWriteReviewSheet() async {
    final pid = widget.wisata.id.trim().isNotEmpty
        ? widget.wisata.id.trim()
        : widget.wisata.title.trim();
    int selectedRating = 5;
    final commentCtrl = TextEditingController();
    String? pickedPhotoPath;
    bool submitting = false;
    String? errMsg;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            16,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Tulis Ulasan & Rating',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF17152B),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(5, (i) {
                  final star = i + 1;
                  return IconButton(
                    onPressed: () => setSheetState(() => selectedRating = star),
                    icon: Icon(
                      star <= selectedRating
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 32,
                      color: const Color(0xFFF59E0B),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: commentCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: 'Ceritakan pengalamanmu di tempat ini...',
                  hintStyle: GoogleFonts.roboto(fontSize: 12.5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: submitting
                        ? null
                        : () async {
                            final picker = ImagePicker();
                            final picked = await picker.pickImage(
                              source: ImageSource.gallery,
                              imageQuality: 80,
                              maxWidth: 1280,
                            );
                            if (picked != null) {
                              setSheetState(() => pickedPhotoPath = picked.path);
                            }
                          },
                    icon: const Icon(Icons.add_a_photo_rounded, size: 16),
                    label: Text(
                      pickedPhotoPath == null ? 'Tambah Foto' : 'Foto Dipilih',
                      style: GoogleFonts.poppins(fontSize: 11.5),
                    ),
                  ),
                  if (pickedPhotoPath != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: () => setSheetState(() => pickedPhotoPath = null),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ],
                ],
              ),
              if (errMsg != null) ...[
                const SizedBox(height: 6),
                Text(
                  errMsg!,
                  style: GoogleFonts.roboto(
                    fontSize: 12,
                    color: const Color(0xFFD32F2F),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF6B48FC),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: submitting
                    ? null
                    : () async {
                        final text = commentCtrl.text.trim();
                        if (text.isEmpty && pickedPhotoPath == null) {
                          setSheetState(() =>
                              errMsg = 'Tulis komentar atau pilih foto dulu.');
                          return;
                        }
                        setSheetState(() {
                          submitting = true;
                          errMsg = null;
                        });
                        try {
                          final api = CustomerApiService();
                          var photoUrl = '';
                          if (pickedPhotoPath != null) {
                            photoUrl = await api.uploadFile(
                              pickedPhotoPath!,
                              category: 'tourism_review',
                            );
                          }
                          final saved = await api.submitTourismReview(
                            placeId: pid,
                            rating: selectedRating,
                            comment: text,
                            photoUrl: photoUrl,
                          );
                          if (!mounted || !ctx.mounted) return;
                          setState(() {
                            _reviews = [saved, ..._reviews];
                            if (_imageUrl.trim().isEmpty && photoUrl.isNotEmpty) {
                              _imageUrl = photoUrl;
                            }
                          });
                          Navigator.of(ctx).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Ulasan kamu berhasil dikirim!'),
                            ),
                          );
                        } catch (e) {
                          if (!ctx.mounted) return;
                          setSheetState(() {
                            submitting = false;
                            errMsg = '$e';
                          });
                        }
                      },
                child: submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'Kirim Ulasan',
                        style: GoogleFonts.poppins(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
    commentCtrl.dispose();
  }

  Future<void> _resolveDistance() async {
    final lat = widget.wisata.lat;
    final lng = widget.wisata.lng;
    if (lat == null || lng == null) return;
    try {
      final LatLng? pos = await OsmNominatimService.requestAndGetUserPosition();
      if (pos == null || !mounted) return;
      final km = _haversineKm(pos.latitude, pos.longitude, lat, lng);
      setState(() => _distanceKm = km);
    } catch (_) {}
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  void _openFlexRide() {
    if (widget.onOrderFlexRide != null) {
      widget.onOrderFlexRide!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FlexRideScreen(
          initialDestination: widget.wisata.title,
          initialDropoffLat: widget.wisata.lat,
          initialDropoffLng: widget.wisata.lng,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.wisata;
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xFF9F88FD),
                  Color(0xFFBAA7FD),
                  Color(0xFFEFEAFF),
                  Color(0xFFFFFFFF),
                ],
                stops: [0.0, 0.45, 0.85, 1.0],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.3),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.arrow_back_rounded,
                          size: 20,
                          color: Color(0xFF17152B),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Center(
                        child: Text(
                          'Rekomendasi Wisata',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 36),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: SizedBox(
                          width: double.infinity,
                          height: 210,
                          child: RideOnNetworkImage(
                            imageUrl: _imageUrl,
                            fit: BoxFit.cover,
                            fallbackIcon: Icons.landscape_rounded,
                            fallbackIconSize: 48,
                          ),
                        ),
                      ),
                      if (w.isBestseller)
                        Positioned(
                          top: 12,
                          left: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6B48FC),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'Bestseller',
                              style: GoogleFonts.poppins(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    w.title,
                    style: GoogleFonts.poppins(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF17152B),
                    ),
                  ),
                  if (w.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      w.subtitle,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF6B48FC),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (w.locationLabel.isNotEmpty)
                        _buildInfoChip(
                          Icons.location_on_rounded,
                          w.locationLabel,
                        ),
                      if (_distanceKm != null)
                        _buildInfoChip(
                          Icons.route_rounded,
                          '${_distanceKm!.toStringAsFixed(1)} km dari lokasi Anda',
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF9FF),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFDCD7FF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tentang Destinasi',
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          w.description.isNotEmpty
                              ? w.description
                              : 'Nikmati perjalanan nyaman dan aman ke destinasi wisata pilihan bersama mitra driver RideOn.',
                          style: GoogleFonts.roboto(
                            fontSize: 13.5,
                            height: 1.55,
                            color: const Color(0xFF4A4763),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Builder(
                    builder: (_) {
                      final visitorPhotos = _reviews
                          .map((r) => (r['photo_url'] ?? '').toString().trim())
                          .where((u) => u.isNotEmpty)
                          .toList();
                      if (visitorPhotos.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Foto Pengunjung (${visitorPhotos.length})',
                            style: GoogleFonts.poppins(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 92,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: visitorPhotos.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 10),
                              itemBuilder: (_, idx) => ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  width: 128,
                                  height: 92,
                                  child: RideOnNetworkImage(
                                    imageUrl: visitorPhotos[idx],
                                    fit: BoxFit.cover,
                                    fallbackIcon: Icons.image_outlined,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                      );
                    },
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Ulasan Pengunjung',
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF17152B),
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _openWriteReviewSheet,
                        icon: const Icon(Icons.rate_review_rounded, size: 16),
                        label: Text(
                          'Tulis Ulasan',
                          style: GoogleFonts.poppins(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_loadingReviews)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF6B48FC),
                        ),
                      ),
                    )
                  else if (_reviews.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF6F4FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE3DFFF)),
                      ),
                      child: Text(
                        'Belum ada ulasan. Jadilah yang pertama membagikan pengalaman & foto!',
                        style: GoogleFonts.roboto(
                          fontSize: 12,
                          color: const Color(0xFF5D5A76),
                        ),
                      ),
                    )
                  else ...[
                    const SizedBox(height: 8),
                    ..._reviews.map((rv) {
                      final author = (rv['author'] ?? 'Pengunjung').toString();
                      final rating = (rv['rating'] as num?)?.toDouble() ?? 0;
                      final date = (rv['date'] ?? '').toString();
                      final text = (rv['text'] ?? '').toString();
                      final photoUrl = (rv['photo_url'] ?? '').toString();
                      final isRideOn = (rv['source'] ?? '') == 'rideon';
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF6F4FF),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE3DFFF)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          author,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.poppins(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF17152B),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isRideOn
                                              ? const Color(0xFF6B48FC)
                                              : const Color(0xFFE5E7EB),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isRideOn ? 'RideOn' : 'Google',
                                          style: GoogleFonts.roboto(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w700,
                                            color: isRideOn
                                                ? Colors.white
                                                : const Color(0xFF374151),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (rating > 0)
                                  Text(
                                    '★ ${rating.toStringAsFixed(1)}',
                                    style: GoogleFonts.poppins(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFFD97706),
                                    ),
                                  ),
                              ],
                            ),
                            if (date.isNotEmpty)
                              Text(
                                date,
                                style: GoogleFonts.roboto(
                                  fontSize: 10.5,
                                  color: const Color(0xFF7B7894),
                                ),
                              ),
                            if (text.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                text,
                                style: GoogleFonts.roboto(
                                  fontSize: 12,
                                  height: 1.4,
                                  color: const Color(0xFF2D2A44),
                                ),
                              ),
                            ],
                            if (photoUrl.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: SizedBox(
                                  width: double.infinity,
                                  height: 140,
                                  child: RideOnNetworkImage(
                                    imageUrl: photoUrl,
                                    fit: BoxFit.cover,
                                    fallbackIcon: Icons.image_outlined,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  key: const Key('btn_order_flexride_wisata'),
                  onPressed: _openFlexRide,
                  icon: const Icon(Icons.directions_bike_rounded, size: 20),
                  label: Text(
                    'Pesan FlexRide ke Tujuan Ini',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6B48FC),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoChip(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF3EFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFDCD7FF)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: const Color(0xFF6B48FC)),
          const SizedBox(width: 5),
          Text(
            text,
            style: GoogleFonts.roboto(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF17152B),
            ),
          ),
        ],
      ),
    );
  }
}

