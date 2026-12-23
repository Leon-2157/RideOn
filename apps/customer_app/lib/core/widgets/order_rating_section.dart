import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/app_colors.dart';
import '../models/customer_models.dart';
import '../services/customer_api_service.dart';

/// Optional ratings for the signed-in customer's server-confirmed order.
/// [onSaved] runs after confirmation and can refresh the host receipt. It does
/// not close the surrounding screen or complete the order.
class OrderRatingSection extends StatefulWidget {
  final CustomerOrder order;
  final VoidCallback? onSaved;

  const OrderRatingSection({super.key, required this.order, this.onSaved});

  @override
  State<OrderRatingSection> createState() => _OrderRatingSectionState();
}

class _OrderRatingSectionState extends State<OrderRatingSection> {
  final _api = CustomerApiService();
  late final int _generation;
  Object _binding = Object();
  int _driverDraft = 0;
  int _storeDraft = 0;
  int _confirmedDriver = 0;
  int _confirmedStore = 0;
  bool _allowDriver = true;
  bool _allowStore = true;
  bool _sending = false;
  bool _failed = false;

  bool get _ownsOrder =>
      !CustomerApiService.enableLocalFallback &&
      _api.hasSession &&
      _api.sessionGeneration == _generation &&
      widget.order.customerId == _api.cachedUserId &&
      widget.order.id.isNotEmpty;

  int get _savedDriver =>
      _saved(widget.order.ratingDriverScore, _confirmedDriver);
  int get _savedStore => _saved(widget.order.ratingStoreScore, _confirmedStore);
  bool get _driverOpen =>
      _allowDriver && widget.order.canSubmitDriverRating && _savedDriver == 0;
  bool get _storeOpen =>
      _allowStore && widget.order.canSubmitStoreRating && _savedStore == 0;

  int _saved(int server, int confirmed) =>
      server >= 1 && server <= 5 ? server : confirmed;

  @override
  void initState() {
    super.initState();
    _generation = _api.sessionGeneration;
  }

  Object _identity(CustomerOrder order) => (
    order.id,
    order.customerId,
    order.serviceType,
    order.driverId,
    order.storeId,
    order.status,
  );

  @override
  void didUpdateWidget(covariant OrderRatingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_identity(oldWidget.order) == _identity(widget.order)) return;
    _binding = Object();
    _driverDraft = _storeDraft = _confirmedDriver = _confirmedStore = 0;
    _allowDriver = _allowStore = true;
    _sending = _failed = false;
  }

  void _select(int score, {required bool driver}) {
    if (!_ownsOrder || _sending || !(driver ? _driverOpen : _storeOpen)) return;
    setState(() {
      if (driver) {
        _driverDraft = score;
      } else {
        _storeDraft = score;
      }
      _failed = false;
    });
  }

  Future<void> _send() async {
    if (!_ownsOrder || _sending) return;
    final driver = _driverOpen && _driverDraft > 0 ? _driverDraft : null;
    final store = _storeOpen && _storeDraft > 0 ? _storeDraft : null;
    if (driver == null && store == null) return;

    final order = widget.order;
    final binding = _binding;
    final route = ModalRoute.of(context);
    bool current() =>
        mounted &&
        route?.isActive != false &&
        identical(binding, _binding) &&
        _ownsOrder;
    setState(() {
      _sending = true;
      _failed = false;
    });
    try {
      final saved = await _api.submitRating(
        order.id,
        expectedOrder: order,
        driverScore: driver,
        storeScore: store,
        current: current,
      );
      if (!current()) return;
      setState(() {
        _sending = false;
        _confirmedDriver = saved.driverScore;
        _confirmedStore = saved.storeScore;
        _allowDriver = saved.canRateDriver;
        _allowStore = saved.canRateStore;
        _driverDraft = _storeDraft = 0;
      });
    } catch (_) {
      if (!current()) return;
      setState(() {
        _sending = false;
        _failed = true;
      });
      return;
    }
    widget.onSaved?.call();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _api.sessionChanges,
    builder: (context, child) {
      final order = widget.order;
      if (!_ownsOrder) return _note('Rating tidak tersedia untuk sesi ini.');
      if (order.status != 'COMPLETED') {
        return _note(
          order.isTerminal
              ? 'Rating tidak tersedia untuk pesanan ini.'
              : 'Rating tersedia setelah pesanan selesai.',
        );
      }
      final driverOpen = _driverOpen;
      final storeOpen = _storeOpen;
      final canChoose = driverOpen || storeOpen;
      final hasChoice =
          (driverOpen && _driverDraft > 0) || (storeOpen && _storeDraft > 0);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (canChoose)
            _note(
              driverOpen && storeOpen
                  ? 'Rating opsional. Nilai salah satu atau keduanya.'
                  : 'Rating opsional',
            ),
          if (order.serviceType == 'FLEX_FOOD' ||
              order.storeId.isNotEmpty ||
              storeOpen ||
              _savedStore > 0)
            _ratingRow(
              'Restoran',
              _savedStore,
              _storeDraft,
              storeOpen,
              driver: false,
            ),
          _ratingRow(
            'Driver',
            _savedDriver,
            _driverDraft,
            driverOpen,
            driver: true,
          ),
          if (_failed)
            _note('Rating belum terkonfirmasi. Coba kirim lagi.', error: true),
          if (canChoose)
            OutlinedButton(
              onPressed: hasChoice && !_sending ? _send : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text(
                _sending
                    ? 'Mengirim…'
                    : _failed
                    ? 'Coba Kirim Lagi'
                    : 'Kirim Rating',
                style: GoogleFonts.roboto(fontWeight: FontWeight.w700),
              ),
            ),
        ],
      );
    },
  );

  Widget _ratingRow(
    String target,
    int saved,
    int draft,
    bool open, {
    required bool driver,
  }) {
    final score = saved > 0 ? saved : draft;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            saved > 0
                ? 'Rating $target Tersimpan · $saved/5'
                : open
                ? 'Beri Nilai $target'
                : 'Rating $target tidak tersedia',
            textAlign: TextAlign.center,
            style: GoogleFonts.roboto(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.dark,
            ),
          ),
          if (open || saved > 0)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                for (var star = 1; star <= 5; star++)
                  if (open)
                    IconButton(
                      tooltip: '$target: $star dari 5',
                      onPressed: _sending
                          ? null
                          : () => _select(star, driver: driver),
                      icon: _star(star <= score),
                      iconSize: 28,
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _star(star <= score),
                    ),
              ],
            ),
        ],
      ),
    );
  }

  Icon _star(bool selected) => Icon(
    selected ? Icons.star_rounded : Icons.star_border_rounded,
    color: selected ? const Color(0xFFF1C40F) : AppColors.secondary,
    size: 28,
  );

  Widget _note(String text, {bool error = false}) => Text(
    text,
    textAlign: TextAlign.center,
    style: GoogleFonts.roboto(
      fontSize: 12,
      color: error ? const Color(0xFFB3261E) : AppColors.textMuted,
    ),
  );
}
