import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/network/restaurant_api.dart';

class AdminInventoryPanel extends StatefulWidget {
  const AdminInventoryPanel({super.key, required this.branchId});
  final String? branchId;
  @override
  State<AdminInventoryPanel> createState() => _AdminInventoryPanelState();
}

class _AdminInventoryPanelState extends State<AdminInventoryPanel> {
  List<Map<String, dynamic>> items = [],
      movements = [],
      menu = [],
      purchaseOrders = [],
      suppliers = [];
  Map<String, dynamic> forecast = {};
  int activeTab = 0; // 0=Stock, 1=PO, 2=Recipe BOM, 3=AI Forecast, 4=Suppliers
  bool loading = true;
  String query = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminInventoryPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchId != widget.branchId) _load();
  }

  Future<void> _load() async {
    if (widget.branchId == null) {
      if (mounted) setState(() => loading = false);
      return;
    }
    setState(() => loading = true);
    try {
      final values = await Future.wait([
        RestaurantApi.getInventory(branchId: widget.branchId),
        RestaurantApi.getInventoryMovements(branchId: widget.branchId),
        RestaurantApi.getPurchaseOrders(branchId: widget.branchId).catchError(
          (_) => <Map<String, dynamic>>[],
        ),
        RestaurantApi.getMenuItems(branchId: widget.branchId).catchError(
          (_) => <Map<String, dynamic>>[],
        ),
        RestaurantApi.getInventoryForecast(widget.branchId!).catchError(
          (_) => <String, dynamic>{},
        ),
        RestaurantApi.getSuppliers(branchId: widget.branchId).catchError(
          (_) => <Map<String, dynamic>>[],
        ),
      ]);
      if (mounted)
        setState(() {
          items = values[0] as List<Map<String, dynamic>>;
          movements = values[1] as List<Map<String, dynamic>>;
          purchaseOrders = values[2] as List<Map<String, dynamic>>;
          menu = values[3] as List<Map<String, dynamic>>;
          forecast = values[4] as Map<String, dynamic>;
          suppliers = values[5] as List<Map<String, dynamic>>;
          loading = false;
        });
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        _message(RestaurantApi.messageFor(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final low = items
        .where(
          (i) => (i['quantity'] as num? ?? 0) <= (i['threshold'] as num? ?? 0),
        )
        .length;
    final filtered = items
        .where(
          (i) => '${i['ingredientName']}'.toLowerCase().contains(
            query.toLowerCase(),
          ),
        )
        .toList();
    final outOfStock = items
        .where((i) => ((i['quantity'] as num?)?.toDouble() ?? 0) <= 0)
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Inventory Management',
                style: GoogleFonts.dmSans(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF0F172A),
                  letterSpacing: -0.4,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: _smartImportDialog,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD92D20),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.document_scanner_outlined, size: 18),
              label: const Text('Smart Import (Bill / Text)'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => _adjust(),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add Item'),
            ),
            const SizedBox(width: 6),
            IconButton(
              onPressed: _load,
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (_, c) {
            final totalValue = items.fold<double>(
              0,
              (s, i) =>
                  s +
                  ((i['quantity'] as num?)?.toDouble() ?? 0) *
                      ((i['costPerUnit'] as num?)?.toDouble() ?? 0),
            );
            final cols = c.maxWidth >= 820 ? 4 : (c.maxWidth >= 520 ? 2 : 1);
            const gap = 12.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                _invStatCard(
                  width: w,
                  label: 'Total Ingredients',
                  value: '${items.length}',
                  icon: Icons.inventory_2_outlined,
                  accent: const Color(0xFF059669),
                  tint: const Color(0xFFECFDF5),
                ),
                _invStatCard(
                  width: w,
                  label: 'Stock Value',
                  value: '₹${totalValue.toStringAsFixed(0)}',
                  icon: Icons.currency_rupee_rounded,
                  accent: const Color(0xFF2563EB),
                  tint: const Color(0xFFEFF6FF),
                ),
                _invStatCard(
                  width: w,
                  label: 'Low Stock',
                  value: '$low',
                  icon: Icons.warning_amber_rounded,
                  accent: const Color(0xFFDC2626),
                  tint: const Color(0xFFFEF2F2),
                ),
                _invStatCard(
                  width: w,
                  label: 'Out of Stock',
                  value: '$outOfStock',
                  icon: Icons.error_outline_rounded,
                  accent: const Color(0xFFD97706),
                  tint: const Color(0xFFFFFBEB),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _invTab(0, Icons.inventory_2_outlined, 'Current Stock (${items.length})'),
            _invTab(3, Icons.auto_awesome_rounded, 'AI Stock Forecast'),
            _invTab(1, Icons.local_shipping_outlined, 'Purchase Orders (${purchaseOrders.length})'),
            _invTab(2, Icons.menu_book_outlined, 'Recipe Management / BOM (${menu.length})'),
            _invTab(4, Icons.storefront_outlined, 'Suppliers (${suppliers.length})'),
          ],
        ),
        const SizedBox(height: 14),
        if (loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(45),
              child: CircularProgressIndicator(),
            ),
          )
        else if (activeTab == 1)
          _purchaseOrdersView()
        else if (activeTab == 2)
          _recipeBomView()
        else if (activeTab == 3)
          _aiForecastView()
        else if (activeTab == 4)
          _suppliersView()
        else ...[
          TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Search ingredient...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (_, box) {
              final wide = box.maxWidth >= 980;
              final stock = _stock(filtered);
              final history = _history();
              return wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: stock),
                        const SizedBox(width: 14),
                        Expanded(flex: 2, child: history),
                      ],
                    )
                  : Column(
                      children: [stock, const SizedBox(height: 14), history],
                    );
            },
          ),
        ],
      ],
    );
  }

  Widget _invTab(int index, IconData icon, String label) {
    final sel = activeTab == index;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 16,
        color: sel ? Colors.white : const Color(0xFF475569),
      ),
      label: Text(label),
      selected: sel,
      selectedColor: const Color(0xFFD92D20),
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        color: sel ? Colors.white : const Color(0xFF1E293B),
        fontWeight: FontWeight.w700,
        fontSize: 12.5,
      ),
      onSelected: (_) => setState(() => activeTab = index),
    );
  }

  Future<void> _createPoDialog() async {
    if (widget.branchId == null) return;
    final vendorCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final deliveryCtrl = TextEditingController(text: '0');
    final itemNameCtrl = TextEditingController();
    final qtyCtrl = TextEditingController(text: '1');
    final unitCtrl = TextEditingController(text: 'kg');
    final priceCtrl = TextEditingController(text: '0');
    bool receiveNow = true;
    final lines = <Map<String, dynamic>>[];

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) {
          final subTotal = lines.fold<double>(
            0,
            (s, l) => s + ((l['quantity'] as num) * (l['unitPrice'] as num)),
          );
          final del = double.tryParse(deliveryCtrl.text) ?? 0;
          final grand = subTotal + del;
          return AlertDialog(
            title: const Text('Create Purchase Order (PO)'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: vendorCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Vendor / Supplier Name *',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: phoneCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Vendor Phone',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Add Raw Material Line',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SizedBox(
                          width: 170,
                          child: TextField(
                            controller: itemNameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Ingredient (e.g. Paneer)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 70,
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Qty',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 65,
                          child: TextField(
                            controller: unitCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Unit',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 90,
                          child: TextField(
                            controller: priceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Rate (₹)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF1F2937),
                          ),
                          onPressed: () {
                            final name = itemNameCtrl.text.trim();
                            final q = double.tryParse(qtyCtrl.text) ?? 0;
                            final p = double.tryParse(priceCtrl.text) ?? 0;
                            if (name.isEmpty || q <= 0) return;
                            setDlg(() {
                              lines.add({
                                'ingredientName': name,
                                'quantity': q,
                                'unit': unitCtrl.text.trim().isEmpty
                                    ? 'kg'
                                    : unitCtrl.text.trim(),
                                'unitPrice': p,
                              });
                              itemNameCtrl.clear();
                              qtyCtrl.text = '1';
                              priceCtrl.text = '0';
                            });
                          },
                          child: const Text('+ Add'),
                        ),
                      ],
                    ),
                    if (lines.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      for (int i = 0; i < lines.length; i++)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${lines[i]['ingredientName']} · ${lines[i]['quantity']} ${lines[i]['unit']} × ₹${lines[i]['unitPrice']}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '₹${((lines[i]['quantity'] as num) * (lines[i]['unitPrice'] as num)).toStringAsFixed(0)}',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () =>
                                    setDlg(() => lines.removeAt(i)),
                              ),
                            ],
                          ),
                        ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        SizedBox(
                          width: 150,
                          child: TextField(
                            controller: deliveryCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setDlg(() {}),
                            decoration: const InputDecoration(
                              labelText: 'Delivery Charge (₹)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          'Grand Total: ₹${grand.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFFD92D20),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: receiveNow,
                      activeColor: const Color(0xFFD92D20),
                      title: const Text(
                        'Receive into Stock immediately (auto-add to Inventory)',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      onChanged: (v) => setDlg(() => receiveNow = v ?? true),
                    ),
                  ],
                ),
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
                child: const Text('Save Purchase Order'),
              ),
            ],
          );
        },
      ),
    );
    final vendor = vendorCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    final delivery = double.tryParse(deliveryCtrl.text) ?? 0;
    vendorCtrl.dispose();
    phoneCtrl.dispose();
    deliveryCtrl.dispose();
    itemNameCtrl.dispose();
    qtyCtrl.dispose();
    unitCtrl.dispose();
    priceCtrl.dispose();
    if (ok != true || vendor.isEmpty || lines.isEmpty) return;
    try {
      await RestaurantApi.createPurchaseOrder({
        'branchId': widget.branchId,
        'vendorName': vendor,
        'vendorPhone': phone,
        'items': lines,
        'deliveryCharges': delivery,
        'receiveNow': receiveNow,
      });
      await _load();
      if (mounted) _message('Purchase Order saved${receiveNow ? ' & stock updated' : ''}.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Widget _purchaseOrdersView() => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Purchase Orders (Vendor Procurement)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD92D20),
              ),
              onPressed: _createPoDialog,
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Create PO'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (purchaseOrders.isEmpty)
          const Text(
            'No purchase orders yet. Click "Create PO" to record vendor purchases and auto-update inventory stock.',
            style: TextStyle(color: Color(0xFF64748B)),
          )
        else
          ...purchaseOrders.map((po) {
            final received = po['status'] == 'Received';
            final poItems = (po['items'] as List? ?? const []).whereType<Map>().toList();
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${po['poNumber'] ?? ''} · ${po['vendorName'] ?? 'Vendor'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          poItems
                              .map((it) => '${it['ingredientName']} (${it['quantity']} ${it['unit']})')
                              .join(', '),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '₹${(po['grandTotal'] as num? ?? 0).toStringAsFixed(0)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (received)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFDCFCE7),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: const Text(
                            'Received',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF166534),
                            ),
                          ),
                        )
                      else
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF15803D),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () async {
                            try {
                              await RestaurantApi.receivePurchaseOrder('${po['_id']}');
                              await _load();
                              if (mounted) _message('PO received & stock added!');
                            } catch (e) {
                              if (mounted) _message(RestaurantApi.messageFor(e));
                            }
                          },
                          child: const Text('Receive Stock', style: TextStyle(fontSize: 11.5)),
                        ),
                      const SizedBox(height: 4),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFF15803D),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        onPressed: () => _sendPoWhatsApp(po),
                        icon: const Icon(Icons.chat_rounded, size: 14),
                        label: const Text(
                          'WhatsApp PO',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    ),
  );

  Future<void> _editRecipeDialog(Map<String, dynamic> dish) async {
    final existing = (dish['recipe'] as List? ?? const []).whereType<Map>().map((r) {
      final inv = r['inventoryId'];
      return {
        'inventoryId': inv is Map ? '${inv['_id']}' : '$inv',
        'name': inv is Map ? '${inv['ingredientName'] ?? ''}' : '',
        'unit': '${r['unit'] ?? ''}'.isNotEmpty
            ? '${r['unit']}'
            : (inv is Map ? '${inv['unit'] ?? ''}' : ''),
        'quantityPerServing': (r['quantityPerServing'] as num? ?? 0).toDouble(),
      };
    }).toList();
    String? selectedInvId = items.isNotEmpty ? '${items.first['_id']}' : null;
    String selectedUnit = 'g';
    final qtyCtrl = TextEditingController(text: '150');

    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) => AlertDialog(
          title: Text('Recipe BOM · ${dish['name'] ?? 'Dish'}'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Ingredients linked here are automatically deducted from Inventory when kitchen starts preparing this dish.',
                    style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 12),
                  if (items.isEmpty)
                    const Text(
                      'Add ingredients in "Current Stock" first before linking recipes.',
                      style: TextStyle(color: Color(0xFFD92D20)),
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: selectedInvId,
                            decoration: const InputDecoration(
                              labelText: 'Ingredient',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: items
                                .map(
                                  (inv) => DropdownMenuItem(
                                    value: '${inv['_id']}',
                                    child: Text(
                                      '${inv['ingredientName']} (${inv['unit']})',
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) => setDlg(() => selectedInvId = v),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: qtyCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Qty/Serving',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 82,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: selectedUnit,
                            decoration: const InputDecoration(
                              labelText: 'Unit',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: const ['g', 'kg', 'ml', 'L', 'pcs', 'dozen']
                                .map(
                                  (u) => DropdownMenuItem(
                                    value: u,
                                    child: Text(u),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setDlg(() => selectedUnit = v ?? 'g'),
                          ),
                        ),
                        const SizedBox(width: 6),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF1F2937),
                          ),
                          onPressed: () {
                            final q = double.tryParse(qtyCtrl.text) ?? 0;
                            if (selectedInvId == null || q <= 0) return;
                            final inv = items.firstWhere(
                              (e) => '${e['_id']}' == selectedInvId,
                              orElse: () => {},
                            );
                            setDlg(() {
                              existing.removeWhere(
                                (e) => e['inventoryId'] == selectedInvId,
                              );
                              existing.add({
                                'inventoryId': selectedInvId!,
                                'name': '${inv['ingredientName'] ?? ''}',
                                'unit': selectedUnit,
                                'quantityPerServing': q,
                              });
                            });
                          },
                          child: const Text('+ Add'),
                        ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  if (existing.isEmpty)
                    const Text(
                      'No ingredients linked yet.',
                      style: TextStyle(color: Color(0xFF64748B)),
                    )
                  else
                    ...existing.map(
                      (line) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${line['name'] ?? 'Ingredient'} — ${line['quantityPerServing']} ${line['unit'] ?? ''}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () => setDlg(() => existing.remove(line)),
                        ),
                      ),
                    ),
                ],
              ),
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
              child: const Text('Save Recipe'),
            ),
          ],
        ),
      ),
    );
    qtyCtrl.dispose();
    if (save != true) return;
    try {
      await RestaurantApi.updateMenuItemRecipe(
        '${dish['_id']}',
        existing
            .map(
              (e) => {
                'inventoryId': e['inventoryId'],
                'quantityPerServing': e['quantityPerServing'],
                'unit': e['unit'] ?? '',
              },
            )
            .toList(),
      );
      await _load();
      if (mounted) _message('Recipe saved! Auto-deduction active for ${dish['name']}.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Future<void> _sendPoWhatsApp(Map<String, dynamic> po) async {
    final poItems = (po['items'] as List? ?? const []).whereType<Map>().toList();
    final lines = poItems
        .map((it) => '• ${it['ingredientName']}: ${it['quantity']} ${it['unit']}${((it['unitPrice'] as num? ?? 0) > 0) ? ' @ ₹${it['unitPrice']}' : ''}')
        .join('\n');
    final text = [
      '📦 *Purchase Order: ${po['poNumber'] ?? 'PO'}*',
      'Vendor: ${po['vendorName'] ?? 'Supplier'}',
      '',
      lines,
      '',
      if ((po['grandTotal'] as num? ?? 0) > 0)
        'Estimated Total: ₹${(po['grandTotal'] as num).toStringAsFixed(0)}',
      'Please confirm delivery time. Sent via Mehmaan OS.',
    ].join('\n');
    final phone = '${po['vendorPhone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    final target = phone.length >= 10
        ? (phone.length == 10 ? '91$phone' : phone)
        : '';
    final uri = Uri.parse(
      'https://wa.me/$target?text=${Uri.encodeComponent(text)}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Widget _recipeBomView() => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE2E8F0)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Recipe Management (Auto-Consumption BOM)',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        const Text(
          'Map each menu dish to raw materials. When orders are prepared in Kitchen, stock auto-deducts.',
          style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 12),
        if (menu.isEmpty)
          const Text('No menu dishes found.')
        else
          ...menu.map((dish) {
            final rec = (dish['recipe'] as List? ?? const []);
            final cat = dish['categoryId'] is Map
                ? '${dish['categoryId']['name'] ?? ''}'
                : '';
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${dish['name'] ?? ''}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${cat.isNotEmpty ? '$cat · ' : ''}${rec.isEmpty ? 'No recipe mapped' : '${rec.length} ingredient(s) linked (Auto-deduct ON)'}',
                          style: TextStyle(
                            fontSize: 12,
                            color: rec.isEmpty
                                ? const Color(0xFF64748B)
                                : const Color(0xFF15803D),
                            fontWeight: rec.isEmpty
                                ? FontWeight.w500
                                : FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _editRecipeDialog(dish),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: Text(rec.isEmpty ? 'Add Recipe' : 'Edit Recipe'),
                  ),
                ],
              ),
            );
          }),
      ],
    ),
  );

  Widget _invStatCard({
    required double width,
    required String label,
    required String value,
    required IconData icon,
    required Color accent,
    required Color tint,
  }) => Container(
    width: width,
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: tint,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: accent.withValues(alpha: 0.18)),
    ),
    child: Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: accent, size: 19),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF475569),
                ),
              ),
              Text(
                value,
                style: GoogleFonts.dmSans(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _stock(List<Map<String, dynamic>> records) => _section(
    'Current stock',
    records.isEmpty
        ? [const ListTile(title: Text('No inventory items found.'))]
        : records.map((i) {
            final qty = (i['quantity'] as num? ?? 0).toDouble(),
                threshold = (i['threshold'] as num? ?? 0).toDouble();
            final low = qty <= threshold;
            return ListTile(
              leading: CircleAvatar(
                backgroundColor: low
                    ? const Color(0xFFFFE2DE)
                    : const Color(0xFFE3F3E9),
                child: Icon(
                  low
                      ? Icons.warning_amber_rounded
                      : Icons.inventory_2_outlined,
                  color: low
                      ? const Color(0xFFC84435)
                      : const Color(0xFF2F8A61),
                ),
              ),
              title: Text(
                '${i['ingredientName']}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text('Minimum ${_number(threshold)} ${i['unit']}'),
              trailing: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text(
                    '${_number(qty)} ${i['unit']}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: low ? const Color(0xFFC84435) : null,
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (type) {
                      if (type == 'Delete') {
                        _confirmDeleteInventoryItem(i);
                      } else {
                        _adjust(item: i, type: type);
                      }
                    },
                    itemBuilder: (_) => [
                      ...['Purchase', 'Usage', 'Wastage', 'Correction'].map(
                        (v) => PopupMenuItem(value: v, child: Text(v)),
                      ),
                      const PopupMenuDivider(),
                      const PopupMenuItem(
                        value: 'Delete',
                        child: Text(
                          'Delete Item',
                          style: TextStyle(
                            color: Color(0xFFD92D20),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }).toList(),
  );
  Widget _history() => _section(
    'Recent movements',
    movements.take(40).map((m) {
      final delta = (m['quantityDelta'] as num? ?? 0).toDouble();
      return ListTile(
        dense: true,
        leading: Icon(
          delta >= 0 ? Icons.south_west : Icons.north_east,
          color: delta >= 0 ? const Color(0xFF2F8A61) : const Color(0xFFC84435),
        ),
        title: Text(
          '${m['ingredientName']} · ${m['type']}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${m['reason'] ?? ''}${'${m['reason'] ?? ''}'.isEmpty ? '' : ' · '}${_date(m['createdAt'])}',
        ),
        trailing: Text(
          '${delta >= 0 ? '+' : ''}${_number(delta)} ${m['unit']}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      );
    }).toList(),
  );
  Widget _section(String title, List<Widget> rows) => Container(
    decoration: _box(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        const Divider(height: 1),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text('No movements yet.', textAlign: TextAlign.center),
          )
        else
          ...rows,
      ],
    ),
  );
  Widget _badge(String label, int count, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      '$label $count',
      style: TextStyle(color: color, fontWeight: FontWeight.w700),
    ),
  );
  Future<void> _confirmDeleteInventoryItem(Map<String, dynamic> item) async {
    final id = '${item['_id'] ?? ''}';
    final name = '${item['ingredientName'] ?? 'this item'}';
    if (id.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Stock Item?'),
        content: Text('Are you sure you want to delete "$name" from inventory?'),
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await RestaurantApi.deleteInventoryItem(id);
      await _load();
      if (mounted) _message('Deleted "$name".');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Future<void> _adjust({Map<String, dynamic>? item, String? type}) async {
    final name = TextEditingController(
          text: item?['ingredientName']?.toString() ?? '',
        ),
        amount = TextEditingController(),
        unit = TextEditingController(text: item?['unit']?.toString() ?? 'kg'),
        threshold = TextEditingController(
          text: item?['threshold']?.toString() ?? '10',
        ),
        reason = TextEditingController();
    String movement = type ?? (item == null ? 'Opening' : 'Purchase');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialog) => AlertDialog(
          title: Text(
            item == null
                ? 'Add inventory item'
                : 'Update ${item['ingredientName']}',
          ),
          content: SizedBox(
            width: 430,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    enabled: item == null,
                    decoration: const InputDecoration(
                      labelText: 'Ingredient name',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: movement,
                    decoration: const InputDecoration(
                      labelText: 'Movement type',
                    ),
                    items:
                        [
                              'Opening',
                              'Purchase',
                              'Usage',
                              'Wastage',
                              'Correction',
                            ]
                            .map(
                              (v) => DropdownMenuItem(value: v, child: Text(v)),
                            )
                            .toList(),
                    onChanged: (v) => setDialog(() => movement = v ?? movement),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: ['Usage', 'Wastage'].contains(movement)
                          ? 'Quantity used/wasted'
                          : 'Quantity added',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: unit,
                    enabled: item == null,
                    decoration: const InputDecoration(
                      labelText: 'Unit (kg, litre, pcs)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: threshold,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Low-stock threshold',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reason,
                    decoration: const InputDecoration(
                      labelText: 'Reason / supplier / note',
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final value = double.tryParse(amount.text);
    if (name.text.trim().length < 2 || value == null || value <= 0) {
      _message('Enter a valid ingredient and quantity.');
      return;
    }
    final delta = ['Usage', 'Wastage'].contains(movement) ? -value : value;
    try {
      await RestaurantApi.updateInventoryStock({
        'branchId': widget.branchId,
        'ingredientName': name.text.trim(),
        'quantityDelta': delta,
        'unit': unit.text.trim(),
        'threshold': double.tryParse(threshold.text) ?? 0,
        'type': movement,
        'reason': reason.text.trim(),
      });
      await _load();
      if (mounted) _message('Inventory updated.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  String _number(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
  String _date(dynamic raw) {
    final d = DateTime.tryParse('$raw')?.toLocal();
    return d == null
        ? ''
        : '${d.day}/${d.month} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _createSuggestedPo(List<Map> urgentItems) async {
    if (widget.branchId == null || urgentItems.isEmpty) return;
    final poItems = urgentItems
        .where((i) => ((i['suggestedOrderQty'] as num?)?.toDouble() ?? 0) > 0)
        .map(
          (i) => {
            'inventoryId': i['inventoryId'],
            'ingredientName': i['ingredientName'],
            'quantity': i['suggestedOrderQty'],
            'unit': i['unit'] ?? 'kg',
            'unitPrice': 0,
          },
        )
        .toList();
    if (poItems.isEmpty) return;
    try {
      await RestaurantApi.createPurchaseOrder({
        'branchId': widget.branchId,
        'vendorName': 'AI Suggested Reorder',
        'items': poItems,
        'deliveryCharges': 0,
        'receiveNow': false,
        'notes': 'Auto-generated from AI Stock Forecast (7-day cover)',
      });
      await _load();
      if (mounted) {
        setState(() => activeTab = 1);
        _message('Suggested PO created for ${poItems.length} low-stock item(s)!');
      }
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Widget _aiForecastView() {
    final list = (forecast['items'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final urgent = list.where((i) => i['status'] != 'Healthy').toList();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Icon(Icons.auto_awesome_rounded, color: Color(0xFFD92D20)),
              const Text(
                'AI Smart Inventory Forecast (14-Day Usage Model)',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              if (urgent.isNotEmpty)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD92D20),
                  ),
                  onPressed: () => _createSuggestedPo(urgent),
                  icon: const Icon(Icons.add_shopping_cart_rounded, size: 17),
                  label: Text('1-Click Create PO (${urgent.length} urgent)'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (list.isEmpty)
            const Text(
              'Add ingredients to inventory to see AI depletion forecasts.',
              style: TextStyle(color: Color(0xFF64748B)),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                columns: const [
                  DataColumn(label: Text('Ingredient', style: TextStyle(fontWeight: FontWeight.w800))),
                  DataColumn(label: Text('In Stock', style: TextStyle(fontWeight: FontWeight.w800))),
                  DataColumn(label: Text('Avg Daily Use', style: TextStyle(fontWeight: FontWeight.w800))),
                  DataColumn(label: Text('Days Left', style: TextStyle(fontWeight: FontWeight.w800))),
                  DataColumn(label: Text('Status', style: TextStyle(fontWeight: FontWeight.w800))),
                  DataColumn(label: Text('Suggested Reorder', style: TextStyle(fontWeight: FontWeight.w800))),
                ],
                rows: list.map((i) {
                  final status = '${i['status'] ?? 'Healthy'}';
                  final color = status == 'Critical'
                      ? const Color(0xFFD92D20)
                      : status == 'Low'
                      ? const Color(0xFFD97706)
                      : const Color(0xFF15803D);
                  final daysLeft = (i['daysRemaining'] as num? ?? 99).toDouble();
                  return DataRow(
                    cells: [
                      DataCell(Text('${i['ingredientName'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700))),
                      DataCell(Text('${i['currentQty']} ${i['unit']}')),
                      DataCell(Text('${i['avgDailyUsage']} ${i['unit']}/day')),
                      DataCell(Text(daysLeft >= 99 ? 'Safe' : '${daysLeft.toStringAsFixed(1)}d')),
                      DataCell(
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            status,
                            style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11.5),
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          ((i['suggestedOrderQty'] as num? ?? 0) > 0)
                              ? '+${i['suggestedOrderQty']} ${i['unit']}'
                              : '—',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: ((i['suggestedOrderQty'] as num? ?? 0) > 0)
                                ? const Color(0xFFD92D20)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _smartImportDialog() async {
    if (widget.branchId == null) return;
    int mode = 0; // 0=Bill Image, 1=Quick Paste, 2=Starter Kit
    bool parsing = false;
    bool importing = false;
    String statusNote = '';
    final textCtrl = TextEditingController();
    final parsed = <Map<String, dynamic>>[];

    const starterKit = <Map<String, dynamic>>[
      {'ingredientName': 'Paneer', 'quantity': 5, 'unit': 'kg', 'threshold': 2},
      {'ingredientName': 'Butter', 'quantity': 4, 'unit': 'pkt', 'threshold': 2},
      {'ingredientName': 'Fresh Cream', 'quantity': 4, 'unit': 'pkt', 'threshold': 2},
      {'ingredientName': 'Tomato', 'quantity': 10, 'unit': 'kg', 'threshold': 3},
      {'ingredientName': 'Onion', 'quantity': 20, 'unit': 'kg', 'threshold': 5},
      {'ingredientName': 'Potato', 'quantity': 15, 'unit': 'kg', 'threshold': 5},
      {'ingredientName': 'Refined Oil', 'quantity': 15, 'unit': 'L', 'threshold': 4},
      {'ingredientName': 'Desi Ghee', 'quantity': 5, 'unit': 'kg', 'threshold': 2},
      {'ingredientName': 'Basmati Rice', 'quantity': 25, 'unit': 'kg', 'threshold': 5},
      {'ingredientName': 'Wheat Atta', 'quantity': 25, 'unit': 'kg', 'threshold': 5},
      {'ingredientName': 'Maida', 'quantity': 15, 'unit': 'kg', 'threshold': 4},
      {'ingredientName': 'Milk', 'quantity': 15, 'unit': 'L', 'threshold': 4},
      {'ingredientName': 'Curd / Dahi', 'quantity': 5, 'unit': 'kg', 'threshold': 2},
      {'ingredientName': 'Cheese', 'quantity': 4, 'unit': 'pkt', 'threshold': 2},
      {'ingredientName': 'Ginger Garlic Paste', 'quantity': 3, 'unit': 'kg', 'threshold': 1},
      {'ingredientName': 'Salt', 'quantity': 5, 'unit': 'kg', 'threshold': 2},
      {'ingredientName': 'Red Chilli Powder', 'quantity': 2, 'unit': 'kg', 'threshold': 1},
      {'ingredientName': 'Garam Masala', 'quantity': 1, 'unit': 'kg', 'threshold': 1},
      {'ingredientName': 'Sugar', 'quantity': 10, 'unit': 'kg', 'threshold': 3},
      {'ingredientName': 'Packaging Boxes', 'quantity': 100, 'unit': 'pcs', 'threshold': 25},
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) {
          Future<void> pickBillImage() async {
            setDlg(() {
              parsing = true;
              statusNote = 'Reading supplier bill image...';
            });
            try {
              final file = await FilePicker.pickFile(
                type: FileType.image,
              );
              if (file == null) {
                setDlg(() {
                  parsing = false;
                  statusNote = '';
                });
                return;
              }
              final bytes = await file.readAsBytes();
              final b64 = base64Encode(bytes);
              final ext = file.name.contains('.')
                  ? file.name.split('.').last.toLowerCase()
                  : 'jpg';
              final mime = ext == 'png'
                  ? 'image/png'
                  : ext == 'webp'
                  ? 'image/webp'
                  : 'image/jpeg';
              final res = await RestaurantApi.smartParseInventory(
                imageBase64: b64,
                mimeType: mime,
              );
              final fetched = (res['items'] as List? ?? const [])
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList();
              final warning = '${res['warning'] ?? ''}'.trim();
              setDlg(() {
                parsing = false;
                if (fetched.isNotEmpty) {
                  parsed
                    ..clear()
                    ..addAll(fetched);
                  statusNote =
                      'Extracted ${fetched.length} item(s) via ${res['source'] ?? 'OCR'}! Review & click Import.${warning.isNotEmpty ? '\n$warning' : ''}';
                } else {
                  statusNote =
                      'Could not auto-detect items from image. Try Quick Paste or a clearer photo.${warning.isNotEmpty ? '\n$warning' : ''}';
                }
              });
            } catch (e) {
              setDlg(() {
                parsing = false;
                statusNote = RestaurantApi.messageFor(e);
              });
            }
          }

          Future<void> parseTextNow() async {
            if (textCtrl.text.trim().isEmpty) return;
            setDlg(() {
              parsing = true;
              statusNote = 'Parsing items...';
            });
            try {
              final res = await RestaurantApi.smartParseInventory(
                text: textCtrl.text.trim(),
              );
              final fetched = (res['items'] as List? ?? const [])
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList();
              setDlg(() {
                parsing = false;
                parsed
                  ..clear()
                  ..addAll(fetched);
                statusNote = fetched.isNotEmpty
                    ? 'Parsed ${fetched.length} item(s)! Review & click Import.'
                    : 'No items detected. Try format: "Paneer 5kg, Tomato 10kg"';
              });
            } catch (e) {
              setDlg(() {
                parsing = false;
                statusNote = RestaurantApi.messageFor(e);
              });
            }
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.document_scanner_outlined, color: Color(0xFFD92D20)),
                SizedBox(width: 8),
                Expanded(child: Text('Smart Inventory Import')),
              ],
            ),
            content: SizedBox(
              width: 600,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in const [
                          (0, Icons.camera_alt_outlined, 'Scan Bill Image'),
                          (1, Icons.text_snippet_outlined, 'Quick Paste / Type'),
                          (2, Icons.restaurant_menu_rounded, 'Indian Starter Kit'),
                        ])
                          ChoiceChip(
                            avatar: Icon(
                              e.$2,
                              size: 16,
                              color: mode == e.$1
                                  ? Colors.white
                                  : const Color(0xFF374151),
                            ),
                            label: Text(e.$3),
                            selected: mode == e.$1,
                            selectedColor: const Color(0xFFD92D20),
                            labelStyle: TextStyle(
                              color: mode == e.$1
                                  ? Colors.white
                                  : const Color(0xFF1F2937),
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                            onSelected: (_) => setDlg(() => mode = e.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (mode == 0)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFD1D5DB)),
                        ),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.receipt_long_rounded,
                              size: 36,
                              color: Color(0xFFD92D20),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Upload Supplier Bill / Mandi Parchi Photo',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Automatically extracts item names, quantities, and units (kg/L/pkt/pcs).',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF6B7280),
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: parsing ? null : pickBillImage,
                              icon: parsing
                                  ? const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.upload_file_rounded, size: 17),
                              label: Text(
                                parsing ? 'Scanning Bill...' : 'Choose Bill Image',
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (mode == 1)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: textCtrl,
                            maxLines: 5,
                            decoration: const InputDecoration(
                              labelText: 'Paste WhatsApp list or type quickly',
                              hintText:
                                  'Paneer 5kg 1800\nTomato 10 kg\nRefined Oil 15 L\nButter 4 pkt',
                            ),
                          ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: parsing ? null : parseTextNow,
                            icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                            label: Text(parsing ? 'Parsing...' : 'Parse Items'),
                          ),
                        ],
                      )
                    else
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: starterKit.map((item) {
                          final added = parsed.any(
                            (p) =>
                                '${p['ingredientName']}'.toLowerCase() ==
                                '${item['ingredientName']}'.toLowerCase(),
                          );
                          return FilterChip(
                            label: Text(
                              '${item['ingredientName']} (${item['quantity']} ${item['unit']})',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: added,
                            selectedColor: const Color(0xFFFEE2E2),
                            onSelected: (on) {
                              setDlg(() {
                                if (on) {
                                  parsed.add(Map<String, dynamic>.from(item));
                                } else {
                                  parsed.removeWhere(
                                    (p) =>
                                        '${p['ingredientName']}'.toLowerCase() ==
                                        '${item['ingredientName']}'.toLowerCase(),
                                  );
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                    if (statusNote.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        statusNote,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF15803D),
                        ),
                      ),
                    ],
                    if (parsed.isNotEmpty) ...[
                      const Divider(height: 22),
                      Text(
                        'Ready to Import (${parsed.length} items)',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ...parsed.indexed.map((entry) {
                        final idx = entry.$1;
                        final row = entry.$2;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9FAFB),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${row['ingredientName']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Text(
                                '+${row['quantity']} ${row['unit']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: () => setDlg(() => parsed.removeAt(idx)),
                                child: const Icon(
                                  Icons.close_rounded,
                                  size: 16,
                                  color: Color(0xFF9CA3AF),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF2563EB),
                  side: const BorderSide(color: Color(0xFF2563EB)),
                ),
                onPressed: parsed.isEmpty || importing
                    ? null
                    : () async {
                        setDlg(() => importing = true);
                        try {
                          final poItems = parsed.map((row) {
                            final qty =
                                (row['quantity'] as num?)?.toDouble() ?? 1;
                            final lineTotal =
                                (row['unitPrice'] as num?)?.toDouble() ?? 0;
                            final perUnit = qty > 0 && lineTotal > 0
                                ? double.parse(
                                    (lineTotal / qty).toStringAsFixed(2),
                                  )
                                : 0.0;
                            return {
                              'ingredientName': '${row['ingredientName'] ?? ''}',
                              'quantity': qty,
                              'unit': '${row['unit'] ?? 'kg'}',
                              'unitPrice': perUnit,
                            };
                          }).toList();
                          final po = await RestaurantApi.createPurchaseOrder({
                            'branchId': widget.branchId,
                            'vendorName': mode == 0
                                ? 'Scanned Supplier Bill'
                                : 'Smart Import Vendor',
                            'items': poItems,
                            'receiveNow': true,
                            'notes': mode == 0
                                ? 'Auto-created from uploaded bill photo OCR'
                                : 'Auto-created from Smart Import',
                          });
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _load();
                          if (mounted) {
                            setState(() => activeTab = 1);
                            _message(
                              'Created ${po['poNumber'] ?? 'PO'} & updated stock for ${poItems.length} item(s)!',
                            );
                          }
                        } catch (e) {
                          setDlg(() {
                            importing = false;
                            statusNote = RestaurantApi.messageFor(e);
                          });
                        }
                      },
                icon: const Icon(Icons.local_shipping_outlined, size: 17),
                label: const Text('Save as PO + Stock'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD92D20),
                ),
                onPressed: parsed.isEmpty || importing
                    ? null
                    : () async {
                        setDlg(() => importing = true);
                        try {
                          await RestaurantApi.bulkImportInventory(
                            branchId: widget.branchId!,
                            items: parsed,
                            reason: mode == 0
                                ? 'Bill Image OCR Import'
                                : mode == 1
                                ? 'Quick Text Bulk Import'
                                : 'Starter Kit Import',
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          await _load();
                          if (mounted) {
                            _message(
                              'Imported ${parsed.length} item(s) into inventory!',
                            );
                          }
                        } catch (e) {
                          setDlg(() {
                            importing = false;
                            statusNote = RestaurantApi.messageFor(e);
                          });
                        }
                      },
                icon: const Icon(Icons.check_rounded, size: 17),
                label: Text(
                  importing
                      ? 'Importing...'
                      : 'Import ${parsed.length} Items',
                ),
              ),
            ],
          );
        },
      ),
    );
    textCtrl.dispose();
  }

  Widget _suppliersView() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Saved Suppliers & Vendors',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD92D20),
                ),
                onPressed: _addSupplierDialog,
                icon: const Icon(Icons.add_business_rounded, size: 17),
                label: const Text('Add Supplier'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (suppliers.isEmpty)
            const Text(
              'No suppliers saved yet. Add your dairy, vegetable, and grocery vendors for faster Purchase Orders.',
              style: TextStyle(color: Color(0xFF6B7280)),
            )
          else
            ...suppliers.map(
              (s) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      backgroundColor: Color(0xFFFEF2F2),
                      child: Icon(
                        Icons.storefront_rounded,
                        color: Color(0xFFD92D20),
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${s['name'] ?? ''}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            '${s['category'] ?? 'Groceries'} · ${s['phone'] ?? 'No phone'}${'${s['gstNumber'] ?? ''}'.isNotEmpty ? ' · GST: ${s['gstNumber']}' : ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove Supplier',
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: Color(0xFFD92D20),
                        size: 19,
                      ),
                      onPressed: () async {
                        try {
                          await RestaurantApi.deleteSupplier('${s['_id']}');
                          await _load();
                          if (mounted) _message('Supplier removed.');
                        } catch (e) {
                          if (mounted) _message(RestaurantApi.messageFor(e));
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _addSupplierDialog() async {
    if (widget.branchId == null) return;
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final gstCtrl = TextEditingController();
    String category = 'General Groceries';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) => AlertDialog(
          title: const Text('Add Supplier / Vendor'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Vendor / Shop Name *',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone Number'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: gstCtrl,
                  decoration: const InputDecoration(
                    labelText: 'GSTIN (optional)',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: category,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: const [
                    'General Groceries',
                    'Dairy & Paneer',
                    'Vegetables & Fruits',
                    'Meat & Poultry',
                    'Beverages',
                    'Packaging & Disposables',
                  ].map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setDlg(() => category = v ?? category),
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
              child: const Text('Save Supplier'),
            ),
          ],
        ),
      ),
    );
    final name = nameCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    final gst = gstCtrl.text.trim();
    nameCtrl.dispose();
    phoneCtrl.dispose();
    gstCtrl.dispose();
    if (ok != true || name.length < 2) return;
    try {
      await RestaurantApi.createSupplier({
        'branchId': widget.branchId,
        'name': name,
        'phone': phone,
        'gstNumber': gst,
        'category': category,
      });
      await _load();
      if (mounted) _message('Supplier "$name" saved.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  BoxDecoration _box() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: const Color(0xFFE5E7EB)),
  );
  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
  );
}
