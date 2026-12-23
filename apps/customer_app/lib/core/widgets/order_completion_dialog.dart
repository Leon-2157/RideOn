import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../models/customer_models.dart';
import '../services/customer_api_service.dart';
import 'order_rating_section.dart';

Future<void> showOrderCompletionDialog(
  BuildContext context, {
  required String? orderId,
  required Set<String> services,
  required String completedTitle,
  String? completedSubtitle,
  required List<(String, String)> Function(CustomerOrder?) details,
  required String orderCode,
  String orderCodeLabel = 'Nomor Pesanan',
  required String totalLabel,
  required int previewTotal,
  bool live = true,
  Key? finishKey,
  required VoidCallback onFinish,
}) async {
  final api = CustomerApiService();
  final generation = api.sessionGeneration;
  final owner = api.cachedUserId;
  final id = orderId ?? '';
  final preview = CustomerApiService.enableLocalFallback && id.isEmpty;
  bool current() =>
      live &&
      !CustomerApiService.enableLocalFallback &&
      owner != null &&
      api.hasSession &&
      api.sessionGeneration == generation &&
      api.cachedUserId == owner;

  final finished = await showGeneralDialog<bool>(
    context: context,
    barrierLabel: 'Rincian pesanan',
    barrierColor: Colors.black.withValues(alpha: 0.5),
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (_, _, _) => _OrderCompletionDialog(
      id: id,
      owner: owner,
      current: current,
      services: services,
      completedTitle: completedTitle,
      completedSubtitle: completedSubtitle,
      details: details,
      orderCode: orderCode,
      orderCodeLabel: orderCodeLabel,
      totalLabel: totalLabel,
      preview: preview,
      previewTotal: previewTotal,
      finishKey: finishKey,
    ),
  );
  if (finished == true &&
      context.mounted &&
      (current() || (preview && api.sessionGeneration == generation))) {
    onFinish();
  }
}

class _OrderCompletionDialog extends StatefulWidget {
  final String id;
  final String? owner;
  final bool Function() current;
  final Set<String> services;
  final String completedTitle;
  final String? completedSubtitle;
  final List<(String, String)> Function(CustomerOrder?) details;
  final String orderCode;
  final String orderCodeLabel;
  final String totalLabel;
  final bool preview;
  final int previewTotal;
  final Key? finishKey;

  const _OrderCompletionDialog({
    required this.id,
    required this.owner,
    required this.current,
    required this.services,
    required this.completedTitle,
    required this.completedSubtitle,
    required this.details,
    required this.orderCode,
    required this.orderCodeLabel,
    required this.totalLabel,
    required this.preview,
    required this.previewTotal,
    this.finishKey,
  });

  @override
  State<_OrderCompletionDialog> createState() => _OrderCompletionDialogState();
}

class _OrderCompletionDialogState extends State<_OrderCompletionDialog> {
  final _api = CustomerApiService();
  CustomerOrder? _order;
  bool _checking = false;

  bool get _canCheck =>
      widget.current() && RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(widget.id);

  @override
  void initState() {
    super.initState();
    if (_canCheck) _check();
  }

