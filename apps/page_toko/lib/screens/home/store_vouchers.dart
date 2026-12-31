import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../theme/app_colors.dart';
import '../../services/toko_api_service.dart';
import '../../widgets/voucher_banner.dart';

class StoreVoucherCard extends StatefulWidget {
  const StoreVoucherCard({super.key});
  @override
  State<StoreVoucherCard> createState() => _StoreVoucherCardState();
}

class _StoreVoucherCardState extends State<StoreVoucherCard> {
  final api = TokoApiService();
  List<VoucherData> entries = [];
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!api.hasSession) return;
    try {
      final result = await api.storeVouchers();
      if (mounted) {
        setState(() {
          entries = result;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  Future<void> open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) {
    final active = entries
        .where(
          (v) =>
              v['active'] == true &&
              v['remaining'] > 0 &&
              (v['percentage'] == true || v['remaining'] >= v['amount']),
        )
        .toList();
    if (!api.hasSession && !TokoApiService.enableLocalFallback) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderLight),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0a000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Voucher Toko (${active.length})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => open(_VoucherList(entries)),
                child: const Text('Kelola'),
              ),
            ],
          ),
          if (failed)
            TextButton(
              onPressed: load,
              child: const Text('Gagal memuat voucher. Coba lagi'),
            )
          else if (active.isEmpty)
            const Text(
              'Belum ada voucher aktif',
              style: TextStyle(color: AppColors.textSecondary),
            )
          else
            VoucherSlides(active,
              key: ValueKey(active.first['id']),
              
              resolve: api.resolveUrl,
              onTap: (v) => open(_VoucherList([v])),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: AppColors.primarySoft,
                foregroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => open(const _CreateVoucher()),
              icon: const Icon(Icons.add),
              label: const Text('Buat Voucher'),
            ),
          ),
        ],
      ),
    );
  }
}

class _VoucherList extends StatefulWidget {
  const _VoucherList(this.entries);
  final List<VoucherData> entries;
  @override
  State<_VoucherList> createState() => _VoucherListState();
}

class _VoucherListState extends State<_VoucherList> {
  bool busy = false;
  Future<void> toggle(VoucherData v) async {
    setState(() => busy = true);
    try {
      await TokoApiService().storeVouchers(
        data: {'id': v['id'], 'active': !v['active']},
        update: true,
      );
      v['active'] = !v['active'];
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      title: Text(
        widget.entries.length == 1 ? 'Detail Voucher' : 'Kelola Voucher',
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (widget.entries.isEmpty) const Text('Belum ada voucher'),
        for (final v in widget.entries) ...[
          VoucherBanner(v, resolve: TokoApiService().resolveUrl),
          const SizedBox(height: 10),
          Text(
            'Sisa anggaran ${voucherRp(v['remaining'])} dari ${voucherRp(v['budget'])}',
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              v['remaining'] <= 0 ||
                      (!v['percentage'] && v['remaining'] < v['amount'])
                  ? 'Anggaran habis'
                  : v['active']
                  ? 'Aktif'
                  : 'Dijeda',
            ),
            value: v['active'],
            onChanged: busy ? null : (_) => toggle(v),
          ),
          const Divider(),
          const SizedBox(height: 12),
        ],
      ],
    ),
  );
}

class _CreateVoucher extends StatefulWidget {
  const _CreateVoucher();
  @override
  State<_CreateVoucher> createState() => _CreateVoucherState();
}

class _CreateVoucherState extends State<_CreateVoucher> {
  final form = GlobalKey<FormState>();
  final api = TokoApiService();
  final values = {
    'title': '',
    'amount': '',
    'cap': '',
    'minimum': '0',
    'budget': '',
  };
  bool percent = true, review = false, busy = false;
  String photo = '';
  int number(String k) => int.tryParse(values[k]!) ?? 0;
  VoucherData get data => {
    'title': values['title']!.trim(),
    'percentage': percent,
    'amount': number('amount'),
    'cap': number(percent ? 'cap' : 'amount'),
    'minimum': number('minimum'),
    'budget': number('budget'),
    'banner_url': photo,
  };
  Widget field(String k, String label) {
    final name = k == 'title';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        key: ValueKey('$k$percent'),
        initialValue: values[k],
        maxLength: name ? 100 : null,
        keyboardType: name ? TextInputType.text : TextInputType.number,
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        onChanged: (v) => setState(() => values[k] = v),
        validator: (s) {
          if (name) return (s ?? '').trim().isEmpty ? 'Isi nama voucher' : null;
          final n = int.tryParse(s ?? '');
          if (n == null || n < (k == 'minimum' ? 0 : 1) || n > 1000000000000) {
            return 'Masukkan nominal yang valid';
          }
          if (k == 'amount' && percent && n > 100) return 'Maksimal 100%';
          if (k == 'budget' && n < number(percent ? 'cap' : 'amount')) {
            return 'Anggaran kurang dari potongan maksimum';
          }
          return null;
        },
      ),
    );
  }

  Future<void> act({bool upload = false}) async {
    if (!upload && !review) {
      if (form.currentState!.validate()) setState(() => review = true);
      return;
    }
    setState(() => busy = true);
    try {
      if (upload) {
        final image = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1400,
          imageQuality: 85,
        );
        if (image != null) {
          photo = await api.uploadBytes(await image.readAsBytes(), image.name);
        }
      } else {
        await api.storeVouchers(data: data);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Voucher berhasil diterbitkan')),
          );
          Navigator.pop(context);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(title: Text(review ? 'Cek Ringkasan' : 'Buat Voucher')),
    body: Form(
      key: form,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          VoucherBanner(data, resolve: api.resolveUrl),
          const SizedBox(height: 16),
          if (!review) ...[
            TextButton.icon(
              onPressed: busy ? null : () => act(upload: true),
              icon: const Icon(Icons.photo_outlined),
              label: Text(
                photo.isEmpty ? 'Unggah foto latar (opsional)' : 'Ganti foto',
              ),
            ),
            if (photo.isNotEmpty)
              TextButton(
                onPressed: busy ? null : () => setState(() => photo = ''),
                child: const Text('Gunakan banner otomatis'),
              ),
            field('title', 'Nama voucher'),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('Persentase')),
                ButtonSegment(value: false, label: Text('Nominal')),
              ],
              selected: {percent},
              onSelectionChanged: (s) => setState(() {
                percent = s.first;
                values['amount'] = '';
              }),
            ),
            const SizedBox(height: 16),
            field('amount', percent ? 'Diskon (%)' : 'Potongan (Rp)'),
            if (percent) field('cap', 'Maksimal potongan (Rp)'),
            field('minimum', 'Minimum belanja (0 untuk tanpa minimum)'),
            field('budget', 'Anggaran total (Rp)'),
          ] else ...[
            Text(
              values['title']!,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
            Text(
              'Toko menanggung maksimal ${voucherRp(data['cap'])} per pesanan.\nAnggaran total ${voucherRp(data['budget'])}.',
            ),
            TextButton(
              onPressed: busy ? null : () => setState(() => review = false),
              child: const Text('Ubah detail'),
            ),
          ],
          const Text(
            'Berlaku untuk semua makanan dan minuman sejak diterbitkan hingga anggaran habis atau promo dijeda.',
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
            onPressed: busy ? null : () => act(),
            child: Text(
              busy
                  ? 'Memproses…'
                  : review
                  ? 'Terbitkan Voucher'
                  : 'Cek Ringkasan',
            ),
          ),
        ],
      ),
    ),
  );
}
