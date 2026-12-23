part of 'customer_api_service.dart';

typedef CustomerOrderPage = ({List<CustomerOrder> orders, String? nextCursor});

extension CustomerOrderHistoryApi on CustomerApiService {
  Future<CustomerOrderPage> getOrderHistory({
    String scope = 'ALL',
    String? service,
    String? cursor,
  }) async {
    const limit = 20;
    final generation = _generation;
    await getToken();
    _guard(generation);
    final owner = cachedUserId;
    if (!hasSession || owner == null) {
      throw CustomerApiException('Masuk untuk membaca riwayat.', 401);
    }
    final path = Uri(
      path: '/v1/orders',
      queryParameters: {
        'history': 'true',
        'scope': scope,
        'service': ?service,
        'limit': '$limit',
        'cursor': ?cursor,
      },
    );
    final data = await _requestJson('GET', path.toString());
    _guard(generation);
    final rows = data['orders'];
    final next = data['next_cursor'];
    if (rows is! List ||
        rows.length > limit ||
        !data.containsKey('next_cursor') ||
        (next != null &&
            (next is! String ||
                next.isEmpty ||
                next == cursor ||
                rows.length != limit))) {
      throw CustomerApiException('Halaman riwayat tidak valid.');
    }
    final orders = <CustomerOrder>[];
    final ids = <String>{};
    for (final row in rows) {
      if (row is! Map<String, dynamic> ||
          row['customer_id'] != owner ||
          row['id'] is! String) {
        throw CustomerApiException('Riwayat bukan milik sesi ini.');
      }
      final order = CustomerOrder.fromJson(row);
      final serviceMatches =
          service == null ||
          (service == 'FLEX_RIDE'
              ? order.serviceType == 'RIDE_MOTOR' ||
                    order.serviceType == 'RIDE_MOBIL'
              : order.serviceType == service);
      if (order.id.isEmpty ||
          !ids.add(order.id) ||
          order.status.isEmpty ||
          order.orderVersion < 1 ||
          !serviceMatches ||
          (scope == 'ACTIVE' && !order.isActive) ||
          (scope == 'HISTORY' && !order.isTerminal)) {
        throw CustomerApiException('Isi halaman riwayat tidak sesuai.');
      }
      orders.add(order);
    }
    return (
      orders: List<CustomerOrder>.unmodifiable(orders),
      nextCursor: next as String?,
    );
  }
}
