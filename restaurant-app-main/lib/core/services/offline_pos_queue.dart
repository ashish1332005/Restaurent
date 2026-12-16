import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../network/restaurant_api.dart';

class OfflinePosQueue {
  static const _storageKey = 'mehmaan_offline_pos_queue_v1';

  static Future<List<Map<String, dynamic>>> getPending() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<void> enqueue({
    required Map<String, dynamic> orderPayload,
    Map<String, dynamic>? paymentPayload,
    required double total,
  }) async {
    final list = await getPending();
    list.add({
      'id': 'OFF-${DateTime.now().millisecondsSinceEpoch}',
      'queuedAt': DateTime.now().toIso8601String(),
      'total': total,
      'orderPayload': orderPayload,
      if (paymentPayload != null) 'paymentPayload': paymentPayload,
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(list));
  }

  static Future<int> syncAll() async {
    final list = await getPending();
    if (list.isEmpty) return 0;
    final remaining = <Map<String, dynamic>>[];
    int synced = 0;

    for (final entry in list) {
      try {
        final orderPayload = Map<String, dynamic>.from(
          entry['orderPayload'] as Map? ?? const {},
        );
        final order = await RestaurantApi.createOrder(orderPayload);
        final orderId = '${order['_id'] ?? ''}';
        final pay = entry['paymentPayload'];
        if (pay is Map && orderId.isNotEmpty) {
          await RestaurantApi.createBill(
            orderId,
            Map<String, dynamic>.from(pay),
          );
        }
        synced++;
      } catch (_) {
        remaining.add(entry);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(remaining));
    return synced;
  }
}
