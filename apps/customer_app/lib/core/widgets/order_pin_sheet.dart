import 'package:flutter/material.dart';
import 'package:rideon/core/models/order_location.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';

/// With external map tiles disabled, confirm exact coordinates, not a camera center.
Future<OrderLocation?> showOrderPinSheet(
  BuildContext context, {
  required String title,
  required String address,
  OrderLocation? initial,
  bool delivery = false,
  bool shopping = false,
  bool locate = false,
}) => showModalBottomSheet<OrderLocation>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _PinSheet(
    title: title,
    address: address,
    delivery: delivery,
    shopping: shopping,
    initial: initial?.matches(address) == true ? initial : null,
    locate: locate,
  ),
);

class _PinSheet extends StatefulWidget {
  final String title;
  final String address;
  final OrderLocation? initial;
  final bool delivery;
  final bool shopping;
  final bool locate;
  const _PinSheet({
    required this.title,
    required this.address,
    required this.initial,
    required this.delivery,
    required this.shopping,
    required this.locate,
  });

  @override
  State<_PinSheet> createState() => _PinSheetState();
}

class _PinSheetState extends State<_PinSheet> {
  final _generation = CustomerApiService().sessionGeneration;
  late final _address = TextEditingController(text: widget.address);
  late final _lat = TextEditingController(
    text: widget.initial?.pin.latitude.toString(),
  );
  late final _lng = TextEditingController(
    text: widget.initial?.pin.longitude.toString(),
  );
  late final _note = TextEditingController(text: widget.initial?.notes);
  late String _label =
      widget.initial?.label ?? (widget.delivery ? 'Rumah' : widget.title);
  late PinSource _source = widget.initial?.source ?? PinSource.manual;
  late DateTime? _time = widget.initial?.updatedAt;
  bool _loading = false;
  String? _error;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    if (widget.locate) _locate();
  }

  @override
  void dispose() {
    _address.dispose();
    _lat.dispose();
    _lng.dispose();
    _note.dispose();
    super.dispose();
  }

  void _edited({bool address = false}) {
    _revision++;
    if (address) {
      _lat.clear();
      _lng.clear();
    } else if (_hasGpsLabel) {
      _address.clear();
    }
    setState(() {
      _source = PinSource.manual;
      _time = null;
      _error = null;
    });
  }

  Future<void> _locate() async {
    if (_loading) return;
    final revision = _revision;
    setState(() => _loading = true);
    final fix = await OsmNominatimService.positionFix(requestPermission: true);
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (revision != _revision ||
          _generation != CustomerApiService().sessionGeneration) {
        return;
      }
      if (fix == null) {
        if (_source == PinSource.gps) _clearGps();
        _error = 'GPS tidak tersedia atau kurang akurat. Masukkan koordinat secara manual.';
        return;
      }
      _error = null;
      _source = PinSource.gps;
      _time = fix.timestamp;
      _lat.text = fix.latitude.toString();
      _lng.text = fix.longitude.toString();
      if (_address.text.trim().isEmpty || _hasGpsLabel) {
        _address.text =
            'Titik GPS (${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)})';
      }
    });
  }

  bool get _hasGpsLabel =>
      _source == PinSource.gps && _address.text.startsWith('Titik GPS (');

  void _clearGps() {
    _lat.clear();
    _lng.clear();
    if (_hasGpsLabel) _address.clear();
    _source = PinSource.manual;
    _time = null;
  }

  Future<void> _confirm() async {
    if (_loading) return;
    if (_source == PinSource.gps) {
      final revision = _revision;
      setState(() => _loading = true);
      final allowed = await OsmNominatimService.hasGpsAccess();
      if (!mounted) return;
      setState(() => _loading = false);
      if (revision != _revision) return;
      if (!allowed) {
        setState(() {
          _clearGps();
          _error = 'GPS tidak tersedia. Masukkan koordinat secara manual.';
        });
        return;
      }
    }
    if (_generation != CustomerApiService().sessionGeneration) {
      Navigator.pop(context);
      return;
    }
    final selection = OrderLocation.select(
      label: _label,
      address: _address.text,
      lat: double.tryParse(_lat.text.trim().replaceAll(',', '.')),
      lng: double.tryParse(_lng.text.trim().replaceAll(',', '.')),
      notes: _note.text,
      source: _source,
      updatedAt: _time,
    );
    if (selection == null || !selection.matches(_address.text)) {
      setState(
        () => _error = 'Periksa alamat dan koordinat atau perbarui GPS.',
      );
      return;
    }
    Navigator.pop(context, selection);
  }

  Widget _coordinate(String label, TextEditingController controller) =>
      Expanded(
        child: TextField(
          controller: controller,
          decoration: InputDecoration(labelText: label),
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          onChanged: (_) => _edited(),
        ),
      );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      20,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 28,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text(
          'Pastikan pin sesuai alamat. Mengubah alamat akan menghapus koordinat.',
        ),
        if (widget.delivery)
          Wrap(
            spacing: 6,
            children: [
              for (final label in {
                'Rumah',
                'Kantor',
                'Kost',
                'Lainnya',
                _label,
              })
                ChoiceChip(
                  label: Text(label),
                  selected: _label == label,
                  onSelected: (_) => setState(() => _label = label),
                ),
            ],
          ),
        TextField(
          controller: _address,
          decoration: InputDecoration(
            labelText: widget.shopping
                ? 'Nama dan alamat lokasi belanja'
                : 'Alamat lengkap',
          ),
          onChanged: (_) => _edited(address: true),
        ),
        Row(
          children: [
            _coordinate('Lintang', _lat),
            const SizedBox(width: 12),
            _coordinate('Bujur', _lng),
          ],
        ),
        TextButton.icon(
          onPressed: _loading ? null : _locate,
          icon: const Icon(Icons.my_location),
          label: Text(_loading ? 'Membaca GPS…' : 'Gunakan GPS saat ini'),
        ),
        if (widget.delivery || widget.shopping)
          TextField(
            controller: _note,
            decoration: InputDecoration(
              labelText: widget.shopping
                  ? 'Catatan lokasi'
                  : 'Catatan pengantaran',
            ),
          ),
        if (_error != null)
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _loading ? null : _confirm,
          child: const Text('Konfirmasi pin'),
        ),
      ],
    ),
  );
}
