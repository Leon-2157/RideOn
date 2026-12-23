part of 'customer_api_service.dart';

extension CustomerTrackingApi on CustomerApiService {
  Future<Map<String, dynamic>> getOrderTracking(String orderId) async {
    final generation = _generation;
    await getToken();
    _guard(generation);
    if (!hasSession || !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(orderId)) {
      throw CustomerApiException('Sesi atau pesanan tidak valid.');
    }
    final customerId = cachedUserId;
    final result = await _requestJson('GET', '/v1/orders/$orderId/tracking');
    if (result['order_id'] != orderId || result['customer_id'] != customerId) {
      throw CustomerApiException('Identitas pelacakan tidak sesuai.');
    }
    return result;
  }
}