  Future<void> _check() async {
    if (!_canCheck || _checking) return;
    setState(() {
      _order = null;
      _checking = true;
    });
    CustomerOrder? verified;
    try {
      final order = await _api.getOrder(widget.id);
      if (order.id == widget.id &&
          order.customerId == widget.owner &&
          widget.services.contains(order.serviceType) &&
          order.status.isNotEmpty) {
        verified = order;
      }
    } catch (_) {
      // An unavailable order is not evidence of completion or payment.
    }
    if (!mounted || !widget.current()) return;
    setState(() {
      _order = verified;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _api.sessionChanges,
    builder: (context, child) {
      final order = widget.current() ? _order : null;
      final complete = widget.preview || order?.status == 'COMPLETED';
      final cancelled = order?.status == 'CANCELLED';
      final (title, subtitle) = switch ((complete, order?.status)) {
        (true, _) => (widget.completedTitle, widget.completedSubtitle),
        (_, 'DELIVERED') => (
          'Pesanan Telah Sampai',
          'Penyelesaian pesanan belum dikonfirmasi.',
        ),
        (_, 'CANCELLED') => ('Pesanan Dibatalkan', null),
        (_, null) => (
          'Rincian Pesanan',
          _checking && _canCheck
              ? 'Memeriksa status pesanan…'
              : 'Status pesanan belum dapat dikonfirmasi.',
        ),
        _ => ('Pesanan Belum Selesai', null),
      };
      return SafeArea(
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: complete
                            ? const Color(0xFFE8F9EE)
                            : const Color(0xFFF3EFFF),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: complete
                              ? const Color(0xFF6CE19B)
                              : AppColors.secondary,
                          width: 2,
                        ),
                      ),
                      child: Icon(
                        complete
                            ? Icons.check_rounded
                            : cancelled
                            ? Icons.close_rounded
                            : Icons.schedule_rounded,
                        color: complete
                            ? const Color(0xFF27AE60)
                            : AppColors.primary,
                        size: 32,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.dark,
                      ),
                    ),
                    if (subtitle != null) _caption(subtitle),
                    if (order != null || widget.preview) ...[
                      const SizedBox(height: 14),
                      _details(order),
                    ],
                    if (order != null) ...[
                      const SizedBox(height: 12),
                      OrderRatingSection(order: order),
                    ],
                    if (_canCheck && !_checking && order?.isTerminal != true)
                      TextButton(
                        onPressed: _check,
                        child: const Text('Cek status pesanan'),
                      ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        key: widget.finishKey,
                        onPressed: () {
                          if (ModalRoute.of(context)?.isCurrent != true) return;
                          Navigator.of(context).pop(
                            complete && (widget.preview || widget.current()),
                          );
                        },
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          elevation: 0,
                          foregroundColor: Colors.white,
                          backgroundColor: AppColors.dark,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          complete ? 'Selesai' : 'Tutup',
                          style: GoogleFonts.roboto(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _details(CustomerOrder? order) {
    final total = widget.preview
        ? widget.previewTotal
        : order?.hasCustomerTotal == true
        ? order!.totalCustomerPay
        : null;
    final code = order?.orderCode ?? widget.orderCode;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF9F8FD),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8E5F5)),
      ),
      child: Column(
        children: [
          for (final (label, value) in widget.details(order))
            _detailRow(label, value),
          if (order != null) _detailRow('Status Pembayaran', _payment(order)),
          const Divider(color: Color(0xFFECEAF5)),
          _caption(widget.orderCodeLabel),
          Text(
            code.isEmpty ? '—' : code,
            style: GoogleFonts.poppins(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: AppColors.dark,
            ),
          ),
          const SizedBox(height: 6),
          _caption(widget.totalLabel),
          Text(
            total == null ? '—' : 'Rp ${_formatAmount(total)}',
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(child: _caption(label)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value.isEmpty ? '—' : value,
            textAlign: TextAlign.end,
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppColors.dark,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _caption(String text) => Text(
    text,
    textAlign: TextAlign.center,
    style: GoogleFonts.roboto(fontSize: 11.5, color: const Color(0xFF6B6680)),
  );

  String _payment(CustomerOrder order) {
    if (order.paymentOutcome == 'ZERO_DUE' &&
        order.hasCustomerTotal &&
        order.totalCustomerPay == 0) {
      return 'Tidak perlu pembayaran';
    }
    final method = switch (order.paymentMethod) {
      'CASH' => 'Tunai',
      'QRIS' => 'QRIS',
      _ => null,
    };
    final status = switch (order.paymentStatus) {
      'PAID' => 'Pembayaran tercatat',
      'RECEIVED' => 'Diterima, menunggu konfirmasi pelunasan',
      'REVIEW' => 'Pembayaran sedang ditinjau',
      'PENDING' ||
      'UNPAID' when order.isTerminal => 'Pembayaran belum tercatat',
      'PENDING' || 'UNPAID' when method != null =>
        'Menunggu konfirmasi ${method == 'Tunai' ? 'tunai' : method}',
      _ => 'Status pembayaran belum diketahui',
    };
    return method == null ? status : '$method · $status';
  }

  String _formatAmount(int amount) => amount.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (match) => '${match[1]}.',
  );
}
