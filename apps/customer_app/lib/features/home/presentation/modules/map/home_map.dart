import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:rideon/core/models/customer_models.dart';
import 'package:rideon/core/services/customer_api_service.dart';
import 'package:rideon/core/services/osm_nominatim_service.dart';

import 'named_pin.dart';

bool validPoint(num lat, num lng) =>
    lat.abs() <= 90 && lng.abs() <= 180 && (lat != 0 || lng != 0);

Map<String, String> assignedDrivers(List<CustomerOrder> orders, String? uid) =>
    {
      for (final o in orders)
        if (uid != null &&
            uid.isNotEmpty &&
            o.customerId == uid &&
            o.driverId.isNotEmpty &&
            o.driverName.trim().isNotEmpty &&
            const {
              'DRIVER_ASSIGNED',
              'DRIVER_AT_PICKUP',
              'ARRIVED_AT_PICKUP',
              'ARRIVED_AT_STORE',
              'IN_TRANSIT',
              'ON_THE_WAY',
              'PICKED_UP',
            }.contains(o.status))
          o.driverId: o.driverName.trim(),
    };

LatLng? livePoint(Object? raw, String id, DateTime now) {
  if (raw is! Map || raw['driver_id'] != id || raw['is_online'] != true) {
    return null;
  }
  final lat = raw['lat'], lng = raw['lng'], stamp = raw['updated_at'];
  if (lat is! num || lng is! num || !validPoint(lat, lng)) return null;
  final ms = stamp is int
      ? stamp
      : DateTime.tryParse('$stamp')?.millisecondsSinceEpoch;
  if (ms == null ||
      now.millisecondsSinceEpoch - ms > 90000 ||
      ms - now.millisecondsSinceEpoch > 30000) {
    return null;
  }
  return LatLng(lat.toDouble(), lng.toDouble());
}

class HomeMap extends StatefulWidget {
  final bool active, loggedIn;
  const HomeMap({super.key, required this.active, required this.loggedIn});
  @override
  State<HomeMap> createState() => _HomeMapState();
}

