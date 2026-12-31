import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../data/toko_state.dart';
import '../../models/store_wallet_model.dart';
import '../../services/toko_api_service.dart';
import '../../theme/app_colors.dart';
import '../../widgets/qris_matrix_image.dart';
import '../../widgets/toko_ai_cs_sheet.dart';

class TokoFinanceScreen extends StatefulWidget {
  const TokoFinanceScreen({super.key});

  @override
  State<TokoFinanceScreen> createState() => _TokoFinanceScreenState();
}

class _TokoFinanceScreenState extends State<TokoFinanceScreen> {
  String _activeFilter = 'Semua';
  String _reportPeriod = 'Harian';
  bool _loadingInsight = false;
  String? _aiSalesInsight;

  @override
  void initState() {
    super.initState();
    _loadWallet();
  }

  Future<void> _loadWallet() async {
    final api = TokoApiService();
    final storeId = TokoState.storeId;
    if (!api.hasSession || storeId == null || storeId.isEmpty) return;
    try {
      final w = await api.getStoreWallet(storeId);
      if (!mounted) return;
      TokoState.balance.value = w.balance;
      if (w.bankName.isNotEmpty) {
        TokoState.bankName.value = w.bankName;
        if (w.bankAccountNumber.length >= 4) {
          TokoState.bankAccountNumber.value = w.bankAccountNumber;
          TokoState.activeBank.value =
              '${w.bankName} •••• ${w.bankAccountNumber.substring(w.bankAccountNumber.length - 4)}';
        }
      }
      TokoState.transactions.value = w.transactions.map((t) => t.toScreenMap()).toList();
    } catch (_) {}
  }

