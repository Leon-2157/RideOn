const qaFinanceHealth = {
  'service': 'rideon-api',
  'environment': 'qa',
  'database': 'connected',
  'customer_auth_contract': 1,
  'order_contract': 2,
  'finance_qa': true,
};

Map<String, Object> qaCheckoutCapabilities({
  bool cash = true,
  bool qris = true,
}) => {
  'checkout_contract': 1,
  'environment': 'qa',
  'payment_methods': <String, List<String>>{
    'RIDE_MOTOR': [if (cash) 'CASH', if (qris) 'QRIS'],
    'RIDE_MOBIL': [if (cash) 'CASH', if (qris) 'QRIS'],
    'FLEX_FOOD': [if (qris) 'QRIS'],
    'FLEX_SEND': [if (cash) 'CASH'],
  },
};

Map<String, Object?> qaPayment(
  Map<String, dynamic> order, {
  Object attemptId = 'qa-attempt-1',
  String reference = 'QA-ref-1',
  String status = 'PENDING',
  int uniqueCode = 123,
  String serverTime = '2026-12-18T12:00:00Z',
  String expiresAt = '2026-12-18T12:15:00Z',
}) => {
  'payment': {
    'id': attemptId,
    'reference_id': reference,
    'order_id': order['id'],
    'order_code': order['order_code'],
    'user_id': order['customer_id'],
    'service_type': order['service_type'],
    'order_version': order['order_version'],
    'payment_method': 'QRIS',
    'environment': 'qa',
    'simulated': true,
    'base_amount': order['total_customer_pay'],
    'unique_code': uniqueCode,
    'payable_amount': (order['total_customer_pay'] as int) + uniqueCode,
    'server_time': serverTime,
    'expires_at': expiresAt,
    'status': status,
  },
};

Map<String, Object?> qaPaymentSummary(String status) => {
  'payment': {'status': status, 'simulated': true},
};
