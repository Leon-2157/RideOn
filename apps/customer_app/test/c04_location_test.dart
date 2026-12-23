import 'package:flutter_test/flutter_test.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';

void main() {
  test(
    'Driver GPS ignores older events and clears offline or expired pins',
    () {
      final now = DateTime.utc(2026);
      final ts = now.millisecondsSinceEpoch;
      final event = <String, dynamic>{
        'driver_id': 'A',
        'updated_at': ts,
        'lat': 5,
        'lng': 97,
        'is_online': true,
      };
      expect(
        OrderLocation.driverUpdate(event, 'A', 0, now: now)?.pin,
        isNotNull,
      );
      expect(OrderLocation.driverUpdate(event, 'B', 0, now: now), isNull);
      final later = now.add(const Duration(seconds: 1));
      final offline = OrderLocation.driverUpdate(
        {...event, 'updated_at': ts + 1, 'is_online': false},
        'A',
        ts,
        now: later,
      )!;
      expect(offline.pin, isNull);
      expect(
        OrderLocation.driverUpdate(event, 'A', offline.timestamp, now: later),
        isNull,
      );
      expect(
        OrderLocation.driverUpdate(
          event,
          'A',
          0,
          now: now.add(OrderLocation.maxGpsAge),
        )!.pin,
        isNull,
      );
    },
  );
  test(
    'U04: no personal distance without origin, including cached search',
    () async {
      final service = OsmNominatimService(
        httpGetOverride: (uri) async =>
            '[{"lat":"5.1","lon":"97.1","display_name":"QA Place, Indonesia"}]',
      );
      expect(
        (await service.searchPlaces('QA Place')).single.distanceKm,
        isNull,
      );
      expect(
        (await service.searchPlaces(
          'QA Place',
          nearLat: 5,
          nearLng: 97,
        )).single.distanceKm,
        isPositive,
      );
      expect(
        (await service.searchPlaces('QA Place')).single.distanceKm,
        isNull,
      );
    },
  );
  test(
    'edited, expired, and camera-center locations cannot authorize a fare',
    () {
      final now = DateTime.utc(2026);
      final choice = OrderLocation.select(
        label: 'Tujuan',
        address: 'A',
        lat: 5,
        lng: 97,
        source: PinSource.gps,
        updatedAt: now,
        now: now,
      )!;
      expect(choice.matches('A', now: now), isTrue);
      expect(choice.matches('B', now: now), isFalse);
      expect(
        choice.matches('A', now: now.add(const Duration(minutes: 3))),
        isFalse,
      );
      expect(OrderLocation.validPoint(-2.5, 118), isFalse);
    },
  );
}
