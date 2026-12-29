import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/network/restaurant_api.dart';
import '../../../core/services/bluetooth_print_service.dart';
import '../../../core/services/offline_pos_queue.dart';
import '../../../core/services/receipt_print_service.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/hospitality_theme.dart';
import '../../../core/theme/headless_select_field.dart';

class AdminPosPanel extends StatefulWidget {
  const AdminPosPanel({
    super.key,
    required this.menu,
    required this.tables,
    required this.branchId,
    required this.reload,
    this.orders = const [],
    this.initialTableId,
    this.onBackToTables,
  });
  final List<Map<String, dynamic>> menu;
  final List<Map<String, dynamic>> tables;
  final List<Map<String, dynamic>> orders;
  final String? branchId;
  final String? initialTableId;
  final VoidCallback reload;
  final VoidCallback? onBackToTables;
  @override
  State<AdminPosPanel> createState() => _AdminPosPanelState();
}

class _AdminPosPanelState extends State<AdminPosPanel> {
  final cart = <String, _PosLine>{};
  final List<Map<String, dynamic>> heldOrders = [];
  final search = TextEditingController();
  final discount = TextEditingController(text: '0');
  final customerName = TextEditingController();
  final customerPhone = TextEditingController();
  final aggregatorOrderId = TextEditingController();
  String? tableId;
  String orderType = 'Dine-In';
  String aggregator = 'Direct';
  bool complimentary = false;
  bool busy = false;
  int offlineCount = 0;
  bool syncingOffline = false;
  String selectedCategory = 'all';
  bool vegOnly = false;

  @override
  void initState() {
    super.initState();
    _syncInitialTable(widget.initialTableId);
    _refreshOfflineCount();
  }

  Future<void> _refreshOfflineCount() async {
    final pending = await OfflinePosQueue.getPending();
    if (mounted) setState(() => offlineCount = pending.length);
  }

  Future<void> _syncOfflineQueue() async {
    if (syncingOffline) return;
    setState(() => syncingOffline = true);
    try {
      final synced = await OfflinePosQueue.syncAll();
      await _refreshOfflineCount();
      if (synced > 0) widget.reload();
      if (mounted) {
        _message(
          synced > 0
              ? 'Synced $synced offline order(s) to cloud!'
              : 'Still offline or unable to sync right now.',
        );
      }
    } finally {
      if (mounted) setState(() => syncingOffline = false);
    }
  }

