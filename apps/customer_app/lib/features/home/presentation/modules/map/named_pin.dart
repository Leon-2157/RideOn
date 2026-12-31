import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

Marker namedPin({
  required LatLng point,
  required String name,
  required bool driver,
}) {
  final border = driver ? const Color(0xff059669) : const Color(0xff6b48fc);
  final text = driver ? const Color(0xff065f46) : const Color(0xff5432e0);
  return Marker(
    point: point,
    alignment: Alignment.topCenter,
    width: 120,
    height: 72,
    child: Tooltip(
      message: name,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: border),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x240f172a),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: text,
                ),
              ),
            ),
          ),
          const SizedBox(height: 3),
          Stack(
            alignment: Alignment.topCenter,
            children: [
              Icon(Icons.location_on, size: 42, color: border),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: CircleAvatar(
                  radius: 11,
                  backgroundColor: border,
                  child: Icon(
                    driver ? Icons.delivery_dining : Icons.storefront,
                    color: Colors.white,
                    size: 17,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
