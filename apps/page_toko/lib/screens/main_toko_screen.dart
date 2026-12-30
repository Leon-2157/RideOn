import 'dart:async';
import 'package:flutter/material.dart';
import '../data/toko_state.dart';
import '../services/app_update_service.dart';
import '../services/incoming_order_alarm_service.dart';
import '../services/toko_push_service.dart';
import '../widgets/toko_bottom_nav.dart';
import 'home/toko_home_screen.dart';
import 'orders/toko_orders_screen.dart';
import 'menu/toko_menu_screen.dart';
import 'finance/toko_finance_screen.dart';
import 'profile/toko_profile_screen.dart';

class MainTokoScreen extends StatefulWidget {
  final VoidCallback onLogout;

  const MainTokoScreen({super.key, required this.onLogout});

  @override
  State<MainTokoScreen> createState() => _MainTokoScreenState();
}

class _MainTokoScreenState extends State<MainTokoScreen> {
  int _currentIndex = 0;
  StreamSubscription<Map<String, dynamic>>? _pushSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppUpdateService().checkAndPromptUpdate(context);
    });
    _pushSub = TokoPushService.instance.events.listen((payload) {
      if (!mounted) return;
      final title = (payload['title'] ?? 'Notifikasi Toko').toString();
      final body = (payload['body'] ?? 'Ada pembaruan pesanan untuk toko Anda.').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$title: $body')),
      );
    });
    TokoState.orders.addListener(_syncOrderAlarm);
    _syncOrderAlarm();
  }

  void _syncOrderAlarm() {
    final pendingIds = TokoState.orders.value
        .where((o) => o['tab'] == 'baru')
        .map((o) => (o['apiId'] ?? o['id'] ?? '').toString())
        .toList();
    IncomingOrderAlarmService.instance.syncPendingOrders(pendingIds);
  }

  @override
  void dispose() {
    TokoState.orders.removeListener(_syncOrderAlarm);
    IncomingOrderAlarmService.instance.dispose();
    _pushSub?.cancel();
    super.dispose();
  }

  void _onTabTapped(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    // ponytail: IndexedStack retains tab states during tab switches; switch to PageView if horizontal swipe gesture requested
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          IndexedStack(
            index: _currentIndex,
            children: [
              TokoHomeScreen(onNavigateTab: _onTabTapped),
              const TokoOrdersScreen(),
              const TokoMenuScreen(),
              const TokoFinanceScreen(),
              TokoProfileScreen(onLogout: widget.onLogout),
            ],
          ),
          ValueListenableBuilder<bool>(
            valueListenable: IncomingOrderAlarmService.instance.isRinging,
            builder: (context, ringing, _) {
              if (!ringing) return const SizedBox.shrink();
              final count = IncomingOrderAlarmService.instance.pendingCount.value;
              return Positioned(
                top: MediaQuery.of(context).padding.top + 8,
                left: 16,
                right: 16,
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.notifications_active_rounded, color: Colors.white, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: InkWell(
                            onTap: () => _onTabTapped(1),
                            child: Text(
                              '$count pesanan baru menunggu konfirmasi!',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            final ids = TokoState.orders.value
                                .where((o) => o['tab'] == 'baru')
                                .map((o) => (o['apiId'] ?? o['id'] ?? '').toString())
                                .toList();
                            IncomingOrderAlarmService.instance.muteCurrentBatch(ids);
                          },
                          child: const Text(
                            'Bisukan',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      bottomNavigationBar: TokoBottomNav(
        currentIndex: _currentIndex,
        onTap: _onTabTapped,
      ),
    );
  }
}
