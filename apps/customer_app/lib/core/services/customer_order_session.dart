part of 'customer_api_service.dart';

// No addresses, cart, payment data or credentials in the recovery journal.
class _OrderPointer {
  final String key;
  final String fingerprint;
  final String id;
  final int version;

  const _OrderPointer(
    this.key,
    this.fingerprint, [
    this.id = '',
    this.version = 0,
  ]);

  factory _OrderPointer.pending(String fingerprint) {
    final random = Random.secure();
    final key = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return _OrderPointer(key, fingerprint);
  }

  factory _OrderPointer.decode(String raw) {
    final data = jsonDecode(raw) as Map<String, dynamic>;
    return _OrderPointer(
      data['key'],
      data['fingerprint'],
      data['id'],
      data['version'],
    );
  }

  String encode() => jsonEncode({
    'key': key,
    'fingerprint': fingerprint,
    'id': id,
    'version': version,
  });

  // Stable local equality check over the ordered request fields, not the
  // idempotency key. The server independently verifies the submitted payload.
  static String digest(Map<String, dynamic> body) {
    var hash = 0xcbf29ce484222325;
    for (final byte in utf8.encode(jsonEncode(body))) {
      hash = (hash ^ byte) * 0x100000001b3;
    }
    return hash.toRadixString(16);
  }
}

enum _ReceiptAction { approve, reject, escalate }

class _OrderSession {
  _OrderSession(this.api, this.generation, this.owner);

  final CustomerApiService api;
  final int generation;
  final String owner;
  String get _storageKey =>
      'customer_order_v1:${CustomerApiService._scope}:$owner';
  final _latest = <String, CustomerOrder>{};
  final _attempts = <(String, int), (Object?, String, int, int, DateTime)>{};
  final _mutating = <String>{};
  late final SharedPreferences _prefs;
  late final Future<void> _ready = _load();
  _OrderPointer? _pointer;
  ({String fingerprint, Future<CustomerOrder> result})? _creating;
  Future<CustomerOrder?>? _recovering;

  void _guard() => api._guard(generation);

  Future<void> _load() async {
    _prefs = await SharedPreferences.getInstance();
    _guard();
    final raw = _prefs.getString(_storageKey);
    if (raw != null) _pointer = _OrderPointer.decode(raw);
  }

  Future<void> _save(_OrderPointer? next, CustomerOrder? active) async {
    _guard();
    final previous = _pointer;
    _pointer = next;
    final encoded = next?.encode();
    if (encoded != previous?.encode()) {
      try {
        final ok = encoded == null
            ? await _prefs.remove(_storageKey)
            : await _prefs.setString(_storageKey, encoded);
        _guard();
        if (!ok) throw CustomerApiException('Gagal menyimpan penanda pesanan');
      } catch (_) {
        // A failed write must not make the next submit skip the durable write.
        if (identical(next, _pointer)) _pointer = previous;
        rethrow;
      }
    }
    if (identical(next, _pointer)) api._activeOrder.value = active;
  }

  CustomerOrder _read(Map<String, dynamic> data, {String? id, String? key}) {
    _guard();
    final raw = data['order'] as Map<String, dynamic>? ?? data;
    final order = CustomerOrder.fromJson({
      ...raw,
      if (raw['qris'] == null && data['qris'] != null) 'qris': data['qris'],
    });
    if (raw['id'] is! String ||
        !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(order.id) ||
        (id != null && order.id != id) ||
        (key != null && order.idempotencyKey != key) ||
        (order.customerId.isNotEmpty && order.customerId != owner)) {
      throw CustomerApiException('Identitas pesanan tidak sesuai');
    }
    return order;
  }

  // All sources share a version floor, including responses that arrive after
  // a cancel, a newer poll or a restart. Never revive a terminal order.
  Future<CustomerOrder> _observe(
    CustomerOrder order, {
    bool adopt = false,
  }) async {
    _guard();
    final previous = _latest[order.id];
    if (previous != null && !order.supersedes(previous)) order = previous;
    final pointer = _pointer;
    final known = pointer?.id == order.id;
    if (known) {
      if (order.orderVersion < pointer!.version) {
        throw CustomerApiException('Versi pesanan belum mutakhir');
      }
      if (pointer.key.isNotEmpty &&
          order.idempotencyKey.isNotEmpty &&
          pointer.key != order.idempotencyKey) {
        throw CustomerApiException('Kunci pesanan tidak sesuai');
      }
    }
    _latest[order.id] = order;
    if (order.isActive && (known || adopt)) {
      final same =
          known ||
          (pointer != null &&
              pointer.key.isNotEmpty &&
              pointer.key == order.idempotencyKey);
      await _save(
        _OrderPointer(
          same ? pointer!.key : order.idempotencyKey,
          same ? pointer!.fingerprint : '',
          order.id,
          order.orderVersion,
        ),
        order,
      );
    } else if (order.isTerminal && (known || adopt)) {
      await _save(null, null);
    }
    _guard();
    return _latest[order.id]!;
  }