class _HomeMapState extends State<HomeMap> with WidgetsBindingObserver {
  final api = CustomerApiService();
  final subscriptions = <String, StreamSubscription<DatabaseEvent>>{};
  final fixes = <String, Object?>{};
  Map<String, String> drivers = {};
  List<PublicStore> stores = [];
  LatLng? user;
  Timer? timer;
  int generation = 0;
  bool foreground = true, visible = false, loading = true, failed = false;
  bool get running => foreground && visible && widget.active;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    stores = api.cachedStores ?? [];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.isCurrentOf(context) ?? true;
    if (visible != current) {
      visible = current;
      restart();
    }
  }

  @override
  void didUpdateWidget(HomeMap old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active || old.loggedIn != widget.loggedIn) {
      restart();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final next = state == AppLifecycleState.resumed;
    if (foreground != next) {
      setState(() {
        foreground = next;
        restart();
      });
    }
  }

  void stop() {
    generation++;
    timer?.cancel();
    for (final s in subscriptions.values) {
      s.cancel();
    }
    subscriptions.clear();
    drivers = {};
    fixes.clear();
  }

  void restart() {
    stop();
    if (!running) return;
    final token = generation;
    OsmNominatimService.tryGetKnownUserPosition().then((p) {
      if (token == generation) setState(() => user = p);
    });
    refresh(token, 0);
  }

  Future<void> refresh(int token, int tick) async {
    if (tick % 4 == 0) unawaited(loadStores(token));
    Map<String, String> next = {};
    if (widget.loggedIn) {
      try {
        final orders = await api.getMyOrders().timeout(
          const Duration(seconds: 10),
        );
        if (token != generation) return;
        if (api.hasSession) next = assignedDrivers(orders, api.cachedUserId);
      } catch (_) {
        /* Hide locations if the order cannot be verified. */
      }
    }
    if (token != generation) return;
    for (final id in subscriptions.keys.toList()) {
      if (!next.containsKey(id)) {
        subscriptions.remove(id)?.cancel();
        fixes.remove(id);
      }
    }
    fixes.removeWhere((id, _) => !next.containsKey(id));
    drivers = next;
    for (final id in drivers.keys) {
      if (subscriptions.containsKey(id)) continue;
      try {
        subscriptions[id] = FirebaseDatabase.instance
            .ref('driver_locations/$id')
            .onValue
            .listen(
              (event) {
                if (token == generation && drivers.containsKey(id)) {
                  setState(() => fixes[id] = event.snapshot.value);
                }
              },
              onError: (_) {
                if (token == generation) setState(() => fixes.remove(id));
              },
              onDone: () {
                if (token == generation) subscriptions.remove(id);
              },
            );
      } catch (_) {
        /* Store pins are available without Firebase. */
      }
    }
    setState(() {});
    timer = Timer(const Duration(seconds: 15), () => refresh(token, tick + 1));
  }

  Future<void> loadStores(int token) async {
    try {
      final list = await api.getStores().timeout(const Duration(seconds: 12));
      if (token != generation) return;
      stores = list;
      failed = false;
    } catch (_) {
      if (token != generation) return;
      failed = true;
      stores = [];
    }
    setState(() => loading = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final markers = <Marker>[
      for (final entry in drivers.entries)
        if (livePoint(fixes[entry.key], entry.key, now) case final point?)
          namedPin(point: point, name: entry.value, driver: true),
    ];
    final driverCount = markers.length;
    final origin = user ?? markers.firstOrNull?.point;
    const distance = Distance();
    final open = stores
        .where(
          (s) =>
              s.isOpen &&
              s.storeName.trim().isNotEmpty &&
              validPoint(s.lat, s.lng),
        )
        .toList();
    double meters(PublicStore s) =>
        origin == null ? 0 : distance(origin, LatLng(s.lat, s.lng));
    if (origin != null) open.sort((a, b) => meters(a).compareTo(meters(b)));
    markers.insertAll(0, [
      for (final s in open.where((s) => meters(s) <= 15000).take(8))
        namedPin(
          point: LatLng(s.lat, s.lng),
          name: s.storeName.trim(),
          driver: false,
        ),
    ]);
    if (user != null) {
      markers.insert(
        0,
        Marker(
          point: user!,
          width: 20,
          height: 20,
          child: const Icon(Icons.my_location, color: Colors.blue, size: 20),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(
                Icons.map_outlined,
                size: 18,
                color: Color(0xff6b48fc),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  user == null ? 'Peta layanan' : 'Di sekitarmu',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (failed)
                TextButton(
                  onPressed: () => loadStores(generation),
                  child: const Text('Coba lagi'),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 200,
              width: double.infinity,
              child: markers.isEmpty
                  ? ColoredBox(
                      color: const Color(0xfff6f4ff),
                      child: Center(
                        child: Text(
                          loading
                              ? 'Memuat peta…'
                              : failed
                              ? 'Peta belum dapat dimuat'
                              : 'Belum ada toko buka atau driver aktif',
                        ),
                      ),
                    )
                  : FlutterMap(
                      key: ValueKey((
                        user,
                        driverCount,
                        markers.length,
                        markers.first.point == user
                            ? null
                            : markers.first.point,
                      )),
                      options: MapOptions(
                        initialCenter: markers.first.point,
                        initialZoom: 15,
                        initialCameraFit: markers.length < 2
                            ? null
                            : CameraFit.coordinates(
                                coordinates: markers
                                    .map((m) => m.point)
                                    .toList(),
                                maxZoom: 17,
                                padding: const EdgeInsets.fromLTRB(
                                  62,
                                  76,
                                  62,
                                  24,
                                ),
                              ),
                        interactionOptions: const InteractionOptions(
                          flags:
                              InteractiveFlag.pinchZoom |
                              InteractiveFlag.doubleTapZoom |
                              InteractiveFlag.pinchMove,
                        ),
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'app.rideons.customer',
                        ),
                        MarkerLayer(markers: markers),
                        const Align(
                          alignment: Alignment.bottomRight,
                          child: ColoredBox(
                            color: Colors.white,
                            child: Text(
                              ' © OpenStreetMap contributors ',
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (drivers.length > driverCount)
            const Text(
              'Menunggu lokasi driver…',
              style: TextStyle(fontSize: 12),
            ),
        ],
      ),
    );
  }
}
