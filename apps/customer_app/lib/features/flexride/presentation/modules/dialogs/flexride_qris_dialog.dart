import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/widgets/bank_va_widgets.dart';
import 'package:rideon/core/widgets/qris_matrix_image.dart';
import 'package:url_launcher/url_launcher.dart';

String _formatPrice(int amount) {
  return amount.toString().replaceAllMapped(
        RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
        (m) => '${m[1]}.',
      );
}

Future<bool> showFlexRideQrisPaymentDialog(
  BuildContext context, {
  required String orderId,
  required QrisPaymentResult initialQris,
}) async {
  QrisPaymentResult qris = initialQris;
  bool checking = false;
  Timer? pollTimer;
  StreamSubscription<DatabaseEvent>? qrisRtdbSub;

  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (ctx, setDlgState) {
          Future<void> pollOnce() async {
            if (checking) return;
            checking = true;
            try {
              if (qris.referenceId.isNotEmpty) {
                final updated =
                    await CustomerApiService().getQrisStatus(qris.referenceId);
                qris = updated;
                if (updated.isPaid && dialogCtx.mounted) {
                  pollTimer?.cancel();
                  qrisRtdbSub?.cancel();
                  Navigator.of(dialogCtx).pop(true);
                  return;
                }
              }
              final ord = await CustomerApiService().getOrder(orderId);
              if ((ord.paymentStatus.toUpperCase() == 'PAID' ||
                      ord.status.toUpperCase() == 'SEARCHING_DRIVER') &&
                  dialogCtx.mounted) {
                pollTimer?.cancel();
                qrisRtdbSub?.cancel();
                Navigator.of(dialogCtx).pop(true);
                return;
              }
            } catch (_) {} finally {
              checking = false;
            }
          }

          if (qrisRtdbSub == null && Firebase.apps.isNotEmpty) {
            qrisRtdbSub = FirebaseDatabase.instance
                .ref('live_orders/$orderId')
                .onValue
                .listen((event) {
              final raw = event.snapshot.value;
              if (raw is Map && dialogCtx.mounted) {
                final pay =
                    (raw['payment_status'] ?? '').toString().toUpperCase();
                final st = (raw['status'] ?? '').toString().toUpperCase();
                if (pay == 'PAID' ||
                    pay == 'SETTLEMENT' ||
                    st == 'SEARCHING_DRIVER') {
                  pollTimer?.cancel();
                  qrisRtdbSub?.cancel();
                  Navigator.of(dialogCtx).pop(true);
                }
              }
            }, onError: (_) {});
          }

          pollTimer ??= Timer.periodic(
            const Duration(seconds: 4),
            (_) => pollOnce(),
          );

          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              qris.hasVirtualAccount
                  ? 'Pembayaran Virtual Account'
                  : (qris.hasMidtransSnap
                      ? 'Pembayaran Midtrans FlexRide'
                      : 'Pembayaran QRIS FlexRide'),
              style: GoogleFonts.poppins(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF17152B),
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (qris.hasMidtransSnap && !qris.hasVirtualAccount) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0EDFF),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        qris.isSandbox
                            ? 'Midtrans Sandbox • QRIS / VA / E-Wallet'
                            : 'Midtrans • QRIS / VA / E-Wallet',
                        style: GoogleFonts.poppins(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF6B48FC),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    'Pembayaran: Rp ${_formatPrice(qris.payableAmount)}',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF6B48FC),
                    ),
                  ),
                  if (qris.hasVirtualAccount) ...[
                    const SizedBox(height: 12),
                    VaPaymentDetailBox(payment: qris),
                  ] else ...[
                    if (qris.hasMidtransSnap) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: () async {
                            final uri = Uri.tryParse(qris.snapRedirectUrl);
                            if (uri == null) return;
                            final opened = await launchUrl(
                              uri,
                              mode: LaunchMode.inAppBrowserView,
                            );
                            if (!opened) {
                              await launchUrl(
                                uri,
                                mode: LaunchMode.externalApplication,
                              );
                            }
                          },
                          icon: const Icon(Icons.payment_rounded, size: 18),
                          label: Text(
                            qris.isSandbox
                                ? 'Bayar via Midtrans (Sandbox)'
                                : 'Bayar via Midtrans',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF6B48FC),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    QrisMatrixImage(
                      qrPngBase64: qris.qrPngBase64,
                      qrSvg: qris.qrSvg,
                      size: 185,
                    ),
                    const SizedBox(height: 10),
                    if (qris.referenceId.isNotEmpty)
                      Text(
                        'Ref: ${qris.referenceId}',
                        style: GoogleFonts.roboto(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B6680),
                        ),
                      ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  pollTimer?.cancel();
                  qrisRtdbSub?.cancel();
                  Navigator.of(dialogCtx).pop(false);
                },
                child: const Text('Tutup'),
              ),
              FilledButton(
                onPressed: pollOnce,
                child: const Text('Cek Status'),
              ),
            ],
          );
        },
      );
    },
  );
  pollTimer?.cancel();
  qrisRtdbSub?.cancel();
  if (result != true && !CustomerApiService.enableLocalFallback) {
    unawaited(
      CustomerApiService()
          .cancelOrder(
            orderId,
            reason: 'Pelanggan menutup pembayaran QRIS sebelum lunas',
          )
          .catchError((_) {}),
    );
  }
  return result == true;
}