  Future<List<CustomerOrder>> list({String? key, bool active = false}) async {
    await _ready;
    _guard();
    final path = Uri(
      path: '/v1/orders',
      queryParameters: {
        'customer_id': owner,
        'idempotency_key': ?key,
        if (active) 'active': 'true',
      },
    );
    final data = await api._requestJson('GET', path.toString());
    _guard();
    final rows = data['orders'];
    if (rows is! List || ((active || key != null) && rows.length > 1)) {
      throw CustomerApiException('Daftar pesanan tidak valid');
    }
    final orders = <CustomerOrder>[];
    for (final row in rows) {
      final order = _read(row, key: key);
      if (order.status.isEmpty) {
        throw CustomerApiException('Status pesanan tidak tersedia');
      }
      orders.add(await _observe(order));
    }
    _guard();
    return orders;
  }

  // Activity reads the order and checks payment in parallel. A newer object
  // for the same bill isn't stale; a changed payment snapshot still is.
  static Object _paymentSnapshot(CustomerOrder order) => (
    order.id,
    order.customerId,
    order.orderCode,
    order.idempotencyKey,
    order.orderVersion,
    order.serviceType,
    order.status,
    order.driverId,
    order.paymentMethod,
    order.paymentStatus,
    order.paymentOutcome,
    order.hasCustomerTotal,
    order.totalCustomerPay,
  );

  Future<CustomerOrder> detail(String id, {bool requireFresh = false}) async {
    await _ready;
    _guard();
    final data = await api._requestJson(
      'GET',
      '/v1/orders/${Uri.encodeComponent(id)}',
    );
    final read = _read(data, id: id);
    final observed = await _observe(read);
    if (requireFresh && _paymentSnapshot(read) != _paymentSnapshot(observed)) {
      throw CustomerApiException('Versi tagihan belum mutakhir.');
    }
    return observed;
  }

  Future<CustomerOrder?> recover() {
    final creating = _creating;
    if (creating != null) {
      return creating.result.then((order) => order.isActive ? order : null);
    }
    return _recovering ??= _recover().whenComplete(() => _recovering = null);
  }

  Future<CustomerOrder?> _recover() async {
    await _ready;
    _guard();
    final pointer = _pointer;
    if (pointer != null && pointer.id.isEmpty) {
      final match = (await list(key: pointer.key)).firstOrNull;
      // Keep an unacknowledged terminal result for the actual retry. An
      // automatic startup check must not turn that retry into a new intent.
      if (match != null && match.isActive) return _observe(match, adopt: true);
    }
    final active = (await list(active: true)).firstOrNull;
    if (active != null && active.isActive) return _observe(active, adopt: true);
    if (pointer != null &&
        pointer.id.isNotEmpty &&
        _pointer?.id == pointer.id) {
      final known = await detail(pointer.id);
      if (known.isActive) return known;
    }
    _guard();
    return null;
  }

  Future<CustomerOrder> create(Map<String, dynamic> body) async {
    final fingerprint = _OrderPointer.digest(body);
    final creating = _creating;
    if (creating != null) {
      if (creating.fingerprint != fingerprint) {
        throw CustomerApiException('Pesanan lain sedang diproses');
      }
      return creating.result;
    }
    final result = _create(body, fingerprint);
    _creating = (fingerprint: fingerprint, result: result);
    try {
      return await result;
    } finally {
      _creating = null;
    }
  }

  Future<CustomerOrder> _create(
    Map<String, dynamic> body,
    String fingerprint,
  ) async {
    await _recovering;
    await _ready;
    _guard();
    final previous = _pointer;
    if (previous != null) {
      final match = previous.id.isNotEmpty
          ? await detail(previous.id)
          : (await list(key: previous.key)).firstOrNull;
      _guard();
      if (match != null) {
        if (match.status.isEmpty) {
          throw CustomerApiException('Status pesanan belum pasti');
        }
        final confirmed = await _observe(match, adopt: true);
        if (previous.fingerprint == fingerprint) return confirmed;
        throw CustomerApiException(
          'Periksa pesanan sebelumnya di Aktivitas sebelum memesan lagi',
        );
      }
      final active = (await list(active: true)).firstOrNull;
      if (active != null && active.isActive) {
        final confirmed = await _observe(active, adopt: true);
        if (active.idempotencyKey == previous.key &&
            previous.fingerprint == fingerprint) {
          return confirmed;
        }
        throw CustomerApiException('Masih ada pesanan aktif. Buka Aktivitas.');
      }
    }
    final intent = previous != null && previous.fingerprint == fingerprint
        ? previous
        : _OrderPointer.pending(fingerprint);
    var submitted = false;
    CustomerOrder order;
    try {
      final data = await api._requestJson(
        'POST',
        '/v1/orders',
        body: {...body, 'idempotency_key': intent.key},
        requireFinance: true,
        beforeSend: () async {
          // Do not replace a recovery pointer for a failed preflight.
          await _save(intent, null);
          _guard();
          submitted = true;
        },
      );
      final raw = data['order'] as Map<String, dynamic>? ?? data;
      order = _read({
        ...data,
        'order': {'idempotency_key': intent.key, ...raw},
      }, key: intent.key);
      if (order.status.isEmpty) {
        throw CustomerApiException('Status pesanan belum pasti');
      }
    } catch (error) {
      _guard();
      if (!submitted) rethrow;
      final code = error is CustomerApiException ? error.statusCode : null;
      if (const {400, 403, 422}.contains(code)) {
        await _save(null, null);
        rethrow;
      }
      // A timeout or an invalid success response can follow a committed POST.
      // Only an explicit user retry may send again, never this lookup.
      CustomerOrder? match;
      try {
        match = (await list(key: intent.key)).firstOrNull;
        if (match == null && code == 409) {
          final active = (await list(active: true)).firstOrNull;
          if (active != null && active.isActive) {
            await _observe(active, adopt: true);
          }
        }
      } catch (_) {
        _guard();
        // Preserve the original rejection and the journal if lookup also fails.
        if (code == 409 || code == 503) throw error;
        rethrow;
      }
      if (match == null) rethrow;
      order = match;
    }
    return _observe(order, adopt: true);
  }