  Future<void> _generateAiSalesInsight() async {
    setState(() => _loadingInsight = true);
    try {
      await _loadWallet();
      final saldoNow = TokoState.balance.value;
      final saldoStr = saldoNow < 0
          ? '-Rp ${_formatRp(saldoNow.abs())}'
          : 'Rp ${_formatRp(saldoNow)}';
      final reply = await TokoApiService().aiChat(
        sessionId: 'toko-insight-${DateTime.now().millisecondsSinceEpoch}',
        message:
            'Berikan 3 poin singkat insight penjualan dan rekomendasi promo untuk meningkatkan omzet warung saya hari ini berdasarkan data toko aktual. Catatan saldo aktif toko saat ini adalah $saldoStr.',
      );
      if (!mounted) return;
      setState(() => _aiSalesInsight = reply);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memuat AI Sales Insight: $e'), backgroundColor: AppColors.danger),
      );
    } finally {
      if (mounted) setState(() => _loadingInsight = false);
    }
  }

  String _formatRp(int amount) {
    return amount.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
  }

  void _showTarikSaldoSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _TarikSaldoSheet(
        maxBalance: TokoState.balance.value,
        activeBank: TokoState.activeBank.value,
        onProceedToPin: (amount) {
          _showPinVerificationDialog(amount);
        },
      ),
    );
  }

  void _showPinVerificationDialog(int amount) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogCtx) => _PinVerificationDialog(
        onVerified: (pin) async {
          final api = TokoApiService();
          final storeId = TokoState.storeId;
          if (api.hasSession && storeId != null && storeId.isNotEmpty) {
            await api.requestWithdrawal(
              storeId: storeId,
              amount: amount,
              bankName: TokoState.bankName.value,
              accountNumber: TokoState.bankAccountNumber.value,
              accountName: TokoState.ownerName.value,
              pin: pin,
            );
            await _loadWallet();
            if (!dialogCtx.mounted) return;
            Navigator.pop(dialogCtx);
            final now = DateTime.now();
            final timeStr = 'Hari ini, ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} WIB';
            if (mounted) _showTarikSuccessDialog(amount, '#WD-LIVE', timeStr);
            return;
          }

          Navigator.pop(dialogCtx);
          if (amount <= 0 || amount > TokoState.balance.value) return;

          final formatted = _formatRp(amount);
          final now = DateTime.now();
          final hh = now.hour.toString().padLeft(2, '0');
          final mm = now.minute.toString().padLeft(2, '0');
          final txId = '#WD-${now.millisecondsSinceEpoch.toString().substring(7)}';
          final timeStr = 'Hari ini, $hh:$mm WIB';
          final bankName = TokoState.activeBank.value.split(' ').first;

          TokoState.balance.value -= amount;
          TokoState.transactions.value = [
            {
              'title': 'Tarik Saldo Berhasil',
              'subtitle': timeStr,
              'target': 'Ke $bankName',
              'amount': '-Rp $formatted',
              'isNegative': true,
            },
            ...TokoState.transactions.value,
          ];

          _showTarikSuccessDialog(amount, txId, timeStr);
        },
      ),
    );
  }

  void _showTarikSuccessDialog(int amount, String txId, String timeStr) {
    final formatted = _formatRp(amount);

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        contentPadding: const EdgeInsets.all(24),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: Color(0xFFDCFCE7),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_rounded, color: AppColors.success, size: 36),
            ),
            const SizedBox(height: 16),
            const Text(
              'Pengajuan Tarik Saldo Berhasil!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Dana Rp $formatted sedang dikirimkan ke rekening ${TokoState.activeBank.value}. Mohon cek mutasi rekening Anda.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
            ),
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  _detailRow('ID Transaksi', txId),
                  const SizedBox(height: 6),
                  _detailRow('Tanggal & Jam', timeStr),
                  const SizedBox(height: 6),
                  _detailRow('Total Ditransfer', 'Rp $formatted', isBold: true),
                ],
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(dialogCtx),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.dark,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text('Selesai', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  void _showTopUpQrisDialog() {
    final presets = [10000, 20000, 50000, 100000, 200000];
    int selectedAmount = 50000;
    String selectedChannel = 'QRIS';
    final customController = TextEditingController();
    bool creating = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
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
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Top Up Saldo Toko',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(sheetCtx),
                      ),
                    ],
                  ),
                  const Text(
                    'Pilih nominal atau masukkan jumlah top up saldo toko.',
                    style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: presets.map((amt) {
                      final isSel = selectedAmount == amt &&
                          customController.text.trim().isEmpty;
                      return ChoiceChip(
                        label: Text('Rp ${_formatRp(amt)}'),
                        selected: isSel,
                        selectedColor: AppColors.primary,
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isSel ? Colors.white : AppColors.textPrimary,
                        ),
                        onSelected: (_) {
                          setSheetState(() {
                            selectedAmount = amt;
                            customController.clear();
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: customController,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'Nominal lain (min. Rp 10.000)',
                      prefixText: 'Rp ',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onChanged: (v) {
                      final parsed = int.tryParse(v.trim());
                      if (parsed != null && parsed > 0) {
                        setSheetState(() => selectedAmount = parsed);
                      }
                    },
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Metode Pembayaran (Midtrans)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          avatar: Icon(
                            Icons.qr_code_2_rounded,
                            size: 16,
                            color: selectedChannel == 'QRIS'
                                ? Colors.white
                                : AppColors.primary,
                          ),
                          label: const Text('QRIS'),
                          selected: selectedChannel == 'QRIS',
                          selectedColor: AppColors.primary,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: selectedChannel == 'QRIS'
                                ? Colors.white
                                : AppColors.textPrimary,
                          ),
                          onSelected: (_) =>
                              setSheetState(() => selectedChannel = 'QRIS'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          avatar: Icon(
                            Icons.account_balance_rounded,
                            size: 16,
                            color: selectedChannel == 'BANK_TRANSFER'
                                ? Colors.white
                                : const Color(0xFF2563EB),
                          ),
                          label: const Text('Transfer Bank'),
                          selected: selectedChannel == 'BANK_TRANSFER',
                          selectedColor: AppColors.primary,
                          labelStyle: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: selectedChannel == 'BANK_TRANSFER'
                                ? Colors.white
                                : AppColors.textPrimary,
                          ),
                          onSelected: (_) => setSheetState(
                            () => selectedChannel = 'BANK_TRANSFER',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const Key('btn_toko_generate_qris'),
                      onPressed: creating
                          ? null
                          : () async {
                              if (selectedAmount < 10000) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Minimal top up Rp 10.000'),
                                    backgroundColor: AppColors.danger,
                                  ),
                                );
                                return;
                              }
                              setSheetState(() => creating = true);
                              try {
                                final qris = await TokoApiService()
                                    .generateTopUpQris(
                                  baseAmount: selectedAmount,
                                  channel: selectedChannel,
                                );
                                if (!sheetCtx.mounted || !mounted) return;
                                Navigator.pop(sheetCtx);
                                _showQrisPaymentDialog(qris);
                              } catch (e) {
                                if (!ctx.mounted) return;
                                setSheetState(() => creating = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Gagal membuat Top Up: $e'),
                                    backgroundColor: AppColors.danger,
                                  ),
                                );
                              }
                            },
                      icon: creating
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              selectedChannel == 'BANK_TRANSFER'
                                  ? Icons.account_balance_rounded
                                  : Icons.qr_code_2_rounded,
                            ),
                      label: Text(
                        creating
                            ? 'Menyiapkan Pembayaran...'
                            : (selectedChannel == 'BANK_TRANSFER'
                                ? 'Lanjut Transfer Bank (VA)'
                                : 'Lanjut Bayar QRIS'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showQrisPaymentDialog(QrisTopUpResult initialQris) {
    var currentQris = initialQris;
    var checking = false;

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Text(
              currentQris.hasMidtransSnap
                  ? (currentQris.isSandbox
                      ? 'Top Up Midtrans (Sandbox)'
                      : 'Top Up Midtrans')
                  : 'Top Up QRIS Dinamis',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Nominal Dasar: Rp ${_formatRp(currentQris.baseAmount)}'),
                  if (currentQris.uniqueCode > 0)
                    Text('Kode Unik: +${currentQris.uniqueCode}'),
                  const SizedBox(height: 6),
                  Text(
                    'Total Pembayaran: Rp ${_formatRp(currentQris.payableAmount)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('Status: ${currentQris.status}'),
                  if (currentQris.hasMidtransSnap) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: () async {
                          final uri = Uri.tryParse(currentQris.snapRedirectUrl);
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
                          currentQris.isSandbox
                              ? 'Bayar via Midtrans (Sandbox)'
                              : 'Bayar via Midtrans',
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Center(
                    child: TokoQrisMatrixImage(
                      qrSvg: currentQris.qrSvg,
                      size: 185,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F5FB),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: SelectableText(
                      currentQris.qrisPayload,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: currentQris.qrisPayload),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Payload QRIS disalin')),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('Salin Payload QRIS'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Tutup'),
              ),
              ElevatedButton(
                onPressed: checking
                    ? null
                    : () async {
                        setDialogState(() => checking = true);
                        try {
                          final latest = await TokoApiService()
                              .getQrisStatus(currentQris.referenceId);
                          if (!ctx.mounted) return;
                          setDialogState(() {
                            currentQris = latest;
                            checking = false;
                          });
                          if (latest.status.toUpperCase() == 'PAID') {
                            Navigator.of(dialogCtx).pop();
                            await _loadWallet();
                            if (!mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Top Up QRIS Rp ${_formatRp(latest.payableAmount)} berhasil!',
                                ),
                                backgroundColor: AppColors.success,
                              ),
                            );
                          }
                        } catch (_) {
                          if (ctx.mounted) {
                            setDialogState(() => checking = false);
                          }
                        }
                      },
                child: Text(checking ? 'Memeriksa...' : 'Cek Status Pembayaran'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showAddBankSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AddBankSheet(
        ownerName: TokoState.ownerName.value.toUpperCase(),
        onSaved: (bankLabel, bankName, accountNumber) {
          TokoState.activeBank.value = bankLabel;
          TokoState.bankName.value = bankName;
          TokoState.bankAccountNumber.value = accountNumber;
        },
      ),
    );
  }

  void _showFinanceSettingsDialog() {
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Pengaturan Keuangan', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _detailRow('Rekening Utama', TokoState.activeBank.value, isBold: true),
            const SizedBox(height: 8),
            _detailRow('Jadwal Pencairan', 'Instan (1×24 jam)'),
            const SizedBox(height: 8),
            _detailRow('Min. Tarik Saldo', 'Rp 10.000'),
            const SizedBox(height: 8),
            _detailRow('Keamanan Penarikan', 'Verifikasi PIN 6 Digit'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(dialogCtx);
              _showAddBankSheet();
            },
            child: const Text('Ubah Rekening'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // ponytail: ListenableBuilder tracks TokoState balance, activeBank, and transaction history; upgrade to API pagination when history grows
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([
            TokoState.balance,
            TokoState.activeBank,
            TokoState.transactions,
          ]),
          builder: (context, _) {
            final formattedBalance = _formatRp(TokoState.balance.value);
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Keuangan',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: IconButton(
                          key: const Key('btn_toko_cs_ai'),
                          tooltip: 'CS AI Mitra Toko',
                          icon: const Icon(Icons.support_agent_rounded, size: 20, color: AppColors.primary),
                          onPressed: () => showTokoAiCsSheet(context),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.border),
                        ),
                        child: IconButton(
                          icon: const Icon(Icons.settings_outlined, size: 20, color: AppColors.textPrimary),
                          onPressed: _showFinanceSettingsDialog,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _buildBalanceCard(formattedBalance),
                  const SizedBox(height: 14),
                  _buildAiInsightCard(),
                  const SizedBox(height: 14),
                  _buildSalesReportCard(),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          'Riwayat Transaksi',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: ['Semua', 'Masuk', 'Keluar'].map((f) {
                          final isSel = _activeFilter == f;
                          return GestureDetector(
                            onTap: () => setState(() => _activeFilter = f),
                            child: Container(
                              margin: const EdgeInsets.only(left: 4),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: isSel ? AppColors.primary : AppColors.primarySoft,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                f,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: isSel ? Colors.white : AppColors.primary,
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _buildTransactionList(TokoState.transactions.value),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildAiInsightCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.primaryLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded, size: 18, color: AppColors.primary),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'AI Sales Insight',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const Key('btn_toko_ai_insight'),
                onPressed: _loadingInsight ? null : _generateAiSalesInsight,
                child: Text(_loadingInsight ? 'Menganalisis...' : 'Analisis AI'),
              ),
            ],
          ),
          _buildFormattedInsightText(
            _aiSalesInsight ?? 'Dapatkan ringkasan performa penjualan & rekomendasi promo harian untuk toko Anda.',
          ),
        ],
      ),
    );
  }

  Widget _buildFormattedInsightText(String raw) {
    const baseStyle = TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.45);
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'\*\*(.+?)\*\*|\*(.+?)\*');
    var start = 0;
    for (final match in pattern.allMatches(raw)) {
      if (match.start > start) {
        spans.add(TextSpan(text: raw.substring(start, match.start)));
      }
      final bold = match.group(1);
      final italic = match.group(2);
      if (bold != null) {
        spans.add(TextSpan(
          text: bold,
          style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.textPrimary),
        ));
      } else if (italic != null) {
        spans.add(TextSpan(
          text: italic,
          style: const TextStyle(fontStyle: FontStyle.italic),
        ));
      }
      start = match.end;
    }
    if (start < raw.length) {
      spans.add(TextSpan(text: raw.substring(start)));
    }
    return Text.rich(TextSpan(style: baseStyle, children: spans));
  }

  Widget _buildBalanceCard(String formattedBalance) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.dark,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: AppColors.dark.withValues(alpha: 0.3),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Saldo Aktif Toko',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: Colors.white70),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  TokoState.activeBank.value,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            TokoState.balance.value < 0
                ? '-Rp ${_formatRp(TokoState.balance.value.abs())}'
                : 'Rp $formattedBalance',
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _showTarikSaldoSheet,
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  label: const Text('Tarik Saldo', style: TextStyle(fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: IconButton(
                  key: const Key('btn_toko_topup_qris'),
                  tooltip: 'Top Up Saldo via QRIS',
                  icon: const Icon(Icons.qr_code_2_rounded, color: Colors.white),
                  onPressed: _showTopUpQrisDialog,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSalesReportCard() {
    return ValueListenableBuilder<List<Map<String, dynamic>>>(
      valueListenable: TokoState.orders,
      builder: (context, orders, _) {
        final completed = orders.where((o) {
          final tab = (o['tab'] ?? '').toString();
          final raw = (o['rawStatus'] ?? '').toString().toUpperCase();
          return tab == 'selesai' || raw == 'COMPLETED' || raw == 'DELIVERED';
        }).toList();

        int parsePrice(dynamic raw) {
          final digits = (raw ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
          return int.tryParse(digits) ?? 0;
        }

        final now = DateTime.now();
        final int bucketCount = _reportPeriod == 'Harian'
            ? 7
            : (_reportPeriod == 'Mingguan' ? 4 : 6);
        final labels = List<String>.generate(bucketCount, (i) {
          if (_reportPeriod == 'Harian') {
            final d = now.subtract(Duration(days: bucketCount - 1 - i));
            return '${d.day}/${d.month}';
          } else if (_reportPeriod == 'Mingguan') {
            return 'M-${bucketCount - i}';
          } else {
            final m = DateTime(now.year, now.month - (bucketCount - 1 - i), 1);
            const names = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
            return names[(m.month - 1).clamp(0, 11)];
          }
        });
        final values = List<int>.filled(bucketCount, 0);
        final menuCounts = <String, int>{};

        for (final o in completed) {
          final price = parsePrice(o['price']);
          final createdStr = (o['createdAt'] ?? '').toString();
          final dt = DateTime.tryParse(createdStr) ?? now;
          int idx = bucketCount - 1;
          if (_reportPeriod == 'Harian') {
            final diff = DateTime(now.year, now.month, now.day)
                .difference(DateTime(dt.year, dt.month, dt.day))
                .inDays;
            idx = bucketCount - 1 - diff;
          } else if (_reportPeriod == 'Mingguan') {
            final diff = now.difference(dt).inDays ~/ 7;
            idx = bucketCount - 1 - diff;
          } else {
            final diff = (now.year - dt.year) * 12 + (now.month - dt.month);
            idx = bucketCount - 1 - diff;
          }
          if (idx >= 0 && idx < bucketCount) {
            values[idx] += price;
          }

          final details = o['itemDetails'] as List<dynamic>?;
          if (details != null && details.isNotEmpty) {
            for (final it in details) {
              if (it is Map) {
                final name = (it['name'] ?? '').toString().trim();
                final qty = (it['qty'] as num?)?.toInt() ?? 1;
                if (name.isNotEmpty) {
                  menuCounts[name] = (menuCounts[name] ?? 0) + qty;
                }
              }
            }
          } else {
            final fallbackName = (o['items'] ?? '').toString().trim();
            if (fallbackName.isNotEmpty) {
              menuCounts[fallbackName] = (menuCounts[fallbackName] ?? 0) + 1;
            }
          }
        }

        final totalRevenue = values.fold<int>(0, (a, b) => a + b);
        final maxVal = values.fold<int>(0, (a, b) => a > b ? a : b);
        final topMenus = menuCounts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.borderLight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Laporan Penjualan',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    'Rp ${_formatRp(totalRevenue)}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: ['Harian', 'Mingguan', 'Bulanan'].map((p) {
                  final sel = _reportPeriod == p;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(
                        p,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: sel ? Colors.white : AppColors.textPrimary,
                        ),
                      ),
                      selected: sel,
                      selectedColor: AppColors.primary,
                      backgroundColor: AppColors.background,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _reportPeriod = p),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 110,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: List.generate(bucketCount, (i) {
                    final ratio = maxVal > 0 ? values[i] / maxVal : 0.0;
                    return Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            width: 18,
                            height: (ratio * 78).clamp(4.0, 78.0),
                            decoration: BoxDecoration(
                              color: values[i] > 0
                                  ? AppColors.primary
                                  : AppColors.borderLight,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            labels[i],
                            style: const TextStyle(
                              fontSize: 9.5,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Menu Terlaris',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              if (topMenus.isEmpty)
                const Text(
                  'Belum ada data penjualan menu selesai.',
                  style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                )
              else
                ...topMenus.take(3).toList().asMap().entries.map((entry) {
                  final rank = entry.key + 1;
                  final m = entry.value;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: AppColors.primarySoft,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '$rank',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            m.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        Text(
                          '${m.value}x terjual',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTransactionList(List<Map<String, dynamic>> txs) {
    final filteredTxs = txs.where((t) {
      if (_activeFilter == 'Masuk') return !(t['isNegative'] as bool);
      if (_activeFilter == 'Keluar') return (t['isNegative'] as bool);
      return true;
    }).toList();

    if (filteredTxs.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 28),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.borderLight),
        ),
        child: const Text(
          'Belum ada transaksi pada filter ini',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
        ),
      );
    }

    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: filteredTxs.length,
      itemBuilder: (context, index) {
        final tx = filteredTxs[index];
        final isNegative = tx['isNegative'] as bool;
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.borderLight),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tx['title'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      tx['subtitle'] as String,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    tx['amount'] as String,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: isNegative ? AppColors.danger : AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: isNegative ? const Color(0xFFF3F4F6) : AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      tx['target'] as String,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: isNegative ? AppColors.textSecondary : AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TarikSaldoSheet extends StatefulWidget {
  final int maxBalance;
  final String activeBank;
  final ValueChanged<int> onProceedToPin;

  const _TarikSaldoSheet({
    required this.maxBalance,
    required this.activeBank,
    required this.onProceedToPin,
  });

  @override
  State<_TarikSaldoSheet> createState() => _TarikSaldoSheetState();
}

class _TarikSaldoSheetState extends State<_TarikSaldoSheet> {
  late final TextEditingController _amountController;
  String? _amountError;

  String _formatDot(int amount) {
    return amount.toString().replaceAllMapped(
      RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]}.',
    );
  }

  @override
  void initState() {
    super.initState();
    final defaultAmt = widget.maxBalance >= 1000000 ? 1000000 : widget.maxBalance;
    _amountController = TextEditingController(text: defaultAmt > 0 ? _formatDot(defaultAmt) : '');
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Tarik Saldo Omzet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.account_balance_rounded, color: AppColors.primary, size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Rekening Tujuan Pencairan', style: TextStyle(fontSize: 10, color: AppColors.textSecondary)),
                        Text(widget.activeBank, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Jumlah Penarikan',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                  ),
                ),
                GestureDetector(
                  onTap: () {
                    _amountController.text = _formatDot(widget.maxBalance);
                    setState(() => _amountError = null);
                  },
                  child: const Text('Tarik Semua', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary)),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              onChanged: (_) {
                if (_amountError != null) setState(() => _amountError = null);
              },
              decoration: InputDecoration(
                prefixText: 'Rp ',
                errorText: _amountError,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  final amt = int.tryParse(_amountController.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
                  if (amt < 10000) {
                    setState(() => _amountError = 'Minimal penarikan Rp 10.000');
                    return;
                  }
                  if (amt > widget.maxBalance) {
                    setState(() => _amountError = 'Saldo tidak mencukupi');
                    return;
                  }
                  Navigator.pop(context);
                  widget.onProceedToPin(amt);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: const Text('Konfirmasi & Masukkan PIN', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PinVerificationDialog extends StatefulWidget {
  final Future<void> Function(String pin) onVerified;

  const _PinVerificationDialog({required this.onVerified});

  @override
  State<_PinVerificationDialog> createState() => _PinVerificationDialogState();
}

class _PinVerificationDialogState extends State<_PinVerificationDialog> {
  final TextEditingController _pinController = TextEditingController();
  String? _pinError;
  bool _submitting = false;

  @override
  void dispose() {
    _pinController.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final pin = _pinController.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) {
      setState(() => _pinError = 'PIN keamanan harus 6 digit angka');
      return;
    }
    if (!TokoApiService().hasSession && pin != TokoState.securityPin) {
      setState(() => _pinError = 'PIN keamanan salah');
      return;
    }
    setState(() {
      _submitting = true;
      _pinError = null;
    });
    try {
      await widget.onVerified(pin);
    } catch (e) {
      if (mounted) {
        setState(() {
          _pinError = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const SizedBox(width: 24),
                const Expanded(
                  child: Text(
                    'Masukkan PIN Keamanan',
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                  ),
                ),
                GestureDetector(
                  key: const Key('btn_close_pin_dialog'),
                  onTap: () => Navigator.pop(context),
                  child: const Icon(Icons.close, size: 22, color: AppColors.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text('Masukkan 6 digit PIN keamanan toko Anda', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
            const SizedBox(height: 20),
            TextField(
              controller: _pinController,
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 6,
              textAlign: TextAlign.center,
              onChanged: (_) {
                if (_pinError != null) setState(() => _pinError = null);
              },
              style: const TextStyle(fontSize: 22, letterSpacing: 8, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                counterText: '',
                errorText: _pinError,
                hintText: '••••••',
                hintStyle: TextStyle(
                  color: AppColors.textMuted.withValues(alpha: 0.45),
                  fontWeight: FontWeight.normal,
                  letterSpacing: 6,
                ),
                filled: true,
                fillColor: AppColors.primarySoft,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _submitting ? null : _verify,
                icon: const Icon(Icons.verified_user_rounded, size: 16),
                label: Text(_submitting ? 'MEMPROSES...' : 'VERIFIKASI', style: const TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.dark,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddBankSheet extends StatefulWidget {
  final String ownerName;
  final void Function(String bankLabel, String bankName, String accountNumber) onSaved;

  const _AddBankSheet({required this.ownerName, required this.onSaved});

  @override
  State<_AddBankSheet> createState() => _AddBankSheetState();
}

class _AddBankSheetState extends State<_AddBankSheet> {
  static const Map<String, int> _bankDigitLengths = {
    'Bank Mandiri (Persero)': 13,
    'BCA (Bank Central Asia)': 10,
    'BRI (Bank Rakyat Indonesia)': 15,
    'BSI (Bank Syariah Indonesia)': 10,
  };

  String _selectedBank = 'Bank Mandiri (Persero)';
  final TextEditingController _accountNumberController = TextEditingController();
  late final TextEditingController _holderNameController = TextEditingController(text: widget.ownerName);
  bool _isMainAccount = true;
  bool _isFormatValid = false;
  String? _accountError;
  String? _holderError;

  int get _expectedDigits => _bankDigitLengths[_selectedBank] ?? 10;

  @override
  void dispose() {
    _accountNumberController.dispose();
    _holderNameController.dispose();
    super.dispose();
  }

  String? _validateAccountDigits(String digits) {
    if (digits.isEmpty || digits.length != _expectedDigits) {
      if (digits.isNotEmpty && !RegExp(r'^\d+$').hasMatch(digits)) {
        return 'Nomor rekening hanya boleh berisi angka';
      }
      return 'Nomor rekening $_selectedBank harus $_expectedDigits digit';
    }
    if (!RegExp(r'^\d+$').hasMatch(digits)) {
      return 'Nomor rekening hanya boleh berisi angka';
    }
    if (digits.split('').toSet().length == 1) {
      return 'Nomor rekening tidak boleh seluruhnya angka yang sama';
    }
    const sequentialSamples = ['0123456789', '1234567890', '9876543210'];
    if (sequentialSamples.any(digits.contains)) {
      return 'Nomor rekening terdeteksi sebagai pola angka berurutan';
    }
    return null;
  }

  void _checkAccount() {
    final digits = _accountNumberController.text.replaceAll(RegExp(r'\s+'), '');
    final accountErr = _validateAccountDigits(digits);
    final holder = _holderNameController.text.trim();
    final holderErr = holder.length < 3 ? 'Masukkan nama pemilik rekening (min. 3 karakter)' : null;
    if (accountErr != null || holderErr != null) {
      setState(() {
        _isFormatValid = false;
        _accountError = accountErr;
        _holderError = holderErr;
      });
      return;
    }
    setState(() {
      _accountError = null;
      _holderError = null;
      _isFormatValid = true;
    });
  }

  void _saveBank() {
    final digits = _accountNumberController.text.replaceAll(RegExp(r'\s+'), '');
    final accountErr = _validateAccountDigits(digits);
    final holder = _holderNameController.text.trim();
    final holderErr = holder.length < 3 ? 'Masukkan nama pemilik rekening (min. 3 karakter)' : null;
    if (accountErr != null || holderErr != null) {
      setState(() {
        _isFormatValid = false;
        _accountError = accountErr;
        _holderError = holderErr;
      });
      return;
    }

    final cleanBank = _selectedBank.startsWith('Bank ') ? _selectedBank.substring(5) : _selectedBank;
    final shortBank = cleanBank.split(' ').first;
    final lastFour = digits.substring(digits.length - 4);
    if (_isMainAccount) {
      widget.onSaved('$shortBank •••• $lastFour', shortBank, digits);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rekening $shortBank •••• $lastFour disimpan sebagai rekening cadangan')),
      );
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Tambah Rekening Bank',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Pilih Bank', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _selectedBank,
              items: const [
                DropdownMenuItem(value: 'Bank Mandiri (Persero)', child: Text('Bank Mandiri (Persero)', overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: 'BCA (Bank Central Asia)', child: Text('BCA (Bank Central Asia)', overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: 'BRI (Bank Rakyat Indonesia)', child: Text('BRI (Bank Rakyat Indonesia)', overflow: TextOverflow.ellipsis)),
                DropdownMenuItem(value: 'BSI (Bank Syariah Indonesia)', child: Text('BSI (Bank Syariah Indonesia)', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (val) {
                if (val != null) {
                  setState(() {
                    _selectedBank = val;
                    _isFormatValid = false;
                    _accountError = null;
                  });
                }
              },
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.account_balance_outlined, color: AppColors.primary),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              ),
            ),
            const SizedBox(height: 14),
            const Text('Nama Pemilik Rekening', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
            const SizedBox(height: 6),
            TextField(
              controller: _holderNameController,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) {
                setState(() {
                  _isFormatValid = false;
                  _holderError = null;
                });
              },
              decoration: InputDecoration(
                hintText: 'Sesuai buku tabungan / rekening bank',
                errorText: _holderError,
                prefixIcon: const Icon(Icons.person_outline, color: AppColors.primary),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
            ),
            const SizedBox(height: 14),
            Text('Nomor Rekening ($_expectedDigits digit)', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _accountNumberController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) {
                      setState(() {
                        _isFormatValid = false;
                        _accountError = null;
                      });
                    },
                    decoration: InputDecoration(
                      hintText: 'Masukkan $_expectedDigits digit angka',
                      errorText: _accountError,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _checkAccount,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primarySoft,
                    foregroundColor: AppColors.primary,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: const Text('Periksa Format', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            if (_isFormatValid) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.info_outline_rounded, color: Color(0xFFD97706), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Format Rekening Valid (Menunggu Verifikasi Admin)',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFB45309)),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Format $_expectedDigits digit untuk $_selectedBank sesuai atas nama ${_holderNameController.text.trim()}. Keaslian rekening diverifikasi admin saat pencairan dana.',
                            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: const [
                      Text('Jadikan Rekening Utama', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                      Text('Hasil pencairan saldo akan otomatis masuk ke rekening ini', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch(
                  value: _isMainAccount,
                  onChanged: (val) => setState(() => _isMainAccount = val),
                  activeThumbColor: AppColors.primary,
                ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: _saveBank,
                icon: const Icon(Icons.verified_outlined, size: 18),
                label: const Text('Simpan Rekening', style: TextStyle(fontWeight: FontWeight.bold)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
