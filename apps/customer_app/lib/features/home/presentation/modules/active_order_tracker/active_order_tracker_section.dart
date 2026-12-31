import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rideon/core/constants/app_colors.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'active_order_tracker_card.dart';
import 'active_order_tracker_logic.dart';

export 'active_order_tracker_card.dart';
export 'active_order_tracker_logic.dart';

/// Displays active order live driver movement on Beranda right below
/// FlexRide, FlexFood, and FlexSend service buttons.
///
/// - Hidden automatically when there are no active orders.
/// - Subscribes to Firebase RTDB `live_orders/<orderId>` and
///   `driver_locations/<driverId>` for live driver movement and status updates.
/// - Renders a horizontal swipeable carousel when >1 active orders exist.
class ActiveOrderTrackerSection extends StatefulWidget {
  final bool isLoggedIn;
  final int refreshTick;
  final ValueChanged<CustomerOrder>? onOrderTap;
  final List<CustomerOrder>? initialActiveOrders;
  final Future<List<CustomerOrder>> Function()? ordersLoader;
  final Map<String, DriverLiveCoordinate>? initialDriverCoordinates;
  final bool? useLiveOsmOverride;

  const ActiveOrderTrackerSection({
    super.key,
    this.isLoggedIn = true,
    this.refreshTick = 0,
    this.onOrderTap,
    this.initialActiveOrders,
    this.ordersLoader,
    this.initialDriverCoordinates,
    this.useLiveOsmOverride,
  });

  @override
  State<ActiveOrderTrackerSection> createState() =>
      _ActiveOrderTrackerSectionState();
}

class _ActiveOrderTrackerSectionState extends State<ActiveOrderTrackerSection> {
  final PageController _pageController = PageController(viewportFraction: 0.91);
  final Map<String, StreamSubscription<DatabaseEvent>> _orderSubs = {};
  final Map<String, StreamSubscription<DatabaseEvent>> _driverSubs = {};
  final Map<String, DriverLiveCoordinate> _driverCoords = {};

  List<CustomerOrder> _activeOrders = const [];
  int _currentPage = 0;
  Timer? _pollTimer;
  bool _isRefreshing = false;

  bool get _useLiveOsm {
    if (widget.useLiveOsmOverride != null) return widget.useLiveOsmOverride!;
    return CustomerApiService().hasSession &&
        !CustomerApiService.enableLocalFallback;
  }

  bool get _canFetchFromApi {
    if (!widget.isLoggedIn) return false;
    if (widget.ordersLoader != null) return true;
    final api = CustomerApiService();
    return api.hasSession && !CustomerApiService.enableLocalFallback;
  }

  @override
  void initState() {
    super.initState();
    if (widget.initialDriverCoordinates != null) {
      _driverCoords.addAll(widget.initialDriverCoordinates!);
    }
    if (widget.initialActiveOrders != null) {
      _applyOrders(widget.initialActiveOrders!, notify: false);
    }
    if (_canFetchFromApi) {
      _refreshActiveOrders();
      _startPeriodicSyncIfNeeded();
    }
  }

  @override
  void didUpdateWidget(covariant ActiveOrderTrackerSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialDriverCoordinates !=
            oldWidget.initialDriverCoordinates &&
        widget.initialDriverCoordinates != null) {
      _driverCoords
        ..clear()
        ..addAll(widget.initialDriverCoordinates!);
    }
    if (widget.initialActiveOrders != oldWidget.initialActiveOrders &&
        widget.initialActiveOrders != null) {
      _applyOrders(widget.initialActiveOrders!);
    }
    if (!widget.isLoggedIn && oldWidget.isLoggedIn) {
      _clearAll();
      return;
    }
    if ((widget.refreshTick != oldWidget.refreshTick ||
            (widget.isLoggedIn && !oldWidget.isLoggedIn)) &&
        _canFetchFromApi) {
      _refreshActiveOrders();
      _startPeriodicSyncIfNeeded();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _cancelRealtimeSubscriptions();
    _pageController.dispose();
    super.dispose();
  }

  void _startPeriodicSyncIfNeeded() {
    if (_pollTimer != null || !_canFetchFromApi) return;
    _pollTimer = Timer.periodic(
      const Duration(seconds: 12),
      (_) => _refreshActiveOrders(),
    );
  }

