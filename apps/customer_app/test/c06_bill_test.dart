import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/features/flexsend/presentation/modules/receipt/send_bill.dart';

void main() {
  test(
    'Klaim talangan tidak membuka kembali pesanan atau menandainya lunas',
    () {
      final order = CustomerOrder.fromJson({
        'id': 'qa-claim',
        'service_type': 'FLEX_SEND',
        'status': 'TALANGAN_CLAIMED',
        'payment_status': 'UNPAID',
      });
      expect(order.isActive, isFalse);
      expect(order.paymentStatus, 'UNPAID');
      expect(order.canApproveReceipt, isFalse);
    },
  );

  testWidgets(
    'QA-05: broken proof can be rejected, revision shows old proof separately',
    (tester) async {
      final broken = <String, dynamic>{
        'location_index': 0,
        'actual_amount': 10000,
        'parking_fee': 0,
        'receipt_photo_url': '/uploads/not-private.png',
      };
      final raw = <String, dynamic>{
        'id': 'qa-send',
        'service_type': 'FLEX_SEND',
        'order_version': 4,
        'status': 'DRIVER_AT_PICKUP',
        'payment_method': 'CASH',
        'payment_status': 'UNPAID',
        'receipt_status': 'PENDING_APPROVAL',
        'talangan_actual_amount': 10000,
        'actual_reported': true,
        'total_customer_pay': 25000,
        'proposed_total': 20000,
        'shopping_locations': [
          {'name': 'QA', 'lat': 5, 'lng': 97},
        ],
        'items': [
          {
            'item_name': 'Jeruk',
            'unit': 'kg',
            'qty': 1,
            'unit_price': 15000,
            'location_index': 0,
          },
        ],
        'receipts': [broken],
      };
      Future<void> show() => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SendBill(
                order: CustomerOrder.fromJson(raw),
                refresh: () async {},
              ),
            ),
          ),
        ),
      );
      await show();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(
        tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
        isNotNull,
      );
      expect(find.text('Minta bantuan QA'), findsOneWidget);
      raw.addAll({'receipt_status': 'REJECTED', 'order_version': 5});
      await show();
      expect(find.textContaining('Tunggu revisi driver'), findsOneWidget);
      expect(find.text('Usulan ditolak: Rp 20.000'), findsOneWidget);
      expect(find.textContaining('Total terkonfirmasi'), findsNothing);
      expect(find.text('Setujui total usulan'), findsNothing);
      expect(find.text('Tolak dan minta revisi'), findsNothing);
      raw.addAll({
        'receipt_status': 'PENDING_APPROVAL',
        'order_version': 6,
        'talangan_actual_amount': 0,
        'proposed_total': 10000,
        'receipts': [
          {'location_index': 0, 'actual_amount': 0, 'parking_fee': 0},
        ],
        'receipt_history': [
          {...broken, 'rejected_version': 5, 'rejected_total': 20000},
        ],
      });
      await show();
      expect(find.textContaining('Nota direvisi'), findsOneWidget);
      expect(find.text('Total usulan: Rp 10.000'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      await tester.tap(find.text('Riwayat nota ditolak'));
      await tester.pumpAndSettle();
      expect(find.text('Lihat nota sebelumnya'), findsOneWidget);
      expect(find.text('Lihat nota'), findsNothing);
    },
    skip: !CustomerEnvironment.qa,
  );

  testWidgets(
    'QA-05 separates an unknown amount from zero and the proposed amount',
    (tester) async {
      final raw = <String, dynamic>{
        'service_type': 'FLEX_SEND',
        'order_code': 'QA',
        'status': 'DRIVER_AT_PICKUP',
        'talangan_est_amount': 15000,
        'talangan_actual_amount': 0,
        'total_customer_pay': 25000,
        'delivery_fee': 8000,
        'app_service_fee': 2000,
        'shopping_locations': [
          {'name': 'A', 'lat': 5, 'lng': 97},
        ],
        'items': [
          for (final unit in ['kg', 'buah'])
            {
              'item_name': 'Jeruk',
              'qty': 2,
              'unit': unit,
              'location_index': 0,
              'unit_price': 1000,
            },
        ],
      };
      Future<void> show() => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SendBill(
                order: CustomerOrder.fromJson(raw),
                refresh: () async {},
              ),
            ),
          ),
        ),
      );
      await show();
      expect(find.text('Menunggu nota driver'), findsOneWidget);
      expect(find.textContaining('2 kg Jeruk'), findsOneWidget);
      expect(find.textContaining('2 buah Jeruk'), findsOneWidget);
      raw.addAll({
        'receipt_status': 'CONFIRMED',
        'actual_reported': true,
        'total_customer_pay': 10000,
      });
      await show();
      expect(find.text('Belanja aktual: Rp 0'), findsOneWidget);
      expect(find.text('Total terkonfirmasi: Rp 10.000'), findsOneWidget);
      raw.addAll({
        'receipt_status': 'PENDING_APPROVAL',
        'talangan_est_amount': 35000,
        'talangan_actual_amount': 30000,
        'parking_fee': 2000,
        'total_customer_pay': 48000,
        'proposed_total': 45000,
      });
      await show();
      expect(find.text('Total usulan: Rp 45.000'), findsOneWidget);
      expect(find.text('Total sebelumnya: Rp 48.000'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
    },
  );
}
