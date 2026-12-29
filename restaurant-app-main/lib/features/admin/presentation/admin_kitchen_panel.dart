import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/network/restaurant_api.dart';
import '../../../core/services/bluetooth_print_service.dart';
import '../../../core/services/receipt_print_service.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/hospitality_theme.dart';

class AdminKitchenPanel extends StatefulWidget {
  const AdminKitchenPanel({
    super.key,
    required this.initialOrders,
    required this.branchId,
    required this.reloadAdmin,
  });
  final List<Map<String, dynamic>> initialOrders;
  final String? branchId;
  final VoidCallback reloadAdmin;
  @override
  State<AdminKitchenPanel> createState() => _AdminKitchenPanelState();
}

class _AdminKitchenPanelState extends State<AdminKitchenPanel> {
  late List<Map<String, dynamic>> orders;
  Timer? clock, poller;
  final busy = <String>{};
  bool refreshing = false;
  bool soundAlerts = true;
  bool showOlder = false;
  Set<String> _knownIds = {};
  static const active = {'Pending', 'Accepted', 'Preparing', 'Ready'};
  static const _maxLiveAge = Duration(hours: 18);

  bool _isRecent(Map<String, dynamic> o) =>
      DateTime.now().difference(_created(o)) <= _maxLiveAge;

  @override
  void initState() {
    super.initState();
    orders = _active(widget.initialOrders);
    _knownIds = orders.map((o) => '${o['_id'] ?? ''}').toSet();
    clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    poller = Timer.periodic(const Duration(seconds: 10), (_) => _refresh());
  }