  void _clearAll() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _cancelRealtimeSubscriptions();
    if (_activeOrders.isNotEmpty && mounted) {
      setState(() {
        _activeOrders = const [];
        _currentPage = 0;
      });
    }
  }

  void _cancelRealtimeSubscriptions() {
    for (final sub in _orderSubs.values) {
      sub.cancel();
    }
    _orderSubs.clear();
    for (final sub in _driverSubs.values) {
      sub.cancel();
    }
    _driverSubs.clear();
  }

  Future<void> _refreshActiveOrders() async {
    if (_isRefreshing || !_canFetchFromApi) return;
    _isRefreshing = true;
    try {
      final fetched = widget.ordersLoader != null
          ? await widget.ordersLoader!()
          : await CustomerApiService().getMyOrders();
      if (!mounted) return;
      _applyOrders(fetched);
    } catch (_) {
      // Keep existing active orders visible on transient network blips.
    } finally {
      _isRefreshing = false;
    }
  }

  void _applyOrders(List<CustomerOrder> incoming, {bool notify = true}) {
    final filtered = ActiveOrderTrackerLogic.filterActiveOrders(incoming);
    final nextPage = filtered.isEmpty
        ? 0
        : _currentPage.clamp(0, filtered.length - 1);

    if (notify && mounted) {
      setState(() {
        _activeOrders = filtered;
        _currentPage = nextPage;
      });
    } else {
      _activeOrders = filtered;
      _currentPage = nextPage;
    }
    _reconcileRealtimeSubscriptions();
  }

  void _reconcileRealtimeSubscriptions() {
    if (Firebase.apps.isEmpty) return;

    final activeOrderIds = _activeOrders
        .map((o) => o.id.trim())
        .where((id) => id.isNotEmpty)
        .toSet();

    // Remove subscriptions for finished/removed orders
    final staleOrderIds =
        _orderSubs.keys.where((id) => !activeOrderIds.contains(id)).toList();
    for (final id in staleOrderIds) {
      _orderSubs.remove(id)?.cancel();
    }

    for (final order in _activeOrders) {
      final orderId = order.id.trim();
      if (orderId.isEmpty) continue;
      if (!_orderSubs.containsKey(orderId)) {
        _orderSubs[orderId] = FirebaseDatabase.instance
            .ref('live_orders/$orderId')
            .onValue
            .listen((event) => _onLiveOrderEvent(orderId, event),
                onError: (_) {});
      }
      final driverId = order.driverId.trim();
      if (driverId.isNotEmpty) {
        _ensureDriverLocationSub(driverId);
      }
    }

    final activeDriverIds = _activeOrders
        .map((o) => o.driverId.trim())
        .where((id) => id.isNotEmpty)
        .toSet();
    final staleDriverIds =
        _driverSubs.keys.where((id) => !activeDriverIds.contains(id)).toList();
    for (final dId in staleDriverIds) {
      _driverSubs.remove(dId)?.cancel();
    }
  }

  void _ensureDriverLocationSub(String driverId) {
    if (Firebase.apps.isEmpty ||
        driverId.isEmpty ||
        _driverSubs.containsKey(driverId)) {
      return;
    }
    _driverSubs[driverId] = FirebaseDatabase.instance
        .ref('driver_locations/$driverId')
        .onValue
        .listen((event) {
      final raw = event.snapshot.value;
      if (raw is Map && mounted) {
        final lat = (raw['lat'] as num?)?.toDouble();
        final lng = (raw['lng'] as num?)?.toDouble();
        final heading = (raw['heading'] as num?)?.toDouble();
        if (lat != null && lng != null && (lat != 0 || lng != 0)) {
          setState(() {
            _driverCoords[driverId] = DriverLiveCoordinate(
              lat: lat,
              lng: lng,
              heading: (heading != null && heading.isFinite) ? heading : null,
            );
          });
        }
      }
    }, onError: (_) {});
  }

  void _onLiveOrderEvent(String orderId, DatabaseEvent event) {
    final raw = event.snapshot.value;
    if (raw is! Map || !mounted) return;
    final idx = _activeOrders.indexWhere((o) => o.id == orderId);
    if (idx < 0) return;

    final updated =
        ActiveOrderTrackerLogic.mergeRealtimePatch(_activeOrders[idx], raw);
    final nextList = List<CustomerOrder>.from(_activeOrders);
    if (!ActiveOrderTrackerLogic.isActiveStatus(updated.status)) {
      nextList.removeAt(idx);
    } else {
      nextList[idx] = updated;
    }
    _applyOrders(nextList);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isLoggedIn || _activeOrders.isEmpty) {
      return const SizedBox.shrink();
    }

    final count = _activeOrders.length;
    final safeIndex = _currentPage.clamp(0, count - 1);

    return Padding(
      key: const Key('beranda_active_order_section'),
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                const Icon(
                  Icons.near_me_rounded,
                  size: 16,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    count > 1
                        ? 'Pengantaran Aktif ($count)'
                        : 'Pengantaran Aktif',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: context.trackerTextPrimary,
                    ),
                  ),
                ),
                if (count > 1) ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(count, (i) {
                      final selected = i == safeIndex;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.only(right: 4),
                        width: selected ? 14 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: selected
                              ? AppColors.primary
                              : context.trackerBorderSubtle,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(width: 4),
                  Container(
                    key: const Key('active_order_carousel_counter'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: context.trackerSurfacePill,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${safeIndex + 1}/$count',
                      style: GoogleFonts.poppins(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: context.trackerAccentText,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (count == 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildCard(_activeOrders.first),
            )
          else
            SizedBox(
              key: const Key('active_order_carousel_pageview'),
              height: 206,
              child: PageView.builder(
                controller: _pageController,
                padEnds: false,
                itemCount: count,
                onPageChanged: (idx) {
                  if (mounted) setState(() => _currentPage = idx);
                },
                itemBuilder: (context, index) {
                  final isFirst = index == 0;
                  final isLast = index == count - 1;
                  return Padding(
                    padding: EdgeInsets.only(
                      left: isFirst ? 16 : 6,
                      right: isLast ? 16 : 6,
                    ),
                    child: _buildCard(_activeOrders[index]),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCard(CustomerOrder order) {
    final coord = order.driverId.trim().isNotEmpty
        ? _driverCoords[order.driverId.trim()]
        : null;
    return ActiveOrderTrackerCard(
      order: order,
      driverCoord: coord,
      useLiveOsm: _useLiveOsm,
      onTap: widget.onOrderTap != null ? () => widget.onOrderTap!(order) : null,
    );
  }
}
