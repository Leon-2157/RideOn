import 'package:flutter/material.dart';

import '../services/customer_api_service.dart';

mixin DriverSearchGuard<T extends StatefulWidget> on State<T> {
  bool _confirming = false;
  bool get isSearching;
  String? get searchOrderId;
  void onSearchCancelled();

  Widget guardBack(Widget child) => PopScope(
    canPop: !isSearching,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && isSearching) confirmCancellation();
    },
    child: child,
  );

  Future<void> confirmCancellation() async {
    if (_confirming || !isSearching) return;
    final id = searchOrderId;
    _confirming = true;
    try {
      final cancel = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Batalkan pesanan?'),
          content: const Text(
            'Jika belum ada driver yang menerima, pesanan dan pencarian driver akan dibatalkan.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Tetap menunggu'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Batalkan pesanan'),
            ),
          ],
        ),
      );
      if (!mounted || !isSearching || cancel != true || searchOrderId != id) {
        return;
      }
      if (!CustomerApiService.enableLocalFallback) {
        if (id == null || id.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Pesanan sedang dibuat. Coba lagi sebentar.'),
            ),
          );
          return;
        }
        await CustomerApiService().cancelOrder(id, onlyIfUnassigned: true);
      }
      if (mounted && searchOrderId == id) onSearchCancelled();
    } catch (e) {
      if (!mounted) return;
      final message = e is CustomerApiException && e.statusCode == 409
          ? 'Status pesanan berubah. Periksa kembali informasi driver.'
          : 'Pembatalan belum dikonfirmasi. Periksa koneksi dan coba lagi.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      _confirming = false;
    }
  }
}
