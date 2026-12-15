import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';

void showCheckoutChangeAddressSheet(
  BuildContext context, {
  required String initialLabel,
  required Function(double lat, double lng)? onAddressCoordinatesChanged,
  required Function(String label, String address, String notes)? onChangeAddress,
}) {
  String currentLabel = initialLabel;
  final addressController = TextEditingController();
  final notesController = TextEditingController();
  bool isLoadingLocation = false;
  double? pickedLat;
  double? pickedLng;

  final labels = [
    {'name': 'Rumah', 'icon': Icons.home_rounded},
    {'name': 'Kantor', 'icon': Icons.business_rounded},
    {'name': 'Kost', 'icon': Icons.apartment_rounded},
    {'name': 'Lainnya', 'icon': Icons.location_on_rounded},
  ];

  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isAddressFilled = addressController.text.trim().isNotEmpty;

          Future<void> getCurrentLocation() async {
            setSheetState(() => isLoadingLocation = true);
            try {
              bool serviceEnabled =
                  await Geolocator.isLocationServiceEnabled();
              if (!serviceEnabled) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('Layanan lokasi belum diaktifkan'),
                      backgroundColor: Colors.redAccent,
                    ),
                  );
                }
                return;
              }

              LocationPermission permission =
                  await Geolocator.checkPermission();
              if (permission == LocationPermission.denied) {
                permission = await Geolocator.requestPermission();
                if (permission == LocationPermission.denied) return;
              }

              if (permission == LocationPermission.deniedForever) return;

              Position position = await Geolocator.getCurrentPosition(
                locationSettings: const LocationSettings(
                  accuracy: LocationAccuracy.high,
                  timeLimit: Duration(seconds: 8),
                ),
              );
              pickedLat = position.latitude;
              pickedLng = position.longitude;

              final geocoding = Geocoding();
              List<Placemark> placemarks =
                  await geocoding.placemarkFromCoordinates(
                position.latitude,
                position.longitude,
              );

              if (placemarks.isNotEmpty) {
                final p = placemarks.first;
                final List<String> addressParts = [];

                if (p.street != null &&
                    p.street!.isNotEmpty &&
                    !p.street!.contains('+')) {
                  addressParts.add(p.street!);
                } else if (p.name != null && p.name!.isNotEmpty) {
                  addressParts.add(p.name!);
                }

                if (p.subLocality != null && p.subLocality!.isNotEmpty) {
                  addressParts.add(p.subLocality!);
                }
                if (p.locality != null && p.locality!.isNotEmpty) {
                  addressParts.add(p.locality!);
                }
                if (p.subAdministrativeArea != null &&
                    p.subAdministrativeArea!.isNotEmpty) {
                  addressParts.add(p.subAdministrativeArea!);
                }

                final fullAddress = addressParts.toSet().join(', ');
                setSheetState(() {
                  addressController.text = fullAddress.isNotEmpty
                      ? fullAddress
                      : 'Jl. Lokasi Saat Ini No. ${position.latitude.toStringAsFixed(3)}';
                });
              }
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Gagal membaca GPS. Silakan ketik alamat pengantaran secara manual.',
                    ),
                  ),
                );
              }
            } finally {
              setSheetState(() => isLoadingLocation = false);
            }
          }

          return Container(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2DCFE),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Ubah Alamat Pengantaran',
                  style: GoogleFonts.poppins(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF17152B),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Simpan Sebagai',
                  style: GoogleFonts.roboto(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF6B6680),
                  ),
                ),
                const SizedBox(height: 8),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    children: labels.map((item) {
                      final isSelected = currentLabel == item['name'];
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () {
                            setSheetState(() {
                              currentLabel = item['name'] as String;
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF6B48FC)
                                  : const Color(0xFFF7F7FA),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF6B48FC)
                                    : const Color(0xFFE2DCFE),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  item['icon'] as IconData,
                                  size: 14,
                                  color: isSelected
                                      ? Colors.white
                                      : const Color(0xFF6B48FC),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  item['name'] as String,
                                  style: GoogleFonts.poppins(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? Colors.white
                                        : const Color(0xFF17152B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Alamat Lengkap / Nama Jalan ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.roboto(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF17152B),
                        ),
                      ),
                    ),
                    Text(
                      '(Wajib)',
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFE83535),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF7F7FA),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2DCFE)),
                        ),
                        child: TextField(
                          controller: addressController,
                          onChanged: (val) {
                            setSheetState(() {});
                          },
                          style: GoogleFonts.roboto(
                            fontSize: 12,
                            color: const Color(0xFF17152B),
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            hintText: 'Contoh: Jl. Merdeka No. 12',
                            hintStyle: GoogleFonts.roboto(
                              fontSize: 12,
                              color: const Color(0xFFA6A3B3),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: isLoadingLocation ? null : getCurrentLocation,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 13),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEDE8FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF6B48FC)),
                        ),
                        child: isLoadingLocation
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF6B48FC),
                                ),
                              )
                            : const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.my_location_rounded,
                                    size: 16,
                                    color: Color(0xFF6B48FC),
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'Maps',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF6B48FC),
                                    ),
                                  ),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Catatan / Patokan Lokasi ',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.roboto(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B6680),
                        ),
                      ),
                    ),
                    Text(
                      '(Opsional)',
                      style: GoogleFonts.roboto(
                        fontSize: 11,
                        color: const Color(0xFF8E8A9E),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F7FA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2DCFE)),
                  ),
                  child: TextField(
                    controller: notesController,
                    style: GoogleFonts.roboto(
                      fontSize: 12,
                      color: const Color(0xFF17152B),
                    ),
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Contoh: Pagar hitam depan pos satpam',
                      hintStyle: GoogleFonts.roboto(
                        fontSize: 12,
                        color: const Color(0xFFA6A3B3),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: isAddressFilled
                      ? () {
                          final newAddress = addressController.text.trim();
                          final newNotes = notesController.text.trim().isEmpty
                              ? '-'
                              : notesController.text.trim();
                          if (pickedLat != null && pickedLng != null) {
                            onAddressCoordinatesChanged?.call(
                              pickedLat!,
                              pickedLng!,
                            );
                          }
                          onChangeAddress?.call(
                            currentLabel,
                            newAddress,
                            newNotes,
                          );
                          Navigator.of(ctx).pop();
                        }
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1B1832),
                    disabledBackgroundColor: const Color(0xFFE2E0EA),
                    foregroundColor: Colors.white,
                    disabledForegroundColor: const Color(0xFF8E8A9E),
                    elevation: isAddressFilled ? 2 : 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    isAddressFilled
                        ? 'Simpan Alamat Pengantaran'
                        : 'Isi Alamat Lengkap Terlebih Dahulu',
                    style: GoogleFonts.roboto(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

