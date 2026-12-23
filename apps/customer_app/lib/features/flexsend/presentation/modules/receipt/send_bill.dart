import 'package:flutter/material.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/customer_environment.dart';
import 'package:rideon/core/widgets/private_media_image.dart';

class SendBill extends StatefulWidget {
  final CustomerOrder order;
  final Future<void> Function() refresh;
  const SendBill({super.key, required this.order, required this.refresh});
  @override
  State<SendBill> createState() => _SendBillState();
}

class _SendBillState extends State<SendBill> {
  bool _busy = false;
  String? _error;
  bool _ticketConfirmed = false;

  @override
  void didUpdateWidget(SendBill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.order.id != oldWidget.order.id ||
        widget.order.orderVersion != oldWidget.order.orderVersion) {
      _error = null;
      _ticketConfirmed = false;
    }
  }

  String money(int amount) =>
      'Rp ${amount.toString().replaceAllMapped(RegExp(r"(\d{1,3})(?=(\d{3})+(?!\d))"), (m) => "${m[1]}.")}';
  Future<void> _review(
    CustomerOrder snapshot,
    Future<void> Function(CustomerOrder) action, {
    bool help = false,
  }) async {
    if (_busy) return;
    bool current() =>
        mounted &&
        widget.order.id == snapshot.id &&
        widget.order.orderVersion == snapshot.orderVersion;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action(snapshot);
      if (help && current()) _ticketConfirmed = true;
    } catch (_) {
      if (current()) {
        _error = help
            ? 'Tiket belum terkonfirmasi. Perbarui nota sebelum mencoba lagi.'
            : 'Keputusan belum terkonfirmasi. Perbarui dan periksa nota terbaru.';
      }
    } finally {
      if (current()) {
        try {
          await widget.refresh();
        } catch (_) {
          if (current()) {
            _error = 'Gagal memuat nota. Periksa koneksi dan perbarui.';
          }
        }
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _proof(String title, String url) => TextButton.icon(
    icon: const Icon(Icons.receipt_long),
    label: Text(title),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (_) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(title: Text(title), leading: const CloseButton()),
          body: Center(
            child: InteractiveViewer(
              child: PrivateMediaImage(
                reference: url,
                fallback: const Text('Bukti tidak dapat dimuat.'),
                loading: const CircularProgressIndicator(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  Widget _line(CustomerOrderItem item) => Text(
    '${item.qty}${item.unit.isEmpty ? 'x' : ' ${item.unit}'} ${item.itemName} • estimasi ${money(item.effectiveSubtotal)}${item.notes.isEmpty ? '' : ' · ${item.notes}'}',
  );

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    final reported = o.actualReported;
    final pending = o.pendingReceipt;
    final rejected = o.rejectedReceipt;
    final api = CustomerApiService();
    final amount = pending || rejected
        ? o.proposedTotal
        : o.hasCustomerTotal
        ? o.totalCustomerPay
        : null;
    final delta = o.talanganActualAmount + o.parkingFee - o.talanganEstAmount;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Nota belanja • ${o.orderCode}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('Status: ${o.status}'),
            for (final (index, stop) in o.shoppingLocations.indexed) ...[
              const Divider(),
              Text(
                '${index + 1}. ${stop.name}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (stop.notes.isNotEmpty) Text(stop.notes),
              for (final i in o.items.where((i) => i.locationIndex == index))
                _line(i),
              for (final r in o.receipts.where(
                (r) => r.locationIndex == index,
              )) ...[
                if (r.notes.isNotEmpty) Text(r.notes),
                if (r.actualAmount != null)
                  Text('Belanja: ${money(r.actualAmount!)}'),
                if (r.parkingFee != null)
                  Text('Parkir: ${money(r.parkingFee!)}'),
                if (r.receiptPhotoUrl.isNotEmpty)
                  _proof('Lihat nota', r.receiptPhotoUrl),
                if (r.parkingPhotoUrl.isNotEmpty)
                  _proof('Lihat bukti parkir', r.parkingPhotoUrl),
              ],
            ],
            for (final i in o.items.where(
              (i) =>
                  i.locationIndex == null ||
                  i.locationIndex! < 0 ||
                  i.locationIndex! >= o.shoppingLocations.length,
            ))
              _line(i),
            if (!o.receipts.any((r) => r.receiptPhotoUrl.isNotEmpty) &&
                o.receiptPhotoUrl.isNotEmpty)
              _proof('Lihat nota arsip', o.receiptPhotoUrl),
            if (!o.receipts.any((r) => r.parkingPhotoUrl.isNotEmpty) &&
                o.parkingPhotoUrl.isNotEmpty)
              _proof('Lihat bukti parkir arsip', o.parkingPhotoUrl),
            if (o.receiptHistory.isNotEmpty)
              ExpansionTile(
                title: const Text('Riwayat nota ditolak'),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final r in o.receiptHistory) ...[
                    Text(
                      'Versi ${r.rejectedVersion} • Lokasi ${r.locationIndex + 1}',
                    ),
                    if (r.rejectedTotal != null)
                      Text('Usulan ditolak: ${money(r.rejectedTotal!)}'),
                    if (r.actualAmount != null)
                      Text('Belanja: ${money(r.actualAmount!)}'),
                    if (r.parkingFee != null)
                      Text('Parkir: ${money(r.parkingFee!)}'),
                    if (r.notes.isNotEmpty) Text(r.notes),
                    if (r.receiptPhotoUrl.isNotEmpty)
                      _proof('Lihat nota sebelumnya', r.receiptPhotoUrl),
                    if (r.parkingPhotoUrl.isNotEmpty)
                      _proof('Lihat parkir sebelumnya', r.parkingPhotoUrl),
                    const Divider(),
                  ],
                ],
              ),
            const Divider(),
            Text('Estimasi belanja: ${money(o.talanganEstAmount)}'),
            if (!reported) ...[
              Text(
                o.isTerminal || o.shoppingLocations.isEmpty
                    ? 'Aktual tidak diketahui'
                    : 'Menunggu nota driver',
              ),
              if (o.talanganActualAmount > 0)
                Text(
                  'Belanja tercatat di arsip: ${money(o.talanganActualAmount)} (belum terverifikasi)',
                ),
              if (o.parkingFee > 0)
                Text(
                  'Parkir tercatat di arsip: ${money(o.parkingFee)} (belum terverifikasi)',
                ),
            ] else ...[
              Text('Belanja aktual: ${money(o.talanganActualAmount)}'),
              Text('Parkir: ${money(o.parkingFee)}'),
              Text(
                'Selisih belanja dan parkir: ${delta > 0 ? "+" : ""}${money(delta)}',
              ),
            ],
            Text('Ongkir termasuk singgah: ${money(o.deliveryFee)}'),
            if (o.extraStopFee > 0)
              Text('Di antaranya biaya singgah: ${money(o.extraStopFee)}'),
            Text('Biaya aplikasi: ${money(o.appServiceFee)}'),
            if (o.discountAmount > 0)
              Text(
                'Diskon${o.promoCode.isEmpty ? '' : ' (${o.promoCode})'}: ${money(o.discountAmount)}',
              ),
            if ((pending || rejected) && o.hasCustomerTotal)
              Text('Total sebelumnya: ${money(o.totalCustomerPay)}'),
            if (amount != null)
              Text(
                '${rejected
                    ? "Usulan ditolak"
                    : pending
                    ? "Total usulan"
                    : reported
                    ? "Total terkonfirmasi"
                    : o.isTerminal
                    ? "Total tercatat"
                    : "Estimasi total"}: ${money(amount)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            if (pending || rejected) Text('Versi nota: ${o.orderVersion}'),
            if (rejected)
              const Text(
                'Nota ditolak. Tunggu revisi driver. Setiap revisi perlu persetujuan baru.',
              ),
            if (pending) ...[
              Text(
                o.receiptHistory.isEmpty
                    ? 'Periksa barang, parkir dan bukti. Jangan setujui jika bukti tidak terbaca.'
                    : 'Nota direvisi. Periksa kembali barang, parkir dan bukti sebelum menyetujui.',
              ),
              FilledButton(
                onPressed: !_busy && api.canApproveReceipt(o)
                    ? () => _review(o, api.approveReceipt)
                    : null,
                child: const Text('Setujui total usulan'),
              ),
              if (CustomerEnvironment.qa)
                OutlinedButton(
                  onPressed: !_busy && o.canReviewReceipt
                      ? () => _review(o, api.rejectReceipt)
                      : null,
                  child: const Text('Tolak dan minta revisi'),
                ),
            ],
            if (CustomerEnvironment.qa && o.canReviewReceipt) ...[
              const Text(
                'Menunggu tidak berarti setuju. Total tidak berubah otomatis. Jika terkendala, minta bantuan QA tanpa mengirim foto atau data pribadi.',
              ),
              if (_ticketConfirmed)
                const Text(
                  'Tiket bantuan QA tercatat. Status nota tidak berubah.',
                )
              else
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _review(o, api.escalateReceipt, help: true),
                  child: const Text('Minta bantuan QA'),
                ),
            ],
            if (_error != null) Text(_error!),
            if (_busy) const LinearProgressIndicator(),
            TextButton(
              onPressed: _busy ? null : widget.refresh,
              child: const Text('Perbarui nota'),
            ),
          ],
        ),
      ),
    );
  }
}