  @override
  void didUpdateWidget(covariant AdminPosPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialTableId != null &&
        widget.initialTableId != oldWidget.initialTableId) {
      _syncInitialTable(widget.initialTableId);
    }
  }

  void _syncInitialTable(String? id) {
    if (id == null || id.isEmpty) return;
    if (id == '__delivery__') {
      tableId = null;
      orderType = 'Delivery';
      return;
    }
    if (id == '__pickup__') {
      tableId = null;
      orderType = 'Takeaway';
      return;
    }
    final exists = widget.tables.any((t) => '${t['_id']}' == id);
    if (!exists) return;
    tableId = id;
    orderType = 'Dine-In';
    final running = _runningOrdersForTable(id);
    if (running.isNotEmpty) {
      final first = running.first;
      if (customerName.text.trim().isEmpty &&
          '${first['customerName'] ?? ''}'.trim().isNotEmpty) {
        customerName.text = '${first['customerName']}'.trim();
      }
      if (customerPhone.text.trim().isEmpty &&
          '${first['customerPhone'] ?? ''}'.trim().isNotEmpty) {
        customerPhone.text = '${first['customerPhone']}'.trim();
      }
    }
  }

  List<Map<String, dynamic>> _runningOrdersForTable(String? id) {
    if (id == null || id.isEmpty) return const [];
    return widget.orders.where((o) {
      if (o['paymentStatus'] == 'Paid' || o['status'] == 'Cancelled') {
        return false;
      }
      final tid = o['tableId'] is Map
          ? '${o['tableId']['_id'] ?? ''}'
          : '${o['tableId'] ?? ''}';
      return tid == id;
    }).toList();
  }

  void _holdCurrentCart() {
    if (cart.isEmpty) return;
    setState(() {
      heldOrders.add({
        'label': customerName.text.trim().isNotEmpty
            ? customerName.text.trim()
            : 'Held #${heldOrders.length + 1}',
        'tableId': tableId,
        'customerName': customerName.text.trim(),
        'customerPhone': customerPhone.text.trim(),
        'discount': discount.text.trim(),
        'items': Map<String, _PosLine>.from(cart),
        'total': total,
      });
      cart.clear();
      customerName.clear();
      customerPhone.clear();
      discount.text = '0';
    });
    _message('Order put on Hold. You can recall it anytime.');
  }

  void _recallHeldOrder(int index) {
    final held = heldOrders[index];
    setState(() {
      cart
        ..clear()
        ..addAll(Map<String, _PosLine>.from(held['items'] as Map));
      tableId = held['tableId'] as String?;
      customerName.text = '${held['customerName'] ?? ''}';
      customerPhone.text = '${held['customerPhone'] ?? ''}';
      discount.text = '${held['discount'] ?? '0'}';
      heldOrders.removeAt(index);
    });
    _message('Held order restored to cart.');
  }

  String _escapeHtml(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  Future<void> _printOrderReceipt(String orderId, {bool isKot = false}) async {
    if (orderId.isEmpty) return;
    try {
      final paperWidth =
          (LocalStorage.getPrinterConfig()['paperWidth'] as num?)?.toInt() ?? 80;
      final data = isKot
          ? await RestaurantApi.getKotReceipt(orderId, width: paperWidth)
          : await RestaurantApi.getBillReceipt(orderId, width: paperWidth);
      final rawText = '${data['rawText'] ?? ''}';
      if (rawText.trim().isEmpty) {
        _message('Receipt data is empty.');
        return;
      }
      if (kIsWeb) {
        final qrImgUrl = '${data['upiQrImageUrl'] ?? ''}'.trim();
        final upiStr = '${data['upiString'] ?? ''}'.trim();
        final qrSrc = qrImgUrl.isNotEmpty
            ? qrImgUrl
            : (upiStr.isNotEmpty
                ? 'https://api.qrserver.com/v1/create-qr-code/?size=160x160&data=${Uri.encodeComponent(upiStr)}'
                : '');
        final qrBlock = (!isKot && qrSrc.isNotEmpty)
            ? '<div class="center" style="margin-top:8px;"><img src="$qrSrc" style="width:130px;height:130px;object-fit:contain;" /><div class="muted" style="margin-top:4px;">Scan to Pay via UPI / PhonePe</div></div>'
            : '';
        final html =
            '<div class="receipt"><pre style="margin:0;font-size:11px;line-height:1.35;white-space:pre-wrap;font-family:monospace;">${_escapeHtml(rawText)}</pre>$qrBlock</div>';
        await printReceiptHtml(
          html,
          title: isKot ? 'KOT Slip' : 'Thermal Bill',
        );
      } else {
        final btRes = await BluetoothPrintService.printRawSlip(
          rawText: rawText,
          upiString: isKot ? null : '${data['upiString'] ?? ''}'.trim(),
          title: isKot ? 'KOT SLIP' : null,
          paperWidthMm: paperWidth,
        );
        if (btRes.ok) {
          _message(
            isKot
                ? 'KOT printed on Bluetooth printer!'
                : 'Bill printed on Bluetooth printer!',
          );
          return;
        }
        if (!mounted) return;
        _message(btRes.message);
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(isKot ? 'KOT Thermal Slip' : 'Customer Bill Receipt'),
            content: SingleChildScrollView(
              child: SelectableText(
                rawText,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
              ),
            ),
            actions: [
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: rawText));
                  Navigator.pop(ctx);
                  _message('Receipt copied for Bluetooth thermal printer.');
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy Text'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Future<void> _sendWhatsAppBill(String orderId) async {
    if (orderId.isEmpty) return;
    try {
      final data = await RestaurantApi.getWhatsAppBill(orderId);
      final urlStr = '${data['shareUrl'] ?? ''}';
      if (urlStr.isEmpty) {
        _message('Could not generate WhatsApp bill link.');
        return;
      }
      final uri = Uri.parse(urlStr);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await Clipboard.setData(ClipboardData(text: '${data['message'] ?? urlStr}'));
        _message('WhatsApp bill copied to clipboard.');
      }
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Future<void> _settleRunningTableBill(
    List<Map<String, dynamic>> running,
    double runningTotal,
  ) async {
    if (running.isEmpty || busy) return;
    String method = 'Cash';
    final cashSplitCtrl = TextEditingController();
    final cashTenderCtrl = TextEditingController(
      text: runningTotal.toStringAsFixed(0),
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (_, setDlg) {
          final tendered = double.tryParse(cashTenderCtrl.text) ?? 0;
          final changeReturn = (tendered - runningTotal).clamp(
            0,
            double.infinity,
          );
          return AlertDialog(
            title: Text(
              'Settle Table Bill · ₹${runningTotal.toStringAsFixed(0)}',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${running.length} active order(s) will be marked Paid and the table will be freed.',
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ['Cash', 'UPI', 'Card', 'Split'].map((m) {
                      final sel = method == m;
                      return ChoiceChip(
                        label: Text(m == 'Split' ? 'Split (Cash+UPI)' : m),
                        selected: sel,
                        selectedColor: const Color(0xFFD92D20),
                        labelStyle: TextStyle(
                          color: sel ? Colors.white : const Color(0xFF1F2937),
                          fontWeight: FontWeight.w700,
                        ),
                        onSelected: (_) => setDlg(() => method = m),
                      );
                    }).toList(),
                  ),
                  if (method == 'Cash') ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: cashTenderCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setDlg(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Cash Given by Customer (₹)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        runningTotal.ceil(),
                        100,
                        200,
                        500,
                        2000,
                      ].toSet().map((amt) {
                        return ActionChip(
                          label: Text(
                            amt == runningTotal.ceil() ? 'Exact' : '₹$amt',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          onPressed: () {
                            cashTenderCtrl.text = '$amt';
                            setDlg(() {});
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Row(
                        children: [
                          const Text(
                            'Change Return:',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF065F46),
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '₹${changeReturn.toStringAsFixed(0)}',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF047857),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (method == 'Split') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: cashSplitCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: 'Cash Received (₹)',
                        helperText:
                            'Remaining ₹${(runningTotal - (double.tryParse(cashSplitCtrl.text) ?? 0)).clamp(0, runningTotal).toStringAsFixed(0)} via UPI',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD92D20),
                ),
                onPressed: () => Navigator.pop(dialogCtx, true),
                child: const Text('Confirm Paid'),
              ),
            ],
          );
        },
      ),
    );
    final cashSplitAmt = double.tryParse(cashSplitCtrl.text) ?? 0;
    cashSplitCtrl.dispose();
    cashTenderCtrl.dispose();
    if (confirmed != true) return;
    setState(() => busy = true);
    try {
      String? lastOrderId;
      double remainingCash = cashSplitAmt.clamp(0, runningTotal);
      for (final o in running) {
        final oid = '${o['_id'] ?? ''}';
        if (oid.isEmpty) continue;
        lastOrderId = oid;
        final oTotal = (o['total'] as num? ?? 0).toDouble();
        Map<String, dynamic> paymentPayload;
        if (method == 'Split') {
          if (remainingCash >= oTotal - 0.005) {
            paymentPayload = {'paymentMethod': 'Cash'};
            remainingCash = (remainingCash - oTotal).clamp(0, runningTotal);
          } else if (remainingCash <= 0.005) {
            paymentPayload = {'paymentMethod': 'UPI'};
          } else {
            final cashPart = double.parse(remainingCash.toStringAsFixed(2));
            final upiPart = double.parse((oTotal - cashPart).toStringAsFixed(2));
            paymentPayload = {
              'paymentMethod': 'Split',
              'splitPayments': [
                {'paymentMethod': 'Cash', 'amount': cashPart},
                {'paymentMethod': 'UPI', 'amount': upiPart},
              ],
            };
            remainingCash = 0;
          }
        } else {
          paymentPayload = {'paymentMethod': method};
        }
        await RestaurantApi.createBill(oid, paymentPayload);
      }
      if (tableId != null && tableId!.isNotEmpty) {
        await RestaurantApi.updateTableStatus(tableId!, 'Available');
      }
      widget.reload();
      if (!mounted) return;
      _message('Table bill settled ($method) & table is now Available.');
      if (lastOrderId != null) {
        await _showReceipt(
          running.last,
          {'total': runningTotal},
          {'paymentMethod': method},
        );
      }
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    search.dispose();
    discount.dispose();
    customerName.dispose();
    customerPhone.dispose();
    aggregatorOrderId.dispose();
    super.dispose();
  }

  String get _activePricingArea {
    if (orderType == 'Delivery') return 'Delivery';
    if (orderType == 'Dine-In' && tableId != null && tableId!.isNotEmpty) {
      for (final t in widget.tables) {
        if ('${t['_id']}' == tableId) {
          return '${t['section'] ?? ''}'.trim();
        }
      }
    }
    return '';
  }

  double _effectiveBasePrice(Map<String, dynamic> item) {
    final area = _activePricingArea.toLowerCase();
    if (area.isNotEmpty) {
      final areaPrices = (item['areaPrices'] as List? ?? const []).whereType<Map>();
      for (final ap in areaPrices) {
        if ('${ap['area'] ?? ''}'.trim().toLowerCase() == area) {
          final p = (ap['price'] as num?)?.toDouble();
          if (p != null && p >= 0) return p;
        }
      }
    }
    return (item['basePrice'] as num? ?? 0).toDouble();
  }

  void _repriceCartForActiveArea() {
    for (final entry in cart.entries.toList()) {
      final line = entry.value;
      if (line.variant.isNotEmpty) continue;
      final modifiers = (line.item['modifiers'] as List? ?? const []).whereType<Map>();
      final addOnSum = modifiers
          .where((m) => line.addOns.contains('${m['name']}'))
          .fold<double>(0, (s, m) => s + (m['price'] as num? ?? 0).toDouble());
      cart[entry.key] = _PosLine(
        item: line.item,
        variant: line.variant,
        addOns: line.addOns,
        quantity: line.quantity,
        unitPrice: _effectiveBasePrice(line.item) + addOnSum,
      );
    }
  }

  Future<void> _addOpenItemDialog() async {
    final nameCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add Open / Custom Item'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Item Name * (e.g. Mineral Water / Packing)',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: priceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Price (₹) *'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Qty'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFD92D20),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add to Bill'),
          ),
        ],
      ),
    );
    final customName = nameCtrl.text.trim();
    final customPrice = double.tryParse(priceCtrl.text.trim()) ?? -1;
    final customQty = int.tryParse(qtyCtrl.text.trim()) ?? 1;
    nameCtrl.dispose();
    priceCtrl.dispose();
    qtyCtrl.dispose();
    if (ok != true || customName.length < 2 || customPrice < 0 || customQty < 1) {
      return;
    }
    final key = 'open_${DateTime.now().millisecondsSinceEpoch}';
    setState(() {
      cart[key] = _PosLine(
        item: {
          '_id': key,
          'name': customName,
          'basePrice': customPrice,
          'taxRate': 5,
          'discount': 0,
          'isOpenItem': true,
        },
        variant: 'Open Item',
        addOns: const [],
        quantity: customQty,
        unitPrice: customPrice,
      );
    });
  }

  void _quickAdd(Map<String, dynamic> item) {
    HapticFeedback.lightImpact();
    final key = '${item['_id']}::';
    final existing = cart[key];
    final price = _effectiveBasePrice(item);
    if (existing != null) {
      setState(() => cart[key] = existing.copyWith(existing.quantity + 1));
    } else {
      setState(() {
        cart[key] = _PosLine(
          item: item,
          variant: '',
          addOns: const [],
          quantity: 1,
          unitPrice: price,
        );
      });
    }
  }

  double get subtotal =>
      cart.values.fold(0, (sum, line) => sum + line.unitPrice * line.quantity);
  double get itemDiscount => cart.values.fold(
    0,
    (sum, line) =>
        sum +
        (line.unitPrice *
            line.quantity *
            (line.item['discount'] as num? ?? 0).toDouble() /
            100),
  );
  double get tax => cart.values.fold(
    0,
    (sum, line) =>
        sum +
        ((line.unitPrice * line.quantity -
                (line.unitPrice *
                    line.quantity *
                    (line.item['discount'] as num? ?? 0).toDouble() /
                    100)) *
            (line.item['taxRate'] as num? ?? 0).toDouble() /
            100),
  );
  double get manualDiscount => double.tryParse(discount.text) ?? 0;
  double get total => complimentary
      ? 0
      : (subtotal + tax - itemDiscount - manualDiscount).clamp(
          0,
          double.infinity,
        );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1050;
    final checkout = _checkout();
    if (wide) {
      return _petpoojaDesktopPos(checkout);
    }
    final menu = _menu();
    return Stack(
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: cart.isNotEmpty ? 88 : 0),
                child: Column(
                  children: [
                    menu,
                    const SizedBox(height: 16),
                    checkout,
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: busy ? null : _addOpenItemDialog,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF1F2937),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.add_box_outlined, size: 16),
                label: const Text('Open Item'),
              ),
              if (cart.isNotEmpty)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: _floatingCartBar(context, checkout),
                ),
            ],
          );
  }

  void _openMobileCheckout(BuildContext context, Widget checkoutWidget) {
    HapticFeedback.selectionClick();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: 0.85,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (_, scrollController) => Container(
          decoration: const BoxDecoration(
            color: HospitalityColors.canvas,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollController,
                  padding: const EdgeInsets.all(16),
                  child: checkoutWidget,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _floatingCartBar(BuildContext context, Widget checkoutWidget) {
    final count = cart.values.fold(0, (sum, line) => sum + line.quantity);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openMobileCheckout(context, checkoutWidget),
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
            border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: HospitalityColors.saffron,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Rs ${total.toStringAsFixed(0)}',
                      style: const TextStyle(
                        color: Color(0xFFFCD34D),
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      tableId != null ? 'Table selected' : 'Tap to select table & punch KOT',
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: HospitalityColors.saffron,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                onPressed: () => _openMobileCheckout(context, checkoutWidget),
                icon: const Icon(Icons.receipt_long_rounded, size: 18),
                label: const Text('Review', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _petpoojaDesktopPos(Widget checkout) {
    final query = search.text.trim().toLowerCase();
    final categories = <String>[];
    final seenCats = <String>{};
    for (final item in widget.menu) {
      if (item['categoryId'] is Map && item['categoryId']['name'] != null) {
        final name = item['categoryId']['name'].toString();
        if (seenCats.add(name)) categories.add(name);
      }
    }
    final availableItems = widget.menu.where((item) {
      if (item['isAvailable'] == false) return false;
      if (vegOnly && item['isVeg'] == false) return false;
      if (selectedCategory != 'all') {
        final catName = item['categoryId'] is Map
            ? item['categoryId']['name']?.toString()
            : null;
        if (catName != selectedCategory) return false;
      }
      if (query.isEmpty) return true;
      final nameStr = '${item['name'] ?? ''}'.toLowerCase();
      final initials = nameStr
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .map((w) => w[0])
          .join();
      return initials.startsWith(query) ||
          [
            item['name'],
            item['nameHi'],
            item['categoryId'] is Map ? item['categoryId']['name'] : '',
          ].join(' ').toLowerCase().contains(query);
    }).toList();

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () {
          if (!busy && cart.isNotEmpty) _submit(false);
        },
        const SingleActivator(LogicalKeyboardKey.f4): () {
          if (!busy && cart.isNotEmpty) _submit(true, autoPrintBill: true);
        },
        const SingleActivator(LogicalKeyboardKey.f8): () {
          if (!busy && cart.isNotEmpty) _holdCurrentCart();
        },
      },
      child: Focus(
        autofocus: false,
        child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Pane 1: Petpooja Vertical Category Rail
        Container(
          width: 184,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: const BoxDecoration(
                  color: Color(0xFF1F2937),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(11)),
                ),
                child: Text(
                  'CATEGORIES',
                  style: GoogleFonts.dmSans(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              _petpoojaCatTile('All Items', 'all'),
              const Divider(height: 1, color: Color(0xFFF3F4F6)),
              for (final cat in categories) ...[
                _petpoojaCatTile(cat, cat),
                const Divider(height: 1, color: Color(0xFFF3F4F6)),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        // Pane 2: Fast Search + Compact Color-Coded Dish Tile Grid
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 19,
                          ),
                          hintText: 'Search dish by name or short code...',
                          isDense: true,
                          filled: true,
                          fillColor: const Color(0xFFF9FAFB),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(9),
                            borderSide: const BorderSide(
                              color: Color(0xFFE5E7EB),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(9),
                            borderSide: const BorderSide(
                              color: Color(0xFFE5E7EB),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilterChip(
                      avatar: const Icon(
                        Icons.eco_rounded,
                        color: Color(0xFF16A34A),
                        size: 16,
                      ),
                      label: const Text('Pure Veg'),
                      selected: vegOnly,
                      selectedColor: const Color(0xFFDCFCE7),
                      onSelected: (val) => setState(() => vegOnly = val),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (availableItems.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 48),
                    child: Center(
                      child: Text(
                        query.isEmpty
                            ? 'No available dishes in this category'
                            : 'No matching dishes found',
                        style: GoogleFonts.dmSans(
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (_, box) {
                      final cols = box.maxWidth >= 720
                          ? 4
                          : box.maxWidth >= 500
                          ? 3
                          : 2;
                      const gap = 10.0;
                      final tileW = (box.maxWidth - gap * (cols - 1)) / cols;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: availableItems
                            .map(
                              (item) => SizedBox(
                                width: tileW,
                                child: _petpoojaDishTile(item),
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Pane 3: Live Bill / KOT Terminal
        SizedBox(width: 400, child: checkout),
      ],
    ),
    ),
    );
  }

  Widget _petpoojaCatTile(String label, String key) {
    final active = selectedCategory == key;
    return InkWell(
      onTap: () => setState(() => selectedCategory = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFFEF2F2) : Colors.transparent,
          border: Border(
            left: BorderSide(
              color: active ? const Color(0xFFD92D20) : Colors.transparent,
              width: 3.5,
            ),
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.dmSans(
            fontSize: 13,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active ? const Color(0xFFD92D20) : const Color(0xFF374151),
          ),
        ),
      ),
    );
  }

  Widget _petpoojaDishTile(Map<String, dynamic> item) {
    final isVeg = item['isVeg'] != false;
    final stripColor = isVeg
        ? const Color(0xFF16A34A)
        : const Color(0xFFDC2626);
    final price = (item['basePrice'] as num? ?? 0).toDouble();
    final inCart = cart.entries
        .where((e) => '${e.value.item['_id']}' == '${item['_id']}')
        .fold(0, (sum, e) => sum + e.value.quantity);

    return Material(
      color: inCart > 0 ? const Color(0xFFFEF2F2) : const Color(0xFFFAFAFA),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _quickAdd(item),
        onLongPress: () => _configure(item),
        child: Container(
          height: 86,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: inCart > 0
                  ? const Color(0xFFD92D20)
                  : const Color(0xFFE5E7EB),
              width: inCart > 0 ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(width: 5, height: double.infinity, color: stripColor),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${item['name'] ?? 'Dish'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.dmSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF111827),
                          height: 1.2,
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            '₹${price.toStringAsFixed(0)}',
                            style: GoogleFonts.dmSans(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF1F2937),
                            ),
                          ),
                          const Spacer(),
                          if (inCart > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD92D20),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$inCart',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            )
                          else
                            const Icon(
                              Icons.add_circle_outline_rounded,
                              size: 18,
                              color: Color(0xFF9CA3AF),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menu() {
    final query = search.text.trim().toLowerCase();
    final categories = <String>{};
    for (final item in widget.menu) {
      if (item['categoryId'] is Map && item['categoryId']['name'] != null) {
        categories.add(item['categoryId']['name'].toString());
      }
    }
    final availableItems = widget.menu.where((item) {
      if (item['isAvailable'] == false) return false;
      if (vegOnly && item['isVeg'] == false) return false;
      if (selectedCategory != 'all') {
        final catName = item['categoryId'] is Map ? item['categoryId']['name']?.toString() : null;
        if (catName != selectedCategory) return false;
      }
      if (query.isEmpty) return true;
      return [
        item['name'],
        item['nameHi'],
        item['categoryId'] is Map ? item['categoryId']['name'] : '',
      ].join(' ').toLowerCase().contains(query);
    }).toList();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: HospitalityColors.softSaffron,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.point_of_sale_rounded,
                  color: HospitalityColors.saffron,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Choose items',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      availableItems.length.toString() + ' available dishes',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          TextField(
            controller: search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Search menu items',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                FilterChip(
                  label: const Text('All Dishes'),
                  selected: selectedCategory == 'all',
                  selectedColor: HospitalityColors.softSaffron,
                  checkmarkColor: HospitalityColors.saffronDark,
                  onSelected: (_) => setState(() => selectedCategory = 'all'),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: const Icon(Icons.eco_rounded, color: Color(0xFF16A34A), size: 16),
                  label: const Text('Pure Veg'),
                  selected: vegOnly,
                  selectedColor: const Color(0xFFDCFCE7),
                  onSelected: (val) => setState(() => vegOnly = val),
                ),
                for (final cat in categories) ...[
                  const SizedBox(width: 8),
                  FilterChip(
                    label: Text(cat),
                    selected: selectedCategory == cat,
                    selectedColor: HospitalityColors.softSaffron,
                    checkmarkColor: HospitalityColors.saffronDark,
                    onSelected: (_) => setState(() => selectedCategory = cat),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (availableItems.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 34),
              child: Center(
                child: Text(
                  query.isEmpty
                      ? 'No available menu items'
                      : 'No matching dishes',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 760 ? 2 : 1;
                final gap = 10.0;
                final width =
                    (constraints.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: availableItems
                      .map(
                        (item) =>
                            SizedBox(width: width, child: _posMenuCard(item)),
                      )
                      .toList(),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _posMenuCard(Map<String, dynamic> item) {
    final image = RestaurantApi.mediaUrl(item['imageUrl'] ?? item['image']);
    final category = item['categoryId'] is Map
        ? (item['categoryId']['name'] ?? 'Menu').toString()
        : 'Menu';
    final inCart = cart.entries
        .where((e) => '${e.value.item['_id']}' == '${item['_id']}')
        .fold(0, (sum, e) => sum + e.value.quantity);

    return Material(
      color: inCart > 0
          ? HospitalityColors.softSaffron.withValues(alpha: 0.35)
          : HospitalityColors.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(HospitalityRadius.small),
        side: BorderSide(
          color: inCart > 0 ? HospitalityColors.saffron : HospitalityColors.outline,
          width: inCart > 0 ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          final hasVariants = (item['variants'] as List? ?? const []).isNotEmpty;
          final hasModifiers = (item['modifiers'] as List? ?? const []).isNotEmpty;
          if (hasVariants || hasModifiers) {
            _configure(item);
          } else {
            _quickAdd(item);
          }
        },
        child: SizedBox(
          height: 88,
          child: Row(
            children: [
              SizedBox(
                width: 78,
                height: 88,
                child: image.isEmpty
                    ? ColoredBox(
                        color: HospitalityColors.softSaffron,
                        child: Icon(
                          item['isVeg'] == false
                              ? Icons.set_meal_rounded
                              : Icons.eco_rounded,
                          color: HospitalityColors.saffron,
                        ),
                      )
                    : Image.network(
                        image,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const ColoredBox(
                          color: HospitalityColors.softSaffron,
                          child: Icon(
                            Icons.restaurant_rounded,
                            color: HospitalityColors.saffron,
                          ),
                        ),
                      ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (item['name'] ?? 'Menu item').toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const Spacer(),
                      Text(
                        'Rs ' + (item['basePrice'] ?? 0).toString(),
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: HospitalityColors.saffronDark,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 9),
                child: inCart > 0
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: HospitalityColors.saffron,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$inCart',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      )
                    : const Icon(
                        Icons.add_circle_rounded,
                        color: HospitalityColors.saffron,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _checkout() {
    final running = _runningOrdersForTable(tableId);
    final runningTotal = running.fold<double>(
      0,
      (sum, o) => sum + ((o['total'] as num?)?.toDouble() ?? 0),
    );
    final isWaiter = (LocalStorage.getRole() ?? '') == 'Waiter';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Current order',
                  style: GoogleFonts.dmSans(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: const Color(0xFF111827),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: busy ? null : _addOpenItemDialog,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF1F2937),
                  visualDensity: VisualDensity.compact,
                ),
                icon: const Icon(Icons.add_box_outlined, size: 16),
                label: const Text('Open Item'),
              ),
              if (cart.isNotEmpty)
                TextButton.icon(
                  onPressed: busy ? null : _holdCurrentCart,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFD97706),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.pause_circle_outline_rounded, size: 16),
                  label: const Text('Hold'),
                ),
              if (widget.onBackToTables != null)
                TextButton.icon(
                  onPressed: widget.onBackToTables,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFD92D20),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.table_restaurant_rounded, size: 16),
                  label: const Text('Tables'),
                ),
            ],
          ),
          if (offlineCount > 0) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: const Color(0xFFFCD34D)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.cloud_off_rounded,
                    size: 16,
                    color: Color(0xFFB45309),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$offlineCount Offline Order(s) Pending Sync',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF92400E),
                      ),
                    ),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD97706),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                    ),
                    onPressed: syncingOffline ? null : _syncOfflineQueue,
                    child: Text(
                      syncingOffline ? 'Syncing...' : 'Sync Now',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (heldOrders.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: heldOrders.indexed.map((entry) {
                final idx = entry.$1;
                final h = entry.$2;
                return ActionChip(
                  avatar: const Icon(
                    Icons.history_rounded,
                    size: 15,
                    color: Color(0xFFD97706),
                  ),
                  backgroundColor: const Color(0xFFFFFBEB),
                  side: const BorderSide(color: Color(0xFFFDE68A)),
                  label: Text(
                    '${h['label']} · ₹${(h['total'] as num).toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF92400E),
                    ),
                  ),
                  onPressed: () => _recallHeldOrder(idx),
                );
              }).toList(),
            ),
          ],
          if (running.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.receipt_long_rounded,
                        size: 16,
                        color: Color(0xFFD92D20),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Running Table Bill (${running.length} KOT)',
                          style: GoogleFonts.dmSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF991B1B),
                          ),
                        ),
                      ),
                      Text(
                        '₹${runningTotal.toStringAsFixed(0)}',
                        style: GoogleFonts.dmSans(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: const Color(0xFFD92D20),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final o in running.take(2))
                    Text(
                      (o['items'] as List? ?? const [])
                          .map(
                            (it) =>
                                '${it is Map && it['menuItem'] is Map ? it['menuItem']['name'] : 'Item'} ×${it is Map ? it['quantity'] ?? 1 : 1}',
                          )
                          .join(', '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF7F1D1D),
                      ),
                    ),
                  if (!isWaiter) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFD92D20),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        onPressed: busy
                            ? null
                            : () => _settleRunningTableBill(
                                running,
                                runningTotal,
                              ),
                        icon: const Icon(Icons.payments_rounded, size: 16),
                        label: Text(
                          'Settle ₹${runningTotal.toStringAsFixed(0)} & Free Table',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        const SizedBox(height: 12),
        // Petpooja Order-Type Top Tabs: Dine In | Delivery | Pick Up
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(8),
          ),
          padding: const EdgeInsets.all(3),
          child: Row(
            children: [
              for (final entry in const [
                ('Dine-In', 'Dine In', Icons.table_restaurant_rounded),
                ('Delivery', 'Delivery', Icons.delivery_dining_rounded),
                ('Takeaway', 'Pick Up', Icons.shopping_bag_outlined),
              ])
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => setState(() {
                      orderType = entry.$1;
                      if (orderType != 'Dine-In') tableId = null;
                      _repriceCartForActiveArea();
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      decoration: BoxDecoration(
                        color: orderType == entry.$1
                            ? const Color(0xFFD92D20)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            entry.$3,
                            size: 14,
                            color: orderType == entry.$1
                                ? Colors.white
                                : const Color(0xFF4B5563),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            entry.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: orderType == entry.$1
                                  ? Colors.white
                                  : const Color(0xFF374151),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (orderType == 'Delivery') ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: ['Direct', 'Zomato', 'Swiggy'].map((src) {
              final sel = aggregator == src;
              final activeColor = src == 'Zomato'
                  ? const Color(0xFFE23744)
                  : src == 'Swiggy'
                  ? const Color(0xFFFC8019)
                  : const Color(0xFF1F2937);
              return ChoiceChip(
                label: Text(src),
                selected: sel,
                selectedColor: activeColor,
                labelStyle: TextStyle(
                  color: sel ? Colors.white : const Color(0xFF374151),
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
                onSelected: (_) => setState(() => aggregator = src),
              );
            }).toList(),
          ),
          if (aggregator != 'Direct') ...[
            const SizedBox(height: 8),
            TextField(
              controller: aggregatorOrderId,
              decoration: InputDecoration(
                labelText: '$aggregator Order ID (optional)',
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ],
        if (orderType == 'Dine-In') ...[
          const SizedBox(height: 10),
          HeadlessSelectField<String?>(
            label: 'Select Table',
            prefixIcon: Icons.table_restaurant_rounded,
            value: tableId,
            items: [
              const HeadlessSelectItem(
                value: null,
                label: 'No Table (Quick Counter)',
                subtitle: 'Counter order without table seating',
                icon: Icons.takeout_dining_rounded,
              ),
              ...widget.tables
                  .where((table) => table['status'] != 'Cleaning')
                  .map(
                    (table) => HeadlessSelectItem(
                      value: '${table['_id']}',
                      label:
                          '${table['name'] ?? 'Table'} (${table['status'] ?? 'Available'})',
                      subtitle: 'Capacity: ${table['capacity'] ?? 4} Seats',
                      icon: Icons.table_restaurant_rounded,
                      iconColor: table['status'] == 'Occupied'
                          ? const Color(0xFFEA580C)
                          : const Color(0xFF16A34A),
                    ),
                  ),
            ],
            onChanged: (value) => setState(() {
              tableId = value;
              _repriceCartForActiveArea();
            }),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: customerName,
                decoration: const InputDecoration(
                  labelText: 'Guest Name',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: customerPhone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Petpooja High-Density Cart Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(7),
          ),
          child: const Row(
            children: [
              Expanded(
                child: Text(
                  'ITEM',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF4B5563),
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              SizedBox(
                width: 82,
                child: Text(
                  'QTY',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF4B5563),
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              SizedBox(
                width: 62,
                child: Text(
                  'PRICE',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF4B5563),
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (cart.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 22),
            child: Text(
              'Tap dishes on the left to build bill.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: Color(0xFF9CA3AF)),
            ),
          )
        else
          ...cart.entries.map((entry) => _cartLine(entry.key, entry.value)),
        const Divider(height: 18),
        Row(
          children: [
            SizedBox(
              width: 130,
              child: TextField(
                controller: discount,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Discount (₹)',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Sub ₹${subtotal.toStringAsFixed(0)} · GST ₹${tax.toStringAsFixed(0)}',
                    style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Total ₹${total.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF111827),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if ((LocalStorage.getRole() ?? '') == 'Waiter')
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: busy || cart.isEmpty ? null : () => _submit(false),
              icon: const Icon(Icons.soup_kitchen_rounded, size: 18),
              label: busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: HospitalityColors.surface,
                      ),
                    )
                  : const Text('Send Order to Kitchen (KOT)'),
            ),
          )
        else ...[
          Row(
            children: [
              Checkbox(
                value: complimentary,
                visualDensity: VisualDensity.compact,
                activeColor: const Color(0xFFD92D20),
                onChanged: (v) => setState(() => complimentary = v ?? false),
              ),
              const Text(
                'Complimentary (₹0)',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              const Text(
                'F2: KOT · F4: Print · F8: Hold',
                style: TextStyle(fontSize: 10.5, color: Color(0xFF6B7280)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Petpooja Row 1 (Red): Save | Save & Print | Save & eBill
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD92D20),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  onPressed: busy || cart.isEmpty
                      ? null
                      : () => _submit(true),
                  child: const Text(
                    'Save',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFB42318),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  onPressed: busy || cart.isEmpty
                      ? null
                      : () => _submit(true, autoPrintBill: true),
                  child: const Text(
                    'Save & Print',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  onPressed: busy || cart.isEmpty
                      ? null
                      : () => _submit(true, autoWhatsApp: true),
                  child: const Text(
                    'Save & eBill',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Petpooja Row 2 (Dark Charcoal): KOT | KOT & Print | Hold
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1F2937),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  onPressed: busy || cart.isEmpty
                      ? null
                      : () => _submit(false),
                  child: const Text(
                    'KOT',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF374151),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  onPressed: busy || cart.isEmpty
                      ? null
                      : () => _submit(false, autoPrintKot: true),
                  child: const Text(
                    'KOT & Print',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF1F2937),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7),
                    ),
                  ),
                  onPressed: busy || cart.isEmpty ? null : _holdCurrentCart,
                  child: const Text(
                    'Hold',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
  }
  Widget _cartLine(String key, _PosLine line) {
    final extras = [if (line.variant.isNotEmpty) line.variant, ...line.addOns].join(', ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0xFFF3F4F6))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.item['name'].toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF111827),
                  ),
                ),
                if (extras.isNotEmpty)
                  Text(
                    extras,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: Color(0xFF6B7280),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF9FAFB),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFE5E7EB)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => _quantity(key, -1),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    child: Icon(Icons.remove, size: 13),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Text(
                    '${line.quantity}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => _quantity(key, 1),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    child: Icon(Icons.add, size: 13),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            width: 62,
            child: Text(
              '₹${(line.unitPrice * line.quantity).toStringAsFixed(0)}',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF111827),
              ),
            ),
          ),
        ],
      ),
    );
  }
  Widget _amount(String label, double value, {bool bold = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
          ),
        ),
        Text(
          '${value < 0 ? '- ' : ''}Rs ${value.abs().toStringAsFixed(2)}',
          style: TextStyle(fontWeight: bold ? FontWeight.w700 : null),
        ),
      ],
    ),
  );
  BoxDecoration _box() => BoxDecoration(
    color: HospitalityColors.surface,
    borderRadius: BorderRadius.circular(HospitalityRadius.medium),
    border: Border.all(color: HospitalityColors.outline),
  );

  Future<void> _configure(Map<String, dynamic> item) async {
    final variants = (item['variants'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final modifiers = (item['modifiers'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    String variant = '';
    final selected = <String>{};
    int quantity = 1;
    final add = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialog) => AlertDialog(
          title: Text('${item['name']}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (variants.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: variant.isEmpty ? null : variant,
                    decoration: const InputDecoration(labelText: 'Variant'),
                    items: variants
                        .map(
                          (v) => DropdownMenuItem(
                            value: '${v['name']}',
                            child: Text(
                              (v['name'] ?? '').toString() +
                                  ' - Rs ' +
                                  (v['price'] ?? 0).toString(),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (value) =>
                        setDialog(() => variant = value ?? ''),
                  ),
                if (modifiers.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Add-ons',
                      style: GoogleFonts.dmSans(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Wrap(
                    children: modifiers.map((m) {
                      final name = '${m['name']}';
                      return FilterChip(
                        label: Text('$name +Rs ${m['price'] ?? 0}'),
                        selected: selected.contains(name),
                        onSelected: (on) => setDialog(
                          () => on ? selected.add(name) : selected.remove(name),
                        ),
                      );
                    }).toList(),
                  ),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: quantity > 1
                          ? () => setDialog(() => quantity--)
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('$quantity'),
                    IconButton(
                      onPressed: () => setDialog(() => quantity++),
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    if (add != true) return;
    final variantData = variants
        .cast<Map>()
        .where((v) => '${v['name']}' == variant)
        .firstOrNull;
    final addOnPrice = modifiers
        .where((m) => selected.contains('${m['name']}'))
        .fold<double>(
          0,
          (sum, m) => sum + (m['price'] as num? ?? 0).toDouble(),
        );
    final unit =
        (variantData?['price'] as num? ?? item['basePrice'] as num? ?? 0)
            .toDouble() +
        addOnPrice;
    final key =
        '${item['_id']}|$variant|${(selected.toList()..sort()).join('+')}';
    setState(
      () => cart[key] = _PosLine(
        item: item,
        quantity: (cart[key]?.quantity ?? 0) + quantity,
        variant: variant,
        addOns: selected.toList(),
        unitPrice: unit,
      ),
    );
  }

  void _quantity(String key, int delta) {
    final line = cart[key]!;
    setState(() {
      final next = line.quantity + delta;
      if (next <= 0)
        cart.remove(key);
      else
        cart[key] = line.copyWith(next);
    });
  }

  Future<void> _submit(
    bool pay, {
    bool autoPrintBill = false,
    bool autoPrintKot = false,
    bool autoWhatsApp = false,
  }) async {
    if (widget.branchId == null) return;
    Map<String, dynamic>? payment;
    if (pay && !complimentary) {
      payment = await _paymentDialog();
      if (payment == null) return;
    }
    final orderPayload = {
      'branchId': widget.branchId,
      'clientOrderId':
          'POS-${DateTime.now().microsecondsSinceEpoch}-${cart.length}',
      'tableId': orderType == 'Dine-In' ? tableId : null,
      'orderType': orderType,
      'aggregator': orderType == 'Delivery' ? aggregator : 'Direct',
      'aggregatorOrderId': orderType == 'Delivery'
          ? aggregatorOrderId.text.trim()
          : '',
      'complimentary': complimentary,
      'customerName': customerName.text.trim(),
      'customerPhone': customerPhone.text.trim(),
      'manualDiscount': manualDiscount,
      'items': cart.values
          .map(
            (line) => line.item['isOpenItem'] == true
                ? {
                    'isOpenItem': true,
                    'customName': line.item['name'],
                    'customPrice': line.unitPrice,
                    'quantity': line.quantity,
                  }
                : {
                    'menuItem': line.item['_id'],
                    'quantity': line.quantity,
                    'selectedVariant': line.variant,
                    'selectedAddOns': line.addOns,
                  },
          )
          .toList(),
    };
    setState(() => busy = true);
    try {
      final order = await RestaurantApi.createOrder(orderPayload);
      final orderId = '${order['_id'] ?? ''}';
      Map<String, dynamic>? bill;
      if (pay && !complimentary && payment != null) {
        bill = await RestaurantApi.createBill(orderId, payment);
      }
      if (!mounted) return;
      if (autoPrintKot && orderId.isNotEmpty) {
        await _printOrderReceipt(orderId, isKot: true);
      }
      if (autoPrintBill && orderId.isNotEmpty) {
        await _printOrderReceipt(orderId, isKot: false);
      }
      if (autoWhatsApp && orderId.isNotEmpty) {
        await _sendWhatsAppBill(orderId);
      }
      if (pay && !autoPrintBill && !autoWhatsApp && (bill != null || complimentary)) {
        await _showReceipt(
          order,
          bill ?? {'total': 0},
          payment ?? {'paymentMethod': 'Complimentary'},
        );
      }
      if (!mounted) return;
      setState(() {
        cart.clear();
        discount.text = '0';
        complimentary = false;
        customerName.clear();
        customerPhone.clear();
        tableId = null;
      });
      widget.reload();
      if (!mounted) return;
      _message(
        pay
            ? (complimentary
                ? 'Complimentary order saved.'
                : 'Bill saved & sent to kitchen.')
            : 'KOT sent to kitchen.',
      );
    } catch (error) {
      final msg = RestaurantApi.messageFor(error).toLowerCase();
      final isOfflineErr =
          msg.contains('socket') ||
          msg.contains('connection') ||
          msg.contains('network') ||
          msg.contains('timeout') ||
          msg.contains('failed host') ||
          msg.contains('xmlhttprequest');
      if (isOfflineErr) {
        await OfflinePosQueue.enqueue(
          orderPayload: orderPayload,
          paymentPayload: (pay && !complimentary) ? payment : null,
          total: total,
        );
        await _refreshOfflineCount();
        if (mounted) {
          setState(() {
            cart.clear();
            discount.text = '0';
            complimentary = false;
            customerName.clear();
            customerPhone.clear();
            aggregatorOrderId.clear();
            tableId = null;
          });
          _message(
            'Offline Mode: Order saved locally! Tap "Sync Now" when internet returns.',
          );
        }
      } else if (mounted) {
        _message(RestaurantApi.messageFor(error));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<Map<String, dynamic>?> _paymentDialog() async {
    String method = 'Cash';
    final first = TextEditingController();
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialog) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 20,
          ),
          title: Text('Collect Rs ${total.toStringAsFixed(2)}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HeadlessSelectField<String>(
                label: 'Payment Method',
                prefixIcon: Icons.payments_rounded,
                value: method,
                items: const [
                  HeadlessSelectItem(
                    value: 'Cash',
                    label: 'Cash Payment',
                    subtitle: 'Accept physical cash currency',
                    icon: Icons.payments_outlined,
                    iconColor: Color(0xFF16A34A),
                  ),
                  HeadlessSelectItem(
                    value: 'UPI',
                    label: 'UPI / QR Code',
                    subtitle: 'Google Pay, PhonePe, Paytm, BHIM',
                    icon: Icons.qr_code_2_rounded,
                    iconColor: Color(0xFF245DE8),
                  ),
                  HeadlessSelectItem(
                    value: 'Card',
                    label: 'Card Payment',
                    subtitle: 'Credit / Debit card swipe on POS machine',
                    icon: Icons.credit_card_rounded,
                    iconColor: Color(0xFF7140C5),
                  ),
                  HeadlessSelectItem(
                    value: 'Wallet',
                    label: 'Digital Wallet',
                    subtitle: 'Paytm, Amazon Pay wallet balance',
                    icon: Icons.account_balance_wallet_outlined,
                    iconColor: Color(0xFFD92D20),
                  ),
                  HeadlessSelectItem(
                    value: 'Split',
                    label: 'Split Bill (Cash + UPI)',
                    subtitle: 'Partial cash payment and remaining on UPI',
                    icon: Icons.call_split_rounded,
                    iconColor: Color(0xFF0F172A),
                  ),
                ],
                onChanged: (value) => setDialog(() => method = value ?? 'Cash'),
              ),
              if (method == 'Split')
                TextField(
                  controller: first,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Cash amount (balance as UPI)',
                  ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (method == 'Split') {
                  final cash = double.tryParse(first.text) ?? 0;
                  final upi = double.parse((total - cash).toStringAsFixed(2));
                  if (cash <= 0 || upi <= 0) {
                    return;
                  }
                  Navigator.pop(dialogContext, {
                    'paymentMethod': 'Split',
                    'splitPayments': [
                      {'paymentMethod': 'Cash', 'amount': cash},
                      {'paymentMethod': 'UPI', 'amount': upi},
                    ],
                  });
                } else {
                  Navigator.pop(dialogContext, {'paymentMethod': method});
                }
              },
              child: const Text('Confirm'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showReceipt(
    Map<String, dynamic> order,
    Map<String, dynamic> bill,
    Map<String, dynamic> payment,
  ) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      title: const Row(
        children: [
          CircleAvatar(
            backgroundColor: HospitalityColors.softLeaf,
            child: Icon(Icons.check_rounded, color: HospitalityColors.leaf),
          ),
          SizedBox(width: 11),
          Expanded(child: Text('Payment complete')),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _receiptRow(
              'Order',
              (order['orderNumber'] ?? order['_id'] ?? '').toString(),
            ),
            _receiptRow(
              'Payment',
              (payment['paymentMethod'] ?? 'Paid').toString(),
            ),
            _receiptRow(
              'Amount',
              'Rs ' + (bill['total'] ?? order['total'] ?? total).toString(),
            ),
            if (tableId != null)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: HospitalityColors.softSaffron,
                    borderRadius: BorderRadius.circular(
                      HospitalityRadius.small,
                    ),
                  ),
                  child: const Text(
                    'Table session is closed and the table is ready for cleaning handoff.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: () => _printOrderReceipt(
            '${order['_id'] ?? ''}',
            isKot: false,
          ),
          icon: const Icon(Icons.print_rounded, size: 16),
          label: const Text('Print Bill'),
        ),
        OutlinedButton.icon(
          onPressed: () => _sendWhatsAppBill('${order['_id'] ?? ''}'),
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF15803D),
            side: const BorderSide(color: Color(0xFF86EFAC)),
          ),
          icon: const Icon(Icons.chat_rounded, size: 16),
          label: const Text('WhatsApp'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFD92D20),
          ),
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  Widget _receiptRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    ),
  );
  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
  );
}

class _PosLine {
  const _PosLine({
    required this.item,
    required this.quantity,
    required this.variant,
    required this.addOns,
    required this.unitPrice,
  });
  final Map<String, dynamic> item;
  final int quantity;
  final String variant;
  final List<String> addOns;
  final double unitPrice;
  _PosLine copyWith(int quantity) => _PosLine(
    item: item,
    quantity: quantity,
    variant: variant,
    addOns: addOns,
    unitPrice: unitPrice,
  );
}
