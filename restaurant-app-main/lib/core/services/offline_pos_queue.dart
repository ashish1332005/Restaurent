import 'dart:convert';
import 'package:hive/hive.dart';
import '../network/restaurant_api.dart';

class OfflinePosQueue {
  static const _boxName = 'app_preferences';
  static const _storageKey = 'mehmaan_offline_pos_queue_v1';

  static Future<List<Map<String, dynamic>>> getPending() async {
    try {
      final box = Hive.box(_boxName);
      final raw = box.get(_storageKey)?.toString();
      if (raw == null || raw.isEmpty) return [];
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
    try {
      final box = Hive.box(_boxName);
      await box.put(_storageKey, jsonEncode(list));
    } catch (_) {}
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

    try {
      final box = Hive.box(_boxName);
      await box.put(_storageKey, jsonEncode(remaining));
    } catch (_) {}
    return synced;
  }
}
