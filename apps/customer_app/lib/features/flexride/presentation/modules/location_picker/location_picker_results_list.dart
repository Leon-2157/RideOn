import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';

class LocationPickerSuggestionsList extends StatelessWidget {
  final String query;
  final bool isPickup;
  final bool isLoadingOsm;
  final List<Map<String, dynamic>> savedMatches;
  final List<OsmPlaceResult> osmResults;
  final void Function(String value, {double? lat, double? lng}) onApplyChoice;

  const LocationPickerSuggestionsList({
    super.key,
    required this.query,
    required this.isPickup,
    required this.isLoadingOsm,
    required this.savedMatches,
    required this.osmResults,
    required this.onApplyChoice,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ...savedMatches.map((saved) {
          final title = saved['label'] as String? ?? 'Alamat';
          final addr = saved['addr'] as String? ?? '';
          final asset = saved['asset'] as String?;
          final sLat = (saved['lat'] as num?)?.toDouble();
          final sLng = (saved['lng'] as num?)?.toDouble();
          return Column(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onApplyChoice(
                  addr.isNotEmpty ? addr : title,
                  lat: sLat,
                  lng: sLng,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      vertical: 10.0, horizontal: 6.0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2.0),
                        child: asset != null
                            ? Image.asset(
                                asset,
                                width: 20,
                                height: 20,
                                errorBuilder: (_, _, _) => Icon(
                                  saved['icon'] as IconData? ??
                                      Icons.home_rounded,
                                  color: const Color(0xFF6B48FC),
                                  size: 20,
                                ),
                              )
                            : Icon(
                                saved['icon'] as IconData? ??
                                    Icons.home_rounded,
                                color: const Color(0xFF6B48FC),
                                size: 20,
                              ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    title,
                                    style: GoogleFonts.roboto(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF17152B),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF3EFFF),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFFC6BCFF),
                                    ),
                                  ),
                                  child: Text(
                                    'Alamat Tersimpan',
                                    style: GoogleFonts.poppins(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFF6B48FC),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (addr.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                addr,
                                style: GoogleFonts.roboto(
                                  fontSize: 11,
                                  color: const Color(0xFF6B6680),
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F0F5)),
            ],
          );
        }),
        if (query.length >= 2) ...[
          if (isLoadingOsm)
            Padding(
              padding:
                  const EdgeInsets.symmetric(vertical: 10.0, horizontal: 6.0),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(Color(0xFF6B48FC)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Mencari lokasi di OpenStreetMap...',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.roboto(
                        fontSize: 11.5,
                        color: const Color(0xFF6B6680),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ...osmResults.map((place) {
            final distLabel = place.formattedDistance;
            return Column(
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onApplyChoice(
                    place.formattedAddress,
                    lat: place.lat,
                    lng: place.lng,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        vertical: 10.0, horizontal: 6.0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2.0),
                          child: Icon(
                            Icons.location_on_rounded,
                            color: isPickup
                                ? const Color(0xFF22C55E)
                                : const Color(0xFF6B48FC),
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      place.title,
                                      style: GoogleFonts.roboto(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: const Color(0xFF17152B),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (distLabel != null) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF0FDF4),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: const Color(0xFF86EFAC),
                                        ),
                                      ),
                                      child: Text(
                                        distLabel,
                                        style: GoogleFonts.roboto(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w700,
                                          color: const Color(0xFF16A34A),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              if (place.subtitle.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  place.subtitle,
                                  style: GoogleFonts.roboto(
                                    fontSize: 11,
                                    color: const Color(0xFF6B6680),
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFF1F0F5)),
              ],
            );
          }),
        ],
        if (!isLoadingOsm && savedMatches.isEmpty && osmResults.isEmpty)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onApplyChoice(query),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(vertical: 10.0, horizontal: 6.0),
              child: Row(
                children: [
                  Icon(
                    Icons.edit_location_alt_rounded,
                    color: isPickup
                        ? const Color(0xFF22C55E)
                        : const Color(0xFF6B48FC),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Gunakan alamat "$query"',
                      style: GoogleFonts.roboto(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF17152B),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class LocationPickerSavedAddressesList extends StatelessWidget {
  final List<Map<String, dynamic>> displayAddresses;
  final void Function(String address, double? lat, double? lng) onSelectAddress;

  const LocationPickerSavedAddressesList({
    super.key,
    required this.displayAddresses,
    required this.onSelectAddress,
  });

  @override
  Widget build(BuildContext context) {
    if (displayAddresses.isEmpty) {
      return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F6FF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFE5DEFF)),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.location_on_outlined,
              color: Color(0xFF6B48FC),
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Belum ada alamat tersimpan. Ketik alamat di kolom atas untuk mencari lokasi via OpenStreetMap atau tekan ikon GPS.',
                style: GoogleFonts.roboto(
                  fontSize: 11.5,
                  color: const Color(0xFF6B6680),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: displayAddresses.map((addr) {
        final lat = (addr['lat'] as num?)?.toDouble();
        final lng = (addr['lng'] as num?)?.toDouble();
        final distStr = (addr['dist'] as String? ?? '').trim();
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFE1DAFE), Color(0xFFE1DAFE), Colors.white],
              stops: [0.0, 0.45, 1.0],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFC7BCFE), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              splashColor: const Color(0xFF6B48FC).withValues(alpha: 0.12),
              highlightColor: const Color(0xFF6B48FC).withValues(alpha: 0.08),
              onTap: () => onSelectAddress(addr['addr'] as String, lat, lng),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: 14.0, vertical: 12.0),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 4.0, right: 6.0),
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: Center(
                          child: addr['asset'] != null
                              ? Image.asset(
                                  addr['asset'] as String,
                                  width: 22,
                                  height: 22,
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.medium,
                                  errorBuilder: (_, _, _) => Icon(
                                    addr['icon'] as IconData,
                                    size: 20,
                                    color: const Color(0xFF17152B),
                                  ),
                                )
                              : Icon(
                                  addr['icon'] as IconData,
                                  size: 20,
                                  color: const Color(0xFF17152B),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            addr['label'] as String,
                            style: GoogleFonts.roboto(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF17152B),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            addr['addr'] as String,
                            style: GoogleFonts.roboto(
                              fontSize: 11,
                              color: const Color(0xFF6B6680),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (distStr.isNotEmpty)
                      Text(
                        distStr,
                        style: GoogleFonts.roboto(
                          fontSize: 11,
                          color: const Color(0xFF6B6680),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

