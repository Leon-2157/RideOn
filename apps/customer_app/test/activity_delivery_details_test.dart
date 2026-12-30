import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/features/aktivitas/presentation/modules/receipt/activity_delivery_details.dart';

void main() {
  testWidgets(
    'ActivityDeliveryDetails aligns dropoff icon with dropoff label even when pickup address wraps across many lines',
    (WidgetTester tester) async {
      const longPickupAddress =
          'Jl. Medan - Banda Aceh Km 275, Komplek Pertokoan Krueng Geukueh No. 18, '
          'Kecamatan Dewantara, Kabupaten Aceh Utara, Provinsi Aceh 24354';

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 340,
              child: ActivityDeliveryDetails(
                serviceType: 'FlexFood',
                pickupLabel: 'Alamat restoran',
                dropoffLabel: 'Alamat pengiriman',
                restaurantAddress: longPickupAddress,
                destinationAddress: 'Jl. Kampus Unimal Bukit Indah No. 5',
                distanceKm: 2.4,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pickupIconFinder = find.byType(Image);
      final dropoffIconFinder = find.byIcon(Icons.radio_button_checked_rounded);
      final pickupLabelFinder = find.text('Alamat restoran');
      final dropoffLabelFinder = find.text('Alamat pengiriman • 2.4 km');

      expect(pickupIconFinder, findsOneWidget);
      expect(dropoffIconFinder, findsOneWidget);
      expect(pickupLabelFinder, findsOneWidget);
      expect(dropoffLabelFinder, findsOneWidget);

      final pickupIconRect = tester.getRect(pickupIconFinder);
      final dropoffIconRect = tester.getRect(dropoffIconFinder);
      final pickupLabelRect = tester.getRect(pickupLabelFinder);
      final dropoffLabelRect = tester.getRect(dropoffLabelFinder);

      // Pickup & dropoff icons are vertically aligned with their respective labels.
      expect(pickupIconRect.top, closeTo(pickupLabelRect.top, 2.0));
      expect(dropoffIconRect.top, closeTo(dropoffLabelRect.top, 2.0));

      // Pickup & dropoff icons share the same horizontal center.
      expect(pickupIconRect.center.dx, closeTo(dropoffIconRect.center.dx, 0.5));

      // Dashed line CustomPaint sits between pickup and dropoff icons and stretches dynamically.
      final dashedPaintFinder = find.descendant(
        of: find.byType(ActivityDeliveryDetails),
        matching: find.byType(CustomPaint),
      );
      expect(dashedPaintFinder, findsOneWidget);
      final dashedRect = tester.getRect(dashedPaintFinder);
      expect(dashedRect.center.dx, closeTo(pickupIconRect.center.dx, 0.5));
      expect(dashedRect.top, greaterThan(pickupIconRect.bottom));
      expect(dashedRect.bottom, lessThan(dropoffIconRect.top));
      expect(dashedRect.height, greaterThan(40));

      // Both icons use AppColors.primary.
      final pickupImage = tester.widget<Image>(pickupIconFinder);
      expect(pickupImage.color, AppColors.primary);

      final dropoffIcon = tester.widget<Icon>(dropoffIconFinder);
      expect(dropoffIcon.color, AppColors.primary);
    },
  );

  testWidgets(
    'ActivityDeliveryDetails keeps dashed line proportional for short 1-line pickup address',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 340,
              child: ActivityDeliveryDetails(
                serviceType: 'FlexRide',
                pickupLabel: 'Titik penjemputan',
                dropoffLabel: 'Tujuan perjalanan',
                restaurantAddress: 'Kampus Unimal',
                destinationAddress: 'Pasar Inpres',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final pickupIconRect = tester.getRect(find.byType(Image));
      final dropoffIconRect = tester.getRect(
        find.byIcon(Icons.radio_button_checked_rounded),
      );
      final dashedRect = tester.getRect(
        find.descendant(
          of: find.byType(ActivityDeliveryDetails),
          matching: find.byType(CustomPaint),
        ),
      );

      expect(dashedRect.height, greaterThan(10));
      expect(dashedRect.center.dx, closeTo(pickupIconRect.center.dx, 0.5));
      expect(dashedRect.top - pickupIconRect.bottom, closeTo(4.0, 0.5));
      expect(dropoffIconRect.top - dashedRect.bottom, closeTo(4.0, 0.5));
    },
  );
}