  @override
  void didUpdateWidget(covariant AdminKitchenPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialOrders != widget.initialOrders && !refreshing) {
      orders = _active(widget.initialOrders);
    }
  }

  @override
  void dispose() {
    clock?.cancel();
    poller?.cancel();
    super.dispose();
  }

  List<Map<String, dynamic>> _active(List<Map<String, dynamic>> source) {
    final result = source
        .where((o) =>
            active.contains(o['status']) && o['paymentStatus'] != 'Paid')
        .toList();
    result.sort((a, b) => _created(a).compareTo(_created(b)));
    return result;
  }

  Future<void> _refresh() async {
    if (refreshing || widget.branchId == null) return;
    refreshing = true;
    try {
      final data = await RestaurantApi.getOrders(branchId: widget.branchId);
      final nextActive = _active(data);
      final incomingNew = nextActive.where((o) {
        final oid = '${o['_id'] ?? ''}';
        return oid.isNotEmpty &&
            !_knownIds.contains(oid) &&
            o['status'] == 'Pending';
      }).toList();
      _knownIds = nextActive.map((o) => '${o['_id'] ?? ''}').toSet();
      if (mounted) {
        setState(() => orders = nextActive);
        if (soundAlerts && incomingNew.isNotEmpty) {
          SystemSound.play(SystemSoundType.alert);
          HapticFeedback.heavyImpact();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '🔔 ${incomingNew.length} New KOT Order${incomingNew.length > 1 ? 's' : ''} received!',
              ),
              backgroundColor: const Color(0xFFD92D20),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (_) {
    } finally {
      refreshing = false;
    }
  }

  String selectedStation = 'All';

  bool _matchesStation(Map<String, dynamic> order) {
    if (selectedStation == 'All') return true;
    final items = (order['items'] as List? ?? const []).whereType<Map>();
    final s = selectedStation.toLowerCase();
    for (final raw in items) {
      final m = raw['menuItem'];
      final name = (m is Map ? '${m['name'] ?? ''}' : '${raw['itemName'] ?? ''}')
          .toLowerCase();
      if (s == 'tandoor' &&
          RegExp(r'naan|roti|kulcha|paratha|tikka|tandoor|kabab|kebab').hasMatch(name)) {
        return true;
      }
      if (s == 'chinese' &&
          RegExp(r'noodle|manchurian|chowmein|fried rice|chilli|momos|spring roll|hakka|schezwan').hasMatch(name)) {
        return true;
      }
      if (s == 'pizza' &&
          RegExp(r'pizza|pasta|burger|sandwich|fries|garlic bread').hasMatch(name)) {
        return true;
      }
      if (s == 'beverages' &&
          RegExp(r'tea|chai|coffee|shake|lassi|juice|mojito|soda|coke|pepsi|sprite|water|mocktail|cold').hasMatch(name)) {
        return true;
      }
      if (s == 'main kitchen') return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final staleCount = orders.where((o) => !_isRecent(o)).length;
    final visibleOrders = orders
        .where((o) => (showOlder || _isRecent(o)) && _matchesStation(o))
        .toList();
    final pending = visibleOrders.where((o) => o['status'] == 'Pending').length;
    final cooking = visibleOrders.where((o) => o['status'] == 'Preparing').length;
    final ready = visibleOrders.where((o) => o['status'] == 'Ready').length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Kitchen Display System (KDS)',
                style: GoogleFonts.dmSans(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF0F172A),
                  letterSpacing: -0.4,
                ),
              ),
            ),
            if (staleCount > 0) ...[
              FilterChip(
                label: Text(
                  showOlder ? 'Showing Older ($staleCount)' : 'Show Older ($staleCount)',
                  style: const TextStyle(fontSize: 12),
                ),
                selected: showOlder,
                onSelected: (v) => setState(() => showOlder = v),
              ),
              const SizedBox(width: 8),
            ],
            FilterChip(
              avatar: Icon(
                soundAlerts
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_off_outlined,
                size: 16,
                color: soundAlerts
                    ? const Color(0xFF059669)
                    : const Color(0xFF64748B),
              ),
              label: Text(soundAlerts ? 'Sound ON' : 'Muted'),
              selected: soundAlerts,
              onSelected: (v) => setState(() => soundAlerts = v),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: _refresh,
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF0F172A),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.refresh_rounded, size: 17),
              label: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _metric('Pending', pending, const Color(0xFF0D7A57)),
            _metric('Preparing', cooking, const Color(0xFFD97706)),
            _metric('Ready', ready, const Color(0xFF2563EB)),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: const [
            'All',
            'Main Kitchen',
            'Tandoor',
            'Chinese',
            'Pizza',
            'Beverages',
          ].map((station) {
            final sel = selectedStation == station;
            return ChoiceChip(
              label: Text(station),
              selected: sel,
              selectedColor: const Color(0xFFD92D20),
              labelStyle: TextStyle(
                color: sel ? Colors.white : const Color(0xFF1F2937),
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
              onSelected: (_) => setState(() => selectedStation = station),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),
        if (visibleOrders.isEmpty)
          _empty()
        else
          LayoutBuilder(
            builder: (_, box) {
              final columns = box.maxWidth >= 1200
                  ? 3
                  : box.maxWidth >= 720
                  ? 2
                  : 1;
              final width = (box.maxWidth - (columns - 1) * 14) / columns;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: visibleOrders
                    .map((o) => SizedBox(width: width, child: _ticket(o)))
                    .toList(),
              );
            },
          ),
      ],
    );
  }

  Widget _metric(String label, int value, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      '$label  $value',
      style: TextStyle(color: color, fontWeight: FontWeight.w700),
    ),
  );
  Widget _empty() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(52),
    decoration: _decoration(),
    child: const Column(
      children: [
        Icon(Icons.soup_kitchen_outlined, size: 48, color: Color(0xFFB59A8B)),
        SizedBox(height: 12),
        Text('Kitchen queue is clear.'),
      ],
    ),
  );

  Widget _ticket(Map<String, dynamic> order) {
    final id = '${order['_id']}';
    final status = '${order['status'] ?? 'Pending'}';
    final elapsed = DateTime.now().difference(_created(order));
    final urgent = elapsed.inMinutes >= 20 && status != 'Ready';
    final tableData = order['tableId'];
    final table = tableData is Map
        ? '${tableData['name'] ?? 'Table'}'
        : '${order['orderType'] ?? 'Takeaway'}';
    final items = (order['items'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final next = status == 'Pending' || status == 'Accepted'
        ? 'Preparing'
        : status == 'Preparing'
        ? 'Ready'
        : 'Served';
    return Container(
      decoration: _decoration(
        border: urgent ? const Color(0xFFC84435) : _statusColor(status),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: _statusColor(status).withValues(alpha: .1),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(17),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '#${_shortId(id)} · $table',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  _elapsed(elapsed),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: urgent
                        ? const Color(0xFFC84435)
                        : const Color(0xFF5E514A),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...items.map((item) {
                  final menu = item['menuItem'];
                  final name = menu is Map ? menu['name'] : 'Menu item';
                  final extras = [
                    if ('${item['selectedVariant'] ?? ''}'.isNotEmpty)
                      item['selectedVariant'],
                    ...(item['selectedAddOns'] as List? ?? const []),
                  ].join(', ');
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 29,
                          height: 29,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF1D6),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${item['quantity'] ?? 1}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$name',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (extras.isNotEmpty)
                                Text(
                                  extras,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF667085),
                                  ),
                                ),
                              if ('${item['notes'] ?? ''}'.isNotEmpty)
                                Text(
                                  'Note: ${item['notes']}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFFC84435),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                if ('${order['kitchenNotes'] ?? ''}'.isNotEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    color: const Color(0xFFFFF3D7),
                    child: Text('Kitchen note: ${order['kitchenNotes']}'),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    IconButton.outlined(
                      tooltip: 'Reprint KOT Slip',
                      onPressed: () => _reprintKot(order),
                      icon: const Icon(Icons.print_rounded, size: 19),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: _statusColor(status),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                        ),
                        onPressed: busy.contains(id)
                            ? null
                            : () => _advance(order, next),
                        icon: busy.contains(id)
                            ? const SizedBox(
                                width: 17,
                                height: 17,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: HospitalityColors.surface,
                                ),
                              )
                            : Icon(
                                next == 'Ready'
                                    ? Icons.soup_kitchen_rounded
                                    : next == 'Served'
                                    ? Icons.room_service_rounded
                                    : Icons.local_fire_department_rounded,
                              ),
                        label: Text(
                          next == 'Preparing'
                              ? 'Start Cooking'
                              : next == 'Ready'
                              ? 'Mark Ready'
                              : 'Mark Served',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _reprintKot(Map<String, dynamic> order) async {
    final id = '${order['_id'] ?? ''}';
    if (id.isEmpty) return;
    try {
      final paperWidth =
          (LocalStorage.getPrinterConfig()['paperWidth'] as num?)?.toInt() ?? 80;
      final data = await RestaurantApi.getKotReceipt(id, width: paperWidth);
      final rawText = '${data['rawText'] ?? ''}'.trim();
      if (rawText.isEmpty) return;
      if (kIsWeb) {
        final escaped = rawText
            .replaceAll('&', '&amp;')
            .replaceAll('<', '&lt;')
            .replaceAll('>', '&gt;');
        final html =
            '<div class="receipt"><pre style="margin:0;font-size:11px;line-height:1.35;white-space:pre-wrap;font-family:monospace;">$escaped</pre></div>';
        await printReceiptHtml(html, title: 'KOT Slip');
      } else {
        final btRes = await BluetoothPrintService.printRawSlip(
          rawText: rawText,
          title: 'KOT SLIP',
          paperWidthMm: paperWidth,
        );
        if (btRes.ok) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('KOT sent to Bluetooth thermal printer!'),
                backgroundColor: Color(0xFF059669),
              ),
            );
          }
          return;
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(btRes.message)),
          );
          await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('KOT Slip Preview'),
              content: SingleChildScrollView(
                child: SelectableText(
                  rawText,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(RestaurantApi.messageFor(e))),
        );
      }
    }
  }

  Future<void> _advance(Map<String, dynamic> order, String next) async {
    HapticFeedback.mediumImpact();
    final id = '${order['_id']}';
    setState(() => busy.add(id));
    try {
      await RestaurantApi.updateOrderStatus(id, next);
      await _refresh();
      widget.reloadAdmin();
      if (mounted && next == 'Ready') {
        _message('Order ready. Waiter dashboard notified.');
      }
    } catch (error) {
      if (mounted) _message(RestaurantApi.messageFor(error));
    } finally {
      if (mounted) setState(() => busy.remove(id));
    }
  }

  DateTime _created(Map<String, dynamic> o) =>
      DateTime.tryParse('${o['createdAt'] ?? ''}')?.toLocal() ?? DateTime.now();
  String _elapsed(Duration d) => d.inMinutes < 1
      ? 'Now'
      : d.inHours > 0
      ? '${d.inHours}h ${d.inMinutes % 60}m'
      : '${d.inMinutes}m';
  String _shortId(String id) =>
      id.length > 6 ? id.substring(id.length - 6).toUpperCase() : id;
  Color _statusColor(String s) => switch (s) {
    'Preparing' => const Color(0xFFD92D20),
    'Ready' => const Color(0xFF2F8A61),
    'Accepted' => const Color(0xFF3B74B9),
    _ => const Color(0xFFE5A12B),
  };
  BoxDecoration _decoration({Color? border}) => BoxDecoration(
    color: HospitalityColors.surface,
    borderRadius: BorderRadius.circular(HospitalityRadius.medium),
    border: Border.all(
      color: border ?? HospitalityColors.outline,
      width: border == null ? 1 : 1.5,
    ),
  );
  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
  );
}
