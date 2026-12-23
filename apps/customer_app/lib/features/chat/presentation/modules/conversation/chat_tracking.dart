enum ChatPresence { online, offline, unknown }

class ChatTracking {
  final String orderId;
  final String customerId;
  final String driverId;
  final int version;
  final String status;
  final DateTime? serverTime;
  final DateTime? presenceExpiresAt;
  final ChatPresence presence;

  ChatTracking.fromMap(Map<String, dynamic> row)
    : orderId = row['order_id'] as String,
      customerId = row['customer_id'] as String,
      driverId = row['driver_id'] as String? ?? '',
      version = row['order_version'] as int,
      status = row['status'] as String,
      serverTime = _utc(row['server_time']),
      presenceExpiresAt = _utc(row['presence_expires_at']),
      presence = switch (row['presence']) {
        'ONLINE' => ChatPresence.online,
        'OFFLINE' => ChatPresence.offline,
        _ => ChatPresence.unknown,
      } {
    if (version < 1 || status.isEmpty) {
      throw const FormatException('Status pelacakan tidak valid');
    }
  }

  static DateTime? _utc(Object? value) {
    final date = value is String ? DateTime.tryParse(value) : null;
    return date?.isUtc == true ? date : null;
  }

  Duration remaining(Duration requestElapsed) {
    final now = serverTime;
    final expiry = presenceExpiresAt;
    if (now == null || expiry == null || presence == ChatPresence.unknown) {
      return Duration.zero;
    }
    // Subtract the whole round trip so arrival latency never extends presence.
    return expiry.difference(now) - requestElapsed;
  }
}