  Future<CustomerOrder> reviewReceipt(
    CustomerOrder order,
    _ReceiptAction action,
  ) async {
    _guard();
    final id = order.id;
    final current = _latest[id];
    final approve = action == _ReceiptAction.approve;
    if (current == null ||
        current.customerId != owner ||
        order.customerId != owner ||
        !current.canReviewReceipt ||
        !order.canReviewReceipt ||
        !order.supersedes(current) ||
        order.orderVersion != current.orderVersion ||
        (approve && !api.canApproveReceipt(current)) ||
        (!approve && !CustomerEnvironment.qa) ||
        (action == _ReceiptAction.reject && !current.pendingReceipt) ||
        !_mutating.add(id)) {
      throw CustomerApiException('Perbarui dan periksa kembali nota.');
    }
    try {
      final path = '/v1/orders/$id/${action.name}-receipt';
      final body = {
        'order_version': current.orderVersion,
        'proposed_total': current.proposedTotal,
      };
      if (action == _ReceiptAction.escalate) {
        final result = await api._requestJson('POST', path, body: body);
        _guard();
        final ticket = result['ticket_id'];
        if (result['id'] != id ||
            result['order_version'] != current.orderVersion ||
            ticket is! String ||
            ticket.trim().isEmpty) {
          throw CustomerApiException('Tiket nota belum terkonfirmasi.');
        }
        return current;
      }
      try {
        await api._requestJson('POST', path, body: body);
      } on CustomerApiException {
        // A lost response or conflict also needs a fresh authoritative read.
        _guard();
      }
      final result = await detail(id, requireFresh: true);
      if (result.orderVersion != current.orderVersion + 1 ||
          result.customerId != owner ||
          !result.sameReceiptEvidence(current) ||
          result.receiptStatus != (approve ? 'CONFIRMED' : 'REJECTED') ||
          result.proposedTotal != (approve ? null : current.proposedTotal) ||
          !result.hasCustomerTotal ||
          result.totalCustomerPay !=
              (approve ? current.proposedTotal : current.totalCustomerPay)) {
        throw CustomerApiException('Periksa keputusan dan versi nota terbaru.');
      }
      return result;
    } finally {
      _mutating.remove(id);
    }
  }

  Future<void> cancel(String id, String reason) async {
    if (!_mutating.add(id)) {
      throw CustomerApiException('Pesanan sedang diperbarui.');
    }
    try {
      await _cancel(id, reason);
    } finally {
      _mutating.remove(id);
    }
  }

  Future<void> _cancel(String id, String reason) async {
    await _ready;
    _guard();
    try {
      final data = await api._requestJson(
        'PATCH',
        '/v1/orders/${Uri.encodeComponent(id)}/status',
        body: {'status': 'CANCELLED', 'cancel_reason': reason},
      );
      final raw = data['order'] as Map<String, dynamic>? ?? data;
      if (raw['id'] == id && raw['status'] == 'CANCELLED') {
        final confirmed = await _observe(
          _read({
            ...?_latest[id]?.toJson(),
            ...raw,
            'order_version': raw['order_version'],
          }, id: id),
        );
        if (confirmed.status == 'CANCELLED') return;
      }
    } on CustomerApiException {
      _guard();
    }
    // Neither a bare 2xx nor losing the PATCH response proves cancellation.
    final current = await detail(id);
    if (current.status != 'CANCELLED') {
      throw CustomerApiException(
        'Pembatalan belum dikonfirmasi. Periksa status pesanan.',
      );
    }
  }
}
