import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import '../../../core/network/restaurant_api.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/hospitality_theme.dart';
import '../../../core/theme/royal_admin_ui.dart';
import '../../../core/theme/headless_select_field.dart';
import '../../../core/services/bluetooth_print_service.dart';
import '../../../core/services/qr_download_service.dart';
import '../../../core/services/receipt_print_service.dart';
import 'admin_attendance_panel.dart';
import 'admin_inventory_panel.dart';
import 'admin_kitchen_panel.dart';
import 'admin_pos_panel.dart';
import 'admin_reports_panel.dart';
import 'admin_settings_panel.dart';
import 'admin_staff_panel.dart';
import 'admin_waiter_panel.dart';

class AdminOperationsPanel extends StatelessWidget {
  const AdminOperationsPanel({
    super.key,
    required this.page,
    required this.data,
    required this.reload,
    required this.branchId,
    this.initialPosTableId,
    this.onOpenTablePos,
    this.onBackToTables,
  });
  final int page;
  final Future<List<List<Map<String, dynamic>>>> data;
  final VoidCallback reload;
  final String? branchId;
  final String? initialPosTableId;
  final ValueChanged<String>? onOpenTablePos;
  final VoidCallback? onBackToTables;
  bool get _subscriptionAllowsWrites =>
      LocalStorage.getRole() == 'Super Admin' ||
      LocalStorage.isSubscriptionActive();
  bool get _writeBlocked => branchId == null || !_subscriptionAllowsWrites;

  Widget _writeNotice([BuildContext? context]) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFEF2F2),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFFFCDAA)),
    ),
    child: Row(
      children: [
        const Icon(Icons.info_outline, color: Color(0xFFC95B20)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            branchId == null
                ? 'Select a branch before adding restaurant data.'
                : 'Your subscription is inactive or expired. Renew it to add or edit data.',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Color(0xFF7A2E05),
            ),
          ),
        ),
        if (branchId != null && !_subscriptionAllowsWrites && context != null) ...[
          const SizedBox(width: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFD92D20),
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
            onPressed: () => context.push('/subscription'),
            icon: const Icon(Icons.bolt, size: 16),
            label: const Text('Upgrade / Pay Online', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<List<Map<String, dynamic>>>>(
        future: data,
        builder: (_, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(50),
                child: CircularProgressIndicator(),
              ),
            );
          }
          if (snapshot.hasError && !snapshot.hasData) {
            return Center(
              child: Text(RestaurantApi.messageFor(snapshot.error!)),
            );
          }
          final orders = snapshot.data![0],
              menu = snapshot.data![1],
              tables = snapshot.data![2];
          final content = switch (page) {
            1 => _orders(context, orders),
            2 => _menu(context, menu),
            3 => _tables(context, tables, orders),
            4 => AdminKitchenPanel(
              initialOrders: orders,
              branchId: branchId,
              reloadAdmin: reload,
            ),
            5 => AdminPosPanel(
              menu: menu,
              tables: tables,
              orders: orders,
              initialTableId: initialPosTableId,
              onBackToTables: onBackToTables,
              branchId: branchId,
              reload: reload,
            ),
            6 => AdminWaiterPanel(
              initialOrders: orders,
              initialTables: tables,
              branchId: branchId,
              reloadAdmin: reload,
              onTakeOrderForTable: onOpenTablePos,
            ),
            7 => AdminInventoryPanel(branchId: branchId),
            8 => AdminStaffPanel(branchId: branchId),
            9 => AdminAttendancePanel(branchId: branchId),
            10 => AdminReportsPanel(branchId: branchId),
            11 => AdminSettingsPanel(branchId: branchId),
            _ => const SizedBox.shrink(),
          };
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const LinearProgressIndicator(
                  minHeight: 2.5,
                  color: Color(0xFFD92D20),
                  backgroundColor: Color(0xFFFEE2E2),
                ),
                content,
              ],
            );
          }
          return content;
        },
      );

  Widget _orders(BuildContext context, List<Map<String, dynamic>> orders) {
    final active = orders
        .where((order) => !['Paid', 'Cancelled'].contains(order['status']))
        .length;
    final ready = orders.where((order) => order['status'] == 'Ready').length;
    final unpaid = orders
        .where(
          (order) =>
              order['paymentStatus'] != 'Paid' &&
              order['status'] != 'Cancelled',
        )
        .length;
    final qrOrders = orders
        .where((order) => order['source'] == 'CustomerQR')
        .length;

    String selectedFilter = 'All';

    return StatefulBuilder(
      builder: (context, setOrderFilter) {
        final filtered = orders.where((order) {
          final s = (order['status'] ?? '').toString();
          final p = (order['paymentStatus'] ?? '').toString();
          final src = (order['source'] ?? '').toString();
          final agg = (order['aggregator'] ?? 'Direct').toString();
          if (selectedFilter == 'All') return true;
          if (selectedFilter == 'Active') return !['Paid', 'Cancelled'].contains(s);
          if (selectedFilter == 'Ready') return s == 'Ready';
          if (selectedFilter == 'Preparing') return s == 'Preparing';
          if (selectedFilter == 'Served') return s == 'Served';
          if (selectedFilter == 'Unpaid') return p != 'Paid' && s != 'Cancelled';
          if (selectedFilter == 'QR') return src == 'CustomerQR';
          if (selectedFilter == 'Online') {
            return agg == 'Zomato' || agg == 'Swiggy' || order['orderType'] == 'Delivery';
          }
          return true;
        }).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _operationsHero(
              title: 'Live service',
              subtitle: 'Track every order from acceptance to payment.',
              badges: [
                _serviceBadge('Active', active, HospitalityColors.turmeric),
                _serviceBadge('Ready', ready, const Color(0xFF62C58B)),
                _serviceBadge('Unpaid', unpaid, const Color(0xFFFF9C8F)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _orderFilterChip(
                          label: 'All (${orders.length})',
                          value: 'All',
                          isSelected: selectedFilter == 'All',
                          onTap: () => setOrderFilter(() => selectedFilter = 'All'),
                        ),
                        _orderFilterChip(
                          label: 'Active ($active)',
                          value: 'Active',
                          isSelected: selectedFilter == 'Active',
                          onTap: () => setOrderFilter(() => selectedFilter = 'Active'),
                        ),
                        _orderFilterChip(
                          label: 'Ready ($ready)',
                          value: 'Ready',
                          isSelected: selectedFilter == 'Ready',
                          onTap: () => setOrderFilter(() => selectedFilter = 'Ready'),
                        ),
                        _orderFilterChip(
                          label: 'Preparing',
                          value: 'Preparing',
                          isSelected: selectedFilter == 'Preparing',
                          onTap: () => setOrderFilter(() => selectedFilter = 'Preparing'),
                        ),
                        _orderFilterChip(
                          label: 'Served',
                          value: 'Served',
                          isSelected: selectedFilter == 'Served',
                          onTap: () => setOrderFilter(() => selectedFilter = 'Served'),
                        ),
                        _orderFilterChip(
                          label: 'Unpaid ($unpaid)',
                          value: 'Unpaid',
                          isSelected: selectedFilter == 'Unpaid',
                          onTap: () => setOrderFilter(() => selectedFilter = 'Unpaid'),
                        ),
                        if (qrOrders > 0)
                          _orderFilterChip(
                            label: '📱 QR Orders ($qrOrders)',
                            value: 'QR',
                            isSelected: selectedFilter == 'QR',
                            onTap: () => setOrderFilter(() => selectedFilter = 'QR'),
                          ),
                        _orderFilterChip(
                          label: '🛵 Online / Delivery',
                          value: 'Online',
                          isSelected: selectedFilter == 'Online',
                          onTap: () => setOrderFilter(() => selectedFilter = 'Online'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (filtered.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        vertical: 42,
                        horizontal: 20,
                      ),
                      decoration: BoxDecoration(
                        color: HospitalityColors.surface,
                        borderRadius: BorderRadius.circular(
                          HospitalityRadius.medium,
                        ),
                        border: Border.all(color: HospitalityColors.outline),
                      ),
                      child: Column(
                        children: [
                          const Icon(
                            Icons.receipt_long_outlined,
                            size: 38,
                            color: HospitalityColors.saffron,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No matching orders found',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Text(
                            'Try selecting another filter above.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    )
                  else
                    LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth >= 960) {
                          return _desktopOrdersTable(context, filtered);
                        }
                        final columns = constraints.maxWidth >= 680 ? 2 : 1;
                        const gap = 12.0;
                        final width =
                            (constraints.maxWidth - gap * (columns - 1)) / columns;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: filtered
                              .map(
                                (order) => SizedBox(
                                  width: width,
                                  child: _liveOrderCard(context, order),
                                ),
                              )
                              .toList(),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _desktopOrdersTable(
    BuildContext context,
    List<Map<String, dynamic>> orders,
  ) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 44,
          dataRowMinHeight: 52,
          dataRowMaxHeight: 60,
          columnSpacing: 18,
          headingRowColor: WidgetStateProperty.all(const Color(0xFFF9FAFB)),
          columns: const [
            DataColumn(label: Text('ORDER #', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B7280)))),
            DataColumn(label: Text('TABLE / TYPE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B7280)))),
            DataColumn(label: Text('CUSTOMER', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B7280)))),
            DataColumn(label: Text('ITEMS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B7280)))),
            DataColumn(label: Text('STATUS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B7280)))),
            DataColumn(label: Text('PAYMENT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B7280)))),
            DataColumn(label: Text('AMOUNT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B7280)))),
            DataColumn(label: Text('ACTIONS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF6B7280)))),
          ],
          rows: orders.map((order) {
            final status = '${order['status'] ?? 'Pending'}';
            final payment = '${order['paymentStatus'] ?? 'Unpaid'}';
            final color = _orderStatusColor(status);
            final tableData = order['tableId'];
            final table = tableData is Map
                ? '${tableData['name'] ?? 'Table'}'
                : '${order['orderType'] ?? 'Takeaway'}';
            final agg = '${order['aggregator'] ?? 'Direct'}';
            final customer = '${order['customerName'] ?? ''}'.trim().isEmpty
                ? 'Walk-in Guest'
                : '${order['customerName']}';
            final items = (order['items'] as List? ?? const []).whereType<Map>().toList();
            final itemsText = items.take(2).map((raw) {
              final m = raw['menuItem'];
              final n = m is Map ? '${m['name'] ?? 'Item'}' : '${raw['itemName'] ?? 'Item'}';
              return '${raw['quantity'] ?? 1}× $n';
            }).join(', ');
            final oid = '${order['_id'] ?? ''}';
            return DataRow(
              cells: [
                DataCell(
                  Text(
                    '#${_id(oid)}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontFamily: 'monospace'),
                  ),
                ),
                DataCell(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(table, style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (agg != 'Direct') ...[
                        const SizedBox(width: 6),
                        _orderChip(
                          agg,
                          agg == 'Zomato' ? const Color(0xFFE23744) : const Color(0xFFFC8019),
                        ),
                      ],
                    ],
                  ),
                ),
                DataCell(
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(customer, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                      if ('${order['customerPhone'] ?? ''}'.isNotEmpty)
                        Text('${order['customerPhone']}', style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
                    ],
                  ),
                ),
                DataCell(
                  SizedBox(
                    width: 210,
                    child: Text(
                      items.length > 2 ? '$itemsText +${items.length - 2} more' : itemsText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF374151)),
                    ),
                  ),
                ),
                DataCell(_orderChip(status, color)),
                DataCell(
                  _orderChip(
                    payment,
                    payment == 'Paid'
                        ? const Color(0xFF15803D)
                        : payment == 'Refunded'
                        ? const Color(0xFF6B7280)
                        : const Color(0xFFD97706),
                  ),
                ),
                DataCell(
                  Text(
                    '₹${(order['total'] as num? ?? 0).toStringAsFixed(0)}',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5),
                  ),
                ),
                DataCell(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Print KOT',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.kitchen_rounded, size: 17),
                        onPressed: () => _printOrderSlip(context, oid, isKot: true),
                      ),
                      IconButton(
                        tooltip: payment == 'Paid' ? 'Reprint Duplicate Bill' : 'Print Bill',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.print_rounded, size: 17),
                        onPressed: () => _printOrderSlip(
                          context,
                          oid,
                          isKot: false,
                          reprint: payment == 'Paid',
                        ),
                      ),
                      IconButton(
                        tooltip: 'WhatsApp Bill',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.chat_rounded, size: 17, color: Color(0xFF15803D)),
                        onPressed: () => _sendOrderWhatsApp(context, oid),
                      ),
                      if (payment == 'Paid')
                        IconButton(
                          tooltip: 'Refund Order',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.replay_rounded, size: 17, color: Color(0xFFD92D20)),
                          onPressed: () => _refundOrderDialog(context, order),
                        )
                      else if (order['status'] != 'Cancelled')
                        IconButton(
                          tooltip: 'Split Bill',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.call_split_rounded, size: 17, color: Color(0xFF2563EB)),
                          onPressed: () => _splitOrderDialog(context, order),
                        ),
                      PopupMenuButton<String>(
                        tooltip: 'Change Status',
                        icon: const Icon(Icons.more_vert_rounded, size: 18),
                        onSelected: (v) => _orderStatus(context, order, v),
                        itemBuilder: (_) => const [
                          'Accepted',
                          'Preparing',
                          'Ready',
                          'Served',
                          'Bill Requested',
                          'Cancelled',
                        ].map((s) => PopupMenuItem(value: s, child: Text(s))).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _orderFilterChip({
    required String label,
    required String value,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: isSelected ? HospitalityColors.ink : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isSelected ? HospitalityColors.ink : const Color(0xFFE2E8F0),
          ),
        ),
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              label,
              style: GoogleFonts.dmSans(
                color: isSelected ? Colors.white : const Color(0xFF334155),
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _operationsHero({
    required String title,
    required String subtitle,
    required List<Widget> badges,
  }) {
    final now = DateTime.now();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 4,
                    height: 20,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD92D20),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    title,
                    style: GoogleFonts.inter(
                      color: const Color(0xFF111827),
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.calendar_today_rounded,
                          size: 12,
                          color: Color(0xFF6B7280),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${now.day} ${months[now.month - 1]}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF374151),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Color(0xFF6B7280),
                  fontSize: 12.5,
                ),
              ),
            ],
          ),
          Wrap(spacing: 8, runSpacing: 6, children: badges),
        ],
      ),
    );
  }

  Widget _serviceBadge(String label, int count, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      label + ' ' + count.toString(),
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
    ),
  );

  Widget _liveOrderCard(BuildContext context, Map<String, dynamic> order) {
    final status = (order['status'] ?? 'Pending').toString();
    final payment = (order['paymentStatus'] ?? 'Unpaid').toString();
    final tableData = order['tableId'];
    final table = tableData is Map
        ? (tableData['name'] ?? 'Table').toString()
        : (order['orderType'] ?? 'Takeaway').toString();
    final customer = (order['customerName'] ?? 'Guest').toString();
    final items = (order['items'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final color = _orderStatusColor(status);

    final source = (order['source'] ?? '').toString();
    final userObj = order['userId'];
    final userName = userObj is Map ? (userObj['name'] ?? '').toString() : '';
    final String taker;
    final IconData takerIcon;
    final Color takerColor;

    if (source == 'CustomerQR') {
      taker = 'QR Self-Order';
      takerIcon = Icons.qr_code_2_rounded;
      takerColor = const Color(0xFF2563EB);
    } else if (source == 'CustomerApp') {
      taker = 'Customer App';
      takerIcon = Icons.phone_android_rounded;
      takerColor = const Color(0xFF7C3AED);
    } else if (userName.isNotEmpty) {
      taker = '$userName (${source.isNotEmpty ? source : 'Waiter'})';
      takerIcon = Icons.badge_outlined;
      takerColor = const Color(0xFFD97706);
    } else if (source.isNotEmpty) {
      taker = '$source Order';
      takerIcon = Icons.person_outline_rounded;
      takerColor = const Color(0xFF475569);
    } else {
      taker = 'Staff Order';
      takerIcon = Icons.room_service_rounded;
      takerColor = const Color(0xFF475569);
    }

    final created = DateTime.tryParse(order['createdAt']?.toString() ?? '')?.toLocal();
    final updated = DateTime.tryParse(order['updatedAt']?.toString() ?? '')?.toLocal();
    final now = DateTime.now();
    String timeBadge = '';
    Color timeBadgeColor = const Color(0xFF64748B);

    if (created != null) {
      final elapsedMins = now.difference(created).inMinutes;
      if (['Served', 'Paid'].contains(status)) {
        if (updated != null && updated.isAfter(created)) {
          final totalMins = updated.difference(created).inMinutes;
          timeBadge = 'Delivered in ${totalMins > 0 ? '$totalMins min' : '<1 min'}';
          timeBadgeColor = const Color(0xFF16A34A);
        } else {
          timeBadge = 'Served';
          timeBadgeColor = const Color(0xFF16A34A);
        }
      } else if (status == 'Cancelled') {
        timeBadge = 'Cancelled';
        timeBadgeColor = const Color(0xFFDC2626);
      } else {
        if (elapsedMins < 1) {
          timeBadge = '<1 min';
          timeBadgeColor = const Color(0xFF2563EB);
        } else if (elapsedMins < 20) {
          timeBadge = '$elapsedMins mins elapsed';
          timeBadgeColor = const Color(0xFFD97706);
        } else {
          timeBadge = '⚠️ $elapsedMins mins (Delayed)';
          timeBadgeColor = const Color(0xFFDC2626);
        }
      }
    }

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: RoyalAdminColors.line),
      ),
      child: InkWell(
        onTap: () => _showOrderDetailsSheet(context, order, taker, timeBadge),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: color.withOpacity(.1),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(Icons.receipt_long_rounded, color: color, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          table,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          'Order ' + _id(order['_id']),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Update order status',
                    onSelected: (value) => _orderStatus(context, order, value),
                    itemBuilder: (_) =>
                        [
                              'Accepted',
                              'Preparing',
                              'Ready',
                              'Served',
                              'Bill Requested',
                              'Cancelled',
                            ]
                            .map(
                              (value) =>
                                  PopupMenuItem(value: value, child: Text(value)),
                            )
                            .toList(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    Icon(takerIcon, size: 14, color: takerColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'By: $taker',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF334155),
                        ),
                      ),
                    ),
                    if (timeBadge.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: timeBadgeColor.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              ['Served', 'Paid'].contains(status)
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.schedule_rounded,
                              size: 11,
                              color: timeBadgeColor,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              timeBadge,
                              style: GoogleFonts.dmSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: timeBadgeColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                customer + ' - ' + items.length.toString() + ' line items',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              if (items.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  items
                      .take(2)
                      .map((raw) {
                        final menuItem = raw['menuItem'];
                        final name = menuItem is Map
                            ? (menuItem['name'] ?? 'Menu item')
                            : 'Menu item';
                        return (raw['quantity'] ?? 1).toString() +
                            'x ' +
                            name.toString();
                      })
                      .join(', '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        _orderChip(status, color),
                        _orderChip(
                          payment,
                          payment == 'Paid'
                              ? HospitalityColors.leaf
                              : HospitalityColors.saffron,
                        ),
                        if ('${order['aggregator'] ?? 'Direct'}' != 'Direct')
                          _orderChip(
                            '${order['aggregator']}${'${order['aggregatorOrderId'] ?? ''}'.isNotEmpty ? ' #${order['aggregatorOrderId']}' : ''}',
                            '${order['aggregator']}' == 'Zomato'
                                ? const Color(0xFFE23744)
                                : const Color(0xFFFC8019),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    'Rs ' + (order['total'] ?? 0).toString(),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: HospitalityColors.saffronDark,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _printOrderSlip(
                        context,
                        '${order['_id'] ?? ''}',
                        isKot: true,
                      ),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      ),
                      icon: const Icon(Icons.kitchen_rounded, size: 14),
                      label: const Text('KOT', style: TextStyle(fontSize: 11.5)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _printOrderSlip(
                        context,
                        '${order['_id'] ?? ''}',
                        isKot: false,
                      ),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      ),
                      icon: const Icon(Icons.print_rounded, size: 14),
                      label: const Text('Bill', style: TextStyle(fontSize: 11.5)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _sendOrderWhatsApp(
                        context,
                        '${order['_id'] ?? ''}',
                      ),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: const Color(0xFF15803D),
                        side: const BorderSide(color: Color(0xFF86EFAC)),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      ),
                      icon: const Icon(Icons.chat_rounded, size: 14),
                      label: const Text('WA', style: TextStyle(fontSize: 11.5)),
                    ),
                  ),
                  if (payment == 'Paid') ...[
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: () => _refundOrderDialog(context, order),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        foregroundColor: const Color(0xFFD92D20),
                        side: const BorderSide(color: Color(0xFFFCA5A5)),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      ),
                      child: const Text('Refund', style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showOrderDetailsSheet(
    BuildContext context,
    Map<String, dynamic> order,
    String taker,
    String timeBadge,
  ) {
    HapticFeedback.lightImpact();
    final status = (order['status'] ?? 'Pending').toString();
    final payment = (order['paymentStatus'] ?? 'Unpaid').toString();
    final tableData = order['tableId'];
    final table = tableData is Map
        ? (tableData['name'] ?? 'Table').toString()
        : (order['orderType'] ?? 'Takeaway').toString();
    final customer = (order['customerName'] ?? 'Guest').toString();
    final phone = (order['customerPhone'] ?? '').toString();
    final items = (order['items'] as List? ?? const []).whereType<Map>().toList();
    final color = _orderStatusColor(status);
    final total = (order['total'] ?? 0).toString();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DraggableScrollableSheet(
        initialChildSize: 0.75,
        minChildSize: 0.4,
        maxChildSize: 0.95,
        builder: (_, scrollController) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$table · Order ${_id(order['_id'])}',
                            style: GoogleFonts.inter(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Customer: $customer ${phone.isNotEmpty ? '($phone)' : ''}',
                            style: GoogleFonts.dmSans(
                              fontSize: 13,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.all(18),
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.badge_outlined, size: 16, color: Color(0xFFD97706)),
                              const SizedBox(width: 8),
                              const Text('Taken by:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              const Spacer(),
                              Text(taker, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            children: [
                              const Icon(Icons.timer_outlined, size: 16, color: Color(0xFF2563EB)),
                              const SizedBox(width: 8),
                              const Text('Timing / Status:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              const Spacer(),
                              Text(timeBadge.isNotEmpty ? timeBadge : status, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: color)),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            children: [
                              const Icon(Icons.payments_outlined, size: 16, color: Color(0xFF16A34A)),
                              const SizedBox(width: 8),
                              const Text('Payment:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              const Spacer(),
                              Text(payment, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: payment == 'Paid' ? const Color(0xFF16A34A) : const Color(0xFFD97706))),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Ordered Items (${items.length})',
                      style: GoogleFonts.dmSans(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    ...items.map((raw) {
                      final menuItem = raw['menuItem'];
                      final name = menuItem is Map ? (menuItem['name'] ?? 'Dish') : 'Dish';
                      final qty = raw['quantity'] ?? 1;
                      final price = raw['price'] ?? 0;
                      final itemTotal = (qty as num) * (price as num);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: HospitalityColors.softSaffron,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text('${qty}x', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                name.toString(),
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text('Rs $itemTotal', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                          ],
                        ),
                      );
                    }),
                    const Divider(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Grand Total', style: GoogleFonts.dmSans(fontSize: 16, fontWeight: FontWeight.w800)),
                        Text('Rs $total', style: GoogleFonts.dmSans(fontSize: 18, fontWeight: FontWeight.w800, color: HospitalityColors.saffronDark)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _orderChip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800),
    ),
  );

  Color _orderStatusColor(String status) => switch (status) {
    'Ready' => HospitalityColors.leaf,
    'Preparing' => HospitalityColors.saffron,
    'Cancelled' => HospitalityColors.danger,
    'Served' || 'Paid' => const Color(0xFF3456A4),
    _ => const Color(0xFFC58A1D),
  };

  Widget _menu(BuildContext context, List<Map<String, dynamic>> menu) {
    final available = menu.where((item) => item['isAvailable'] != false).length;
    final drafts = menu
        .where((item) => item['publishStatus'] == 'Draft')
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_writeBlocked) _writeNotice(context),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed: _writeBlocked ? null : () => _editMenuItem(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add menu item'),
            ),
            OutlinedButton.icon(
              onPressed: _writeBlocked ? null : () => _addCategory(context),
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Add category'),
            ),
            PopupMenuButton<String>(
              enabled: !_writeBlocked || branchId != null,
              tooltip: 'Menu tools',
              onSelected: (value) {
                if (value == 'manage') _manageCategories(context);
                if (value == 'sample') _seedSampleHotelMenu(context);
                if (value == 'bulk') _bulkMenuActions(context, menu);
                if (value == 'items') _reorderMenu(context, menu);
                if (value == 'categories') _reorderCategoryList(context);
                if (value == 'history') _menuHistory(context);
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'manage',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.category_outlined),
                    title: Text('Manage categories'),
                  ),
                ),
                const PopupMenuItem(
                  value: 'sample',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.auto_awesome, color: Color(0xFFD92D20)),
                    title: Text('Load hotel sample menu'),
                  ),
                ),
                if (menu.isNotEmpty)
                  const PopupMenuItem(
                    value: 'bulk',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.library_add_check_outlined),
                      title: Text('Bulk actions'),
                    ),
                  ),
                if (menu.length > 1)
                  const PopupMenuItem(
                    value: 'items',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.swap_vert_rounded),
                      title: Text('Order menu items'),
                    ),
                  ),
                const PopupMenuItem(
                  value: 'categories',
                  child: ListTile(
                    dense: true,
                    leading: Icon(Icons.low_priority_rounded),
                    title: Text('Order categories'),
                  ),
                ),
                if (branchId != null)
                  const PopupMenuItem(
                    value: 'history',
                    child: ListTile(
                      dense: true,
                      leading: Icon(Icons.history_rounded),
                      title: Text('Change history'),
                    ),
                  ),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: HospitalityColors.outline),
                  borderRadius: BorderRadius.circular(HospitalityRadius.medium),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.tune_rounded, size: 19),
                    SizedBox(width: 7),
                    Text('Menu tools'),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: HospitalityColors.ink,
            borderRadius: BorderRadius.circular(HospitalityRadius.medium),
          ),
          child: Wrap(
            spacing: 18,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Your menu',
                    style: Theme.of(
                      context,
                    ).textTheme.titleLarge?.copyWith(color: Colors.white),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'What guests see after scanning the table QR.',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: Colors.white70),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  _menuSummaryChip(menu.length.toString() + ' items'),
                  _menuSummaryChip(available.toString() + ' live'),
                  if (drafts > 0)
                    _menuSummaryChip(drafts.toString() + ' drafts'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FutureBuilder<List<Map<String, dynamic>>>(
          future: branchId == null
              ? Future.value(<Map<String, dynamic>>[])
              : RestaurantApi.getCategories(branchId: branchId),
          builder: (context, catSnapshot) {
            final categories = catSnapshot.data ?? [];
            if (categories.isEmpty && catSnapshot.connectionState == ConnectionState.done) {
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFFEDD5)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline, size: 20, color: Color(0xFFC2410C)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Step 1: Click "Add category" (e.g. Starters, Main Course) before adding food items.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF9A3412),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }
            if (categories.isNotEmpty) {
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(HospitalityRadius.medium),
                  border: Border.all(color: HospitalityColors.outline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Categories (${categories.length})',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: Color(0xFF334155),
                          ),
                        ),
                        const Spacer(),
                        InkWell(
                          onTap: () => _manageCategories(context),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.edit_note_rounded, size: 16, color: Color(0xFFD92D20)),
                                SizedBox(width: 4),
                                Text(
                                  'Manage Categories',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFD92D20),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: categories.map((cat) {
                          final name = '${cat['name'] ?? ''}';
                          final count = menu.where((m) {
                            final catId = m['categoryId'] is Map
                                ? m['categoryId']['_id']
                                : m['categoryId'];
                            return '$catId' == '${cat['_id']}';
                          }).length;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              backgroundColor: const Color(0xFFF8FAFC),
                              side: const BorderSide(color: Color(0xFFE2E8F0)),
                              avatar: const Icon(
                                Icons.category_outlined,
                                size: 14,
                                color: Color(0xFF64748B),
                              ),
                              label: Text(
                                '$name ($count)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                              onPressed: () => _manageCategories(context),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              );
            }
            return const SizedBox.shrink();
          },
        ),
        const SizedBox(height: 14),
        if (menu.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
            decoration: BoxDecoration(
              color: HospitalityColors.surface,
              borderRadius: BorderRadius.circular(HospitalityRadius.medium),
              border: Border.all(color: HospitalityColors.outline),
            ),
            child: Column(
              children: [
                const Icon(
                  Icons.restaurant_menu_rounded,
                  size: 36,
                  color: HospitalityColors.saffron,
                ),
                const SizedBox(height: 10),
                Text(
                  'Your menu is empty',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Add your first dish or thali to start taking QR orders.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  onPressed: _writeBlocked ? null : () => _seedSampleHotelMenu(context),
                  icon: const Icon(Icons.auto_awesome, color: Color(0xFFD92D20)),
                  label: const Text('Add Hotel Sample Menu (Thalis, Mithai, Starters, Drinks)'),
                ),
              ],
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1060
                  ? 3
                  : constraints.maxWidth >= 680
                  ? 2
                  : 1;
              final gap = 12.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: menu
                    .map(
                      (item) => SizedBox(
                        width: width,
                        child: _menuFoodCard(context, item),
                      ),
                    )
                    .toList(),
              );
            },
          ),
      ],
    );
  }

  Widget _menuSummaryChip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 11,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  Widget _menuFoodCard(BuildContext context, Map<String, dynamic> item) {
    final image = RestaurantApi.mediaUrl(item['imageUrl'] ?? item['image']);
    final hindi = (item['nameHi'] ?? '').toString().trim();
    final category = item['categoryId'] is Map
        ? (item['categoryId']['name'] ?? 'Uncategorized').toString()
        : 'Uncategorized';
    final available = item['isAvailable'] != false;
    final publish = (item['publishStatus'] ?? 'Published').toString();
    return Container(
      height: 164,
      decoration: BoxDecoration(
        color: HospitalityColors.surface,
        borderRadius: BorderRadius.circular(HospitalityRadius.medium),
        border: Border.all(color: HospitalityColors.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          SizedBox(
            width: 104,
            height: double.infinity,
            child: image.isEmpty
                ? _menuImageFallback(item)
                : Image.network(
                    image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _menuImageFallback(item),
                  ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 7),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          (item['name'] ?? 'Menu item').toString(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Item actions',
                        onSelected: (action) {
                          if (action == 'preview')
                            _previewMenuItem(context, item);
                          if (action == 'edit')
                            _editMenuItem(context, item: item);
                          if (action == 'duplicate')
                            _duplicateMenuItem(context, item);
                          if (action == 'delete')
                            _deleteMenuItem(context, item);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'preview',
                            child: Text('Customer preview'),
                          ),
                          PopupMenuItem(
                            value: 'edit',
                            child: Text('Edit item'),
                          ),
                          PopupMenuItem(
                            value: 'duplicate',
                            child: Text('Duplicate as draft'),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('Delete item'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (hindi.isNotEmpty)
                    Text(
                      hindi,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  Text(
                    category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Rs ' + (item['basePrice'] ?? 0).toString(),
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: HospitalityColors.saffronDark,
                                  ),
                            ),
                            Text(
                              publish +
                                  ' - ' +
                                  (available ? 'Available' : 'Unavailable'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: available
                                        ? HospitalityColors.leaf
                                        : HospitalityColors.danger,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: available,
                        onChanged: _writeBlocked
                            ? null
                            : (value) => _availability(context, item, value),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menuImageFallback(Map<String, dynamic> item) => ColoredBox(
    color: HospitalityColors.softSaffron,
    child: Center(
      child: Icon(
        item['isVeg'] == false ? Icons.set_meal_rounded : Icons.eco_rounded,
        color: HospitalityColors.saffron,
        size: 30,
      ),
    ),
  );

  Future<void> _addCategory(BuildContext context) async {
    final name = TextEditingController();
    final nameHi = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Add category'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Category name (English)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameHi,
              decoration: const InputDecoration(
                labelText: 'Category name (Hindi, optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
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
    );
    if (result != true || name.text.trim().isEmpty || branchId == null) return;
    try {
      await RestaurantApi.createCategory({
        'name': name.text.trim(),
        'nameHi': nameHi.text.trim(),
        'branchId': branchId,
        'isActive': true,
      });
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
      return;
    }
    if (!context.mounted) return;
    _message(context, 'Category added successfully.');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) reload();
    });
  }

  Future<void> _manageCategories(BuildContext context) async {
    if (branchId == null) return;
    final categories = await RestaurantApi.getCategories(branchId: branchId);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Categories'),
        content: SizedBox(
          width: 430,
          child: categories.isEmpty
              ? const Text('No categories yet.')
              : ListView(
                  shrinkWrap: true,
                  children: categories
                      .map(
                        (category) => ListTile(
                          title: Text('${category['name']}'),
                          trailing: Wrap(
                            children: [
                              IconButton(
                                onPressed: () {
                                  Navigator.pop(dialogContext);
                                  _renameCategory(context, category);
                                },
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              IconButton(
                                onPressed: () {
                                  Navigator.pop(dialogContext);
                                  _deleteCategory(context, category);
                                },
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _seedSampleHotelMenu(BuildContext context) async {
    if (branchId == null) return;
    _message(context, 'Adding Hotel Sample Menu with Thalis, Mithai & Dishes...');
    try {
      // 1. Thali Category
      final thaliCat = await RestaurantApi.createCategory({
        'name': 'Special Thali',
        'nameHi': 'विशेष थाली',
        'branchId': branchId,
      });
      await RestaurantApi.createMenuItem({
        'name': 'Maharaja Royal Thali',
        'nameHi': 'महाराजा रॉयल थाली',
        'description':
            'Complete royal meal: 2 Sabzi, Dal Makhani, 4 Butter Roti, Jeera Rice, Gulab Jamun, Papad, Salad.',
        'descriptionHi':
            'सम्पूर्ण शाही भोजन: २ सब्ज़ी, दाल मखनी, ४ बटर रोटी, जीरा राइस, गुलाब जामुन, पापड़, सलाद।',
        'basePrice': 280,
        'categoryId': thaliCat['_id'],
        'branchId': branchId,
        'itemType': 'Thali',
        'isVeg': true,
        'isAvailable': true,
        'thaliConfig': {
          'serviceType': 'Limited',
          'dineInOnly': true,
          'servingDurationMinutes': 60,
          'includedItems': [
            {
              'name': 'Paneer Butter Masala',
              'nameHi': 'पनीर बटर मसाला',
              'quantity': 1,
              'unit': 'Bowl',
              'refillPolicy': 'Limited',
              'refillLimit': 1,
            },
            {
              'name': 'Dal Makhani',
              'nameHi': 'दाल मखनी',
              'quantity': 1,
              'unit': 'Bowl',
              'refillPolicy': 'Unlimited',
            },
            {
              'name': 'Butter Roti',
              'nameHi': 'बटर रोटी',
              'quantity': 4,
              'unit': 'Pcs',
              'refillPolicy': 'Unlimited',
            },
            {
              'name': 'Jeera Rice',
              'nameHi': 'जीरा राइस',
              'quantity': 1,
              'unit': 'Bowl',
              'refillPolicy': 'Unlimited',
            },
            {
              'name': 'Gulab Jamun',
              'nameHi': 'गुलाब जामुन',
              'quantity': 2,
              'unit': 'Pcs',
              'refillPolicy': 'None',
            },
            {
              'name': 'Papad & Salad',
              'nameHi': 'पापड़ और सलाद',
              'quantity': 1,
              'unit': 'Portion',
              'refillPolicy': 'None',
            },
          ],
        },
      });

      // 2. Mithai Category
      final mithaiCat = await RestaurantApi.createCategory({
        'name': 'Mithai & Desserts',
        'nameHi': 'मिठाई और डेज़र्ट',
        'branchId': branchId,
      });
      await RestaurantApi.createMenuItem({
        'name': 'Gulab Jamun (2 Pcs)',
        'nameHi': 'गुलाब जामुन (२ पीस)',
        'description':
            'Warm soft khoya dumplings soaked in fragrant cardamom sugar syrup.',
        'basePrice': 60,
        'categoryId': mithaiCat['_id'],
        'branchId': branchId,
        'itemType': 'Single Item',
        'isVeg': true,
        'isAvailable': true,
      });
      await RestaurantApi.createMenuItem({
        'name': 'Kesar Pista Kulfi',
        'nameHi': 'केसर पिस्ता कुल्फी',
        'description':
            'Traditional rich condensed milk kulfi flavored with saffron and roasted pistachios.',
        'basePrice': 80,
        'categoryId': mithaiCat['_id'],
        'branchId': branchId,
        'itemType': 'Single Item',
        'isVeg': true,
        'isAvailable': true,
      });

      // 3. Starters Category
      final starterCat = await RestaurantApi.createCategory({
        'name': 'Starters & Snacks',
        'nameHi': 'स्टार्टर्स और स्नैक्स',
        'branchId': branchId,
      });
      await RestaurantApi.createMenuItem({
        'name': 'Paneer Tikka',
        'nameHi': 'पनीर टिक्का',
        'description':
            'Clay-oven charred cottage cheese cubes marinated in spiced yogurt.',
        'basePrice': 220,
        'categoryId': starterCat['_id'],
        'branchId': branchId,
        'itemType': 'Single Item',
        'isVeg': true,
        'isAvailable': true,
        'variants': [
          {'name': 'Half Portion', 'price': 130},
          {'name': 'Full Portion', 'price': 220},
        ],
        'modifiers': [
          {'name': 'Extra Green Chutney', 'price': 15},
          {'name': 'Extra Cheese Dip', 'price': 30},
        ],
      });

      // 4. Main Course Category
      final mainCat = await RestaurantApi.createCategory({
        'name': 'Main Course',
        'nameHi': 'मेन कोर्स',
        'branchId': branchId,
      });
      await RestaurantApi.createMenuItem({
        'name': 'Paneer Butter Masala',
        'nameHi': 'पनीर बटर मसाला',
        'description':
            'Rich creamy tomato gravy with soft paneer cubes cooked in pure butter.',
        'basePrice': 240,
        'categoryId': mainCat['_id'],
        'branchId': branchId,
        'itemType': 'Single Item',
        'isVeg': true,
        'isAvailable': true,
      });
      await RestaurantApi.createMenuItem({
        'name': 'Butter Naan',
        'nameHi': 'बटर नान',
        'description':
            'Soft and fluffy tandoori leavened flatbread brushed with butter.',
        'basePrice': 45,
        'categoryId': mainCat['_id'],
        'branchId': branchId,
        'itemType': 'Single Item',
        'isVeg': true,
        'isAvailable': true,
      });

      // 5. Beverages Category
      final drinksCat = await RestaurantApi.createCategory({
        'name': 'Beverages & Drinks',
        'nameHi': 'पेय पदार्थ',
        'branchId': branchId,
      });
      await RestaurantApi.createMenuItem({
        'name': 'Masala Chaas',
        'nameHi': 'मसाला छाछ',
        'description':
            'Refreshing spiced buttermilk with roasted cumin, mint, and rock salt.',
        'basePrice': 30,
        'categoryId': drinksCat['_id'],
        'branchId': branchId,
        'itemType': 'Single Item',
        'isVeg': true,
        'isAvailable': true,
      });
      await RestaurantApi.createMenuItem({
        'name': 'Special Sweet Lassi',
        'nameHi': 'मीठी लस्सी',
        'description':
            'Thick and creamy churned yogurt topped with fresh malai.',
        'basePrice': 60,
        'categoryId': drinksCat['_id'],
        'branchId': branchId,
        'itemType': 'Single Item',
        'isVeg': true,
        'isAvailable': true,
      });

      if (context.mounted) {
        _message(context, '🎉 Hotel Sample Menu Added Successfully!');
        reload();
      }
    } catch (e) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(e));
    }
  }

  Future<void> _renameCategory(
    BuildContext context,
    Map<String, dynamic> category,
  ) async {
    final name = TextEditingController(text: '${category['name'] ?? ''}');
    final nameHi = TextEditingController(text: '${category['nameHi'] ?? ''}');
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit category'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Category name (English) *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameHi,
              decoration: const InputDecoration(
                labelText: 'Category name (Hindi, optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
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
    );
    if (save != true || name.text.trim().isEmpty) return;
    try {
      await RestaurantApi.updateCategory('${category['_id']}', {
        'name': name.text.trim(),
        'nameHi': nameHi.text.trim(),
      });
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<void> _deleteCategory(
    BuildContext context,
    Map<String, dynamic> category,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete category?'),
        content: Text(
          'Delete ${category['name']}? Categories containing menu items cannot be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await RestaurantApi.deleteCategory('${category['_id']}');
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<void> _duplicateMenuItem(
    BuildContext context,
    Map<String, dynamic> item,
  ) async {
    try {
      await RestaurantApi.duplicateMenuItem('${item['_id']}');
      if (context.mounted) {
        _message(
          context,
          '${item['name']} duplicated as an unavailable draft.',
        );
      }
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<void> _bulkMenuActions(
    BuildContext context,
    List<Map<String, dynamic>> menu,
  ) async {
    if (branchId == null) return;
    final selected = <String>{};
    var action = 'publish:Published';
    final apply = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialogState) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 20,
          ),
          title: const Text('Bulk menu actions'),
          content: SizedBox(
            width: 640,
            height: 480,
            child: Column(
              children: [
                DropdownButtonFormField<String>(
                  initialValue: action,
                  decoration: const InputDecoration(labelText: 'Action'),
                  items: const [
                    DropdownMenuItem(
                      value: 'publish:Published',
                      child: Text('Publish selected'),
                    ),
                    DropdownMenuItem(
                      value: 'publish:Draft',
                      child: Text('Move selected to draft'),
                    ),
                    DropdownMenuItem(
                      value: 'availability:true',
                      child: Text('Mark selected available'),
                    ),
                    DropdownMenuItem(
                      value: 'availability:false',
                      child: Text('Mark selected unavailable'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) action = value;
                  },
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: selected.length == menu.length,
                  tristate:
                      selected.isNotEmpty && selected.length != menu.length,
                  onChanged: (checked) => setDialogState(() {
                    selected.clear();
                    if (checked == true) {
                      selected.addAll(menu.map((item) => '${item['_id']}'));
                    }
                  }),
                  title: Text('Select all (${menu.length})'),
                ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    itemCount: menu.length,
                    itemBuilder: (_, index) {
                      final item = menu[index];
                      final id = '${item['_id']}';
                      return CheckboxListTile(
                        value: selected.contains(id),
                        onChanged: (checked) => setDialogState(() {
                          checked == true
                              ? selected.add(id)
                              : selected.remove(id);
                        }),
                        title: Text('${item['name']}'),
                        subtitle: Text(
                          '${item['publishStatus'] ?? 'Published'}',
                        ),
                      );
                    },
                  ),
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
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(dialogContext, true),
              child: Text('Apply to ${selected.length}'),
            ),
          ],
        ),
      ),
    );
    if (apply != true) return;
    final parts = action.split(':');
    final value = parts[0] == 'availability' ? parts[1] == 'true' : parts[1];
    try {
      await RestaurantApi.bulkUpdateMenuItems(
        branchId: branchId!,
        ids: selected.toList(),
        action: parts[0],
        value: value,
      );
      if (context.mounted) _message(context, 'Bulk action completed.');
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<void> _reorderMenu(
    BuildContext context,
    List<Map<String, dynamic>> menu,
  ) async {
    if (branchId == null) return;
    final ordered = menu.map((item) => Map<String, dynamic>.from(item)).toList()
      ..sort(
        (a, b) => ((a['displayOrder'] as num?) ?? 0).compareTo(
          (b['displayOrder'] as num?) ?? 0,
        ),
      );
    final save = await _showOrderingDialog(
      context,
      'Order menu items',
      ordered,
    );
    if (save != true) return;
    try {
      await RestaurantApi.reorderMenuItems(
        branchId!,
        ordered
            .asMap()
            .entries
            .map((entry) => {'id': '${entry.value['_id']}', 'order': entry.key})
            .toList(),
      );
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<void> _reorderCategoryList(BuildContext context) async {
    if (branchId == null) return;
    final categories = await RestaurantApi.getCategories(branchId: branchId);
    if (!context.mounted) return;
    if (categories.length < 2) {
      _message(context, 'Add at least two categories to reorder.');
      return;
    }
    categories.sort(
      (a, b) =>
          ((a['order'] as num?) ?? 0).compareTo((b['order'] as num?) ?? 0),
    );
    final save = await _showOrderingDialog(
      context,
      'Order categories',
      categories,
    );
    if (save != true) return;
    try {
      await RestaurantApi.reorderCategories(
        branchId!,
        categories
            .asMap()
            .entries
            .map((entry) => {'id': '${entry.value['_id']}', 'order': entry.key})
            .toList(),
      );
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<bool?> _showOrderingDialog(
    BuildContext context,
    String title,
    List<Map<String, dynamic>> rows,
  ) => showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (_, setDialogState) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 480,
          height: 470,
          child: ReorderableListView.builder(
            itemCount: rows.length,
            onReorderItem: (oldIndex, newIndex) => setDialogState(() {
              if (newIndex > oldIndex) newIndex--;
              final row = rows.removeAt(oldIndex);
              rows.insert(newIndex, row);
            }),
            itemBuilder: (_, index) => ListTile(
              key: ValueKey('${rows[index]['_id']}'),
              leading: CircleAvatar(child: Text('${index + 1}')),
              title: Text('${rows[index]['name']}'),
              trailing: const Icon(Icons.drag_handle),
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
            child: const Text('Save order'),
          ),
        ],
      ),
    ),
  );

  Future<void> _menuHistory(BuildContext context) async {
    if (branchId == null) return;
    try {
      final history = await RestaurantApi.getMenuHistory(branchId!);
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 20,
          ),
          title: const Text('Menu change history'),
          content: SizedBox(
            width: 620,
            height: 500,
            child: history.isEmpty
                ? const Center(child: Text('No menu changes recorded yet.'))
                : ListView.separated(
                    itemCount: history.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final entry = history[index];
                      final actor = entry['actorId'] is Map
                          ? entry['actorId']['name']
                          : 'Staff';
                      final date = DateTime.tryParse(
                        '${entry['createdAt']}',
                      )?.toLocal();
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.history)),
                        title: Text(
                          '${entry['action']}  -  ${entry['resourceType']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${entry['summary'] ?? ''}\n$actor  -  ${date ?? ''}',
                        ),
                        isThreeLine: true,
                        trailing:
                            entry['before'] == null ||
                                LocalStorage.getRole() != 'Restaurant Admin'
                            ? null
                            : TextButton(
                                onPressed: () async {
                                  Navigator.pop(dialogContext);
                                  await _restoreHistory(context, entry);
                                },
                                child: const Text('Restore'),
                              ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<void> _restoreHistory(
    BuildContext context,
    Map<String, dynamic> entry,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Restore previous menu state?'),
        content: const Text(
          'Current values will remain in history, so this action can be audited.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await RestaurantApi.restoreMenuHistory('${entry['_id']}');
      if (context.mounted) _message(context, 'Previous menu state restored.');
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<void> _previewMenuItem(
    BuildContext context,
    Map<String, dynamic> item,
  ) async {
    final image = RestaurantApi.mediaUrl(item['imageUrl'] ?? item['image']);
    final hindiName = '${item['nameHi'] ?? ''}'.trim();
    final dietary = ((item['dietaryTags'] as List?) ?? const [])
        .map((value) => '$value')
        .toList();
    final allergens = ((item['allergens'] as List?) ?? const [])
        .map((value) => '$value')
        .toList();
    await showDialog<void>(
      context: context,
      builder: (previewContext) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (image.isNotEmpty)
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                    child: Image.network(
                      image,
                      height: 190,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox(
                        height: 120,
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          Chip(
                            label: Text(
                              '${item['publishStatus'] ?? 'Published'}',
                            ),
                          ),
                          if (item['itemType'] != null)
                            Chip(label: Text('${item['itemType']}')),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${item['name'] ?? 'Menu item'}',
                        style: GoogleFonts.inter(
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (hindiName.isNotEmpty)
                        Text(
                          hindiName,
                          style: const TextStyle(color: Colors.black54),
                        ),
                      const SizedBox(height: 8),
                      Text(
                        'Rs ${((item['basePrice'] as num?) ?? 0).toStringAsFixed(0)}',
                        style: const TextStyle(
                          color: Color(0xFF236B4E),
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if ('${item['description'] ?? ''}'.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text('${item['description']}'),
                      ],
                      if (dietary.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: dietary
                              .map((tag) => Chip(label: Text(tag)))
                              .toList(),
                        ),
                      ],
                      if (allergens.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          'Contains: ${allergens.join(', ')}',
                          style: const TextStyle(
                            color: Color(0xFFB42318),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      if (item['publishStatus'] == 'Scheduled' &&
                          item['publishAt'] != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          'Publishes: ${DateTime.tryParse('${item['publishAt']}')?.toLocal() ?? item['publishAt']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () => Navigator.pop(previewContext),
                          child: const Text('Close preview'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _editMenuItem(
    BuildContext context, {
    Map<String, dynamic>? item,
  }) async {
    if (branchId == null) return;
    final categories = await RestaurantApi.getCategories(branchId: branchId);
    if (!context.mounted) return;
    if (categories.isEmpty) {
      _message(context, 'Create a category first.');
      return;
    }
    final name = TextEditingController(text: '${item?['name'] ?? ''}');
    final nameHi = TextEditingController(text: '${item?['nameHi'] ?? ''}');
    final description = TextEditingController(
      text: '${item?['description'] ?? ''}',
    );
    final descriptionHi = TextEditingController(
      text: '${item?['descriptionHi'] ?? ''}',
    );
    final price = TextEditingController(text: '${item?['basePrice'] ?? ''}');
    final tax = TextEditingController(text: '${item?['taxRate'] ?? 5}');
    final discount = TextEditingController(text: '${item?['discount'] ?? 0}');
    final existingAreas = <String, String>{};
    for (final ap in ((item?['areaPrices'] as List?) ?? const []).whereType<Map>()) {
      final k = '${ap['area'] ?? ''}'.trim();
      if (k.isNotEmpty) existingAreas[k.toLowerCase()] = '${ap['price'] ?? ''}';
    }
    final acPrice = TextEditingController(text: existingAreas['ac'] ?? '');
    final terracePrice = TextEditingController(text: existingAreas['terrace'] ?? '');
    final deliveryPrice = TextEditingController(text: existingAreas['delivery'] ?? '');
    final variantItems = <Map<String, dynamic>>[
      ...((item?['variants'] as List?) ?? const []).whereType<Map>().map(
        (entry) => Map<String, dynamic>.from(entry),
      ),
    ];
    final modifierItems = <Map<String, dynamic>>[
      ...((item?['modifiers'] as List?) ?? const []).whereType<Map>().map(
        (entry) => Map<String, dynamic>.from(entry),
      ),
    ];
    var categoryId = item?['categoryId'] is Map
        ? '${item!['categoryId']['_id']}'
        : '${item?['categoryId'] ?? categories.first['_id']}';
    if (!categories.any((category) => '${category['_id']}' == categoryId))
      categoryId = '${categories.first['_id']}';
    var isVeg = item?['isVeg'] != false;
    var isAvailable = item?['isAvailable'] != false;
    const publishStatuses = <String>['Draft', 'Published', 'Scheduled'];
    var publishStatus = '${item?['publishStatus'] ?? 'Published'}';
    if (!publishStatuses.contains(publishStatus)) publishStatus = 'Published';
    DateTime? publishAt = DateTime.tryParse(
      '${item?['publishAt'] ?? ''}',
    )?.toLocal();
    const spiceLevels = <String>['None', 'Mild', 'Medium', 'Hot', 'Extra Hot'];
    const dietaryOptions = <String>[
      'Vegan',
      'Jain',
      'Gluten-Free',
      'Dairy-Free',
      'Nut-Free',
      'High-Protein',
    ];
    const allergenOptions = <String>[
      'Milk',
      'Nuts',
      'Gluten',
      'Soy',
      'Egg',
      'Sesame',
    ];
    var spiceLevel = '${item?['spiceLevel'] ?? 'None'}';
    if (!spiceLevels.contains(spiceLevel)) spiceLevel = 'None';
    final dietaryTags = <String>{
      ...((item?['dietaryTags'] as List?) ?? const []).map((value) => '$value'),
    };
    final allergens = <String>{
      ...((item?['allergens'] as List?) ?? const []).map((value) => '$value'),
    };
    const itemTypes = <String>[
      'Single Item',
      'Combo',
      'Thali',
      'Buffet',
      'Customizable Meal',
    ];
    var itemType = '${item?['itemType'] ?? 'Single Item'}';
    if (!itemTypes.contains(itemType)) itemType = 'Single Item';
    final savedThali = item?['thaliConfig'] is Map
        ? Map<String, dynamic>.from(item!['thaliConfig'] as Map)
        : <String, dynamic>{};
    var serviceType = '${savedThali['serviceType'] ?? 'Limited'}';
    var dineInOnly = savedThali['dineInOnly'] != false;
    final servingDuration = TextEditingController(
      text: '${savedThali['servingDurationMinutes'] ?? 60}',
    );
    final includedItems = <Map<String, dynamic>>[
      ...((savedThali['includedItems'] as List?) ?? const [])
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry)),
    ];
    const weekDays = <String>[
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final schedule = item?['availabilitySchedule'] is Map
        ? Map<String, dynamic>.from(item!['availabilitySchedule'] as Map)
        : <String, dynamic>{};
    final selectedDays = <String>{
      ...((schedule['days'] as List?) ?? const []).map((day) => '$day'),
    };
    final startTime = TextEditingController(
      text: '${schedule['startTime'] ?? ''}',
    );
    final endTime = TextEditingController(text: '${schedule['endTime'] ?? ''}');
    PlatformFile? selectedPhoto;
    Uint8List? selectedPhotoBytes;
    var imageUrl = (item?['imageUrl'] ?? item?['image'] ?? '')
        .toString()
        .trim();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialogState) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 760,
              maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.90,
            ),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 12, 16),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF3E5),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.restaurant_menu_rounded,
                          color: Color(0xFFD92D20),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item == null ? 'Add menu item' : 'Edit menu item',
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'Add details, pricing and availability before publishing.',
                              style: TextStyle(
                                color: Colors.black54,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(dialogContext, false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(
                  child: Scrollbar(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _menuFormHeading(
                            dialogContext,
                            'Basic details',
                            'English and Hindi information shown to guests',
                          ),
                          TextField(
                            controller: name,
                            decoration: const InputDecoration(
                              labelText: 'Item name (English) *',
                              hintText: 'e.g. Paneer Butter Masala',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: nameHi,
                            decoration: const InputDecoration(
                              labelText: 'Item name (Hindi, optional)',
                              hintText: 'उदा. पनीर बटर मसाला',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: description,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Description (English)',
                              hintText: 'Rich creamy gravy with fresh cottage cheese',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: descriptionHi,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Description (Hindi, optional)',
                              hintText: 'स्वादिष्ट और मलाईदार पनीर करी',
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 16),
                          _menuFormHeading(
                            dialogContext,
                            'Food photo',
                            'A clear landscape image works best',
                          ),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF8F1),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: selectedPhotoBytes != null
                                      ? Image.memory(
                                          selectedPhotoBytes!,
                                          width: 64,
                                          height: 64,
                                          fit: BoxFit.cover,
                                        )
                                      : imageUrl.isNotEmpty
                                      ? Image.network(
                                          RestaurantApi.mediaUrl(imageUrl),
                                          width: 64,
                                          height: 64,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              const SizedBox(
                                                width: 64,
                                                height: 64,
                                                child: Icon(
                                                  Icons.broken_image_outlined,
                                                ),
                                              ),
                                        )
                                      : const SizedBox(
                                          width: 64,
                                          height: 64,
                                          child: Icon(
                                            Icons.add_photo_alternate_outlined,
                                          ),
                                        ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Food photo',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        selectedPhoto?.name ??
                                            (imageUrl.isEmpty
                                                ? 'JPEG, PNG or WebP - max 3 MB'
                                                : 'Current photo'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  onPressed: () async {
                                    final file = await FilePicker.pickFile(
                                      type: FileType.custom,
                                      allowedExtensions: const [
                                        'jpg',
                                        'jpeg',
                                        'png',
                                        'webp',
                                      ],
                                    );
                                    if (file == null) return;
                                    final length = await file.length();
                                    if (length > 3 * 1024 * 1024) {
                                      if (dialogContext.mounted) {
                                        _message(
                                          dialogContext,
                                          'Choose an image smaller than 3 MB.',
                                        );
                                      }
                                      return;
                                    }
                                    final bytes = await file.readAsBytes();
                                    setDialogState(() {
                                      selectedPhoto = file;
                                      selectedPhotoBytes = bytes;
                                    });
                                  },
                                  child: Text(
                                    imageUrl.isEmpty ? 'Choose' : 'Replace',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          _menuFormHeading(
                            dialogContext,
                            'Menu setup',
                            'Category, meal type and guest preferences',
                          ),
                          HeadlessSelectField<String>(
                            label: 'Category',
                            prefixIcon: Icons.folder_outlined,
                            value: categoryId,
                            items: categories
                                .map(
                                  (category) => HeadlessSelectItem(
                                    value: '${category['_id']}',
                                    label: '${category['name']}',
                                    subtitle: category['nameHi'] != null ? '${category['nameHi']}' : null,
                                    icon: Icons.category_rounded,
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              setDialogState(() => categoryId = value ?? categoryId);
                            },
                          ),
                          HeadlessSelectField<String>(
                            label: 'Item type',
                            prefixIcon: Icons.dinner_dining_rounded,
                            value: itemType,
                            items: itemTypes
                                .map(
                                  (type) => HeadlessSelectItem(
                                    value: type,
                                    label: type,
                                    subtitle: type == 'Thali' ? 'Multi-dish thali with refill policies' : 'Standard à la carte dish',
                                    icon: type == 'Thali' ? Icons.set_meal_rounded : Icons.restaurant_rounded,
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              setDialogState(() {
                                itemType = value ?? 'Dish';
                              });
                            },
                          ),
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: const Text('Area-wise pricing (AC / Terrace / Delivery)'),
                            subtitle: const Text(
                              'Optional custom price by dining area or delivery',
                            ),
                            children: [
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: acPrice,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'AC Hall (₹)',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: terracePrice,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Terrace (₹)',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: deliveryPrice,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Delivery (₹)',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                            ],
                          ),
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: const Text('Dietary, spice & allergens'),
                            subtitle: const Text(
                              'Optional customer-facing details',
                            ),
                            children: [
                              HeadlessSelectField<String>(
                                label: 'Spice level',
                                prefixIcon: Icons.local_fire_department_rounded,
                                value: spiceLevel,
                                items: spiceLevels
                                    .map(
                                      (level) => HeadlessSelectItem(
                                        value: level,
                                        label: level,
                                        icon: Icons.local_fire_department_rounded,
                                        iconColor: level == 'Mild'
                                            ? const Color(0xFF16A34A)
                                            : level == 'Medium'
                                            ? const Color(0xFFF59E0B)
                                            : const Color(0xFFDC2626),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (value) {
                                  setDialogState(() => spiceLevel = value ?? 'Medium');
                                },
                              ),
                              const SizedBox(height: 12),
                              const Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Dietary tags',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Wrap(
                                  spacing: 7,
                                  runSpacing: 7,
                                  children: dietaryOptions
                                      .map(
                                        (tag) => FilterChip(
                                          label: Text(tag),
                                          selected: dietaryTags.contains(tag),
                                          onSelected: (selected) =>
                                              setDialogState(() {
                                                selected
                                                    ? dietaryTags.add(tag)
                                                    : dietaryTags.remove(tag);
                                              }),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                              const SizedBox(height: 14),
                              const Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Contains allergens',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Select every allergen present in this item.',
                                  style: TextStyle(
                                    color: Colors.black54,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Wrap(
                                  spacing: 7,
                                  runSpacing: 7,
                                  children: allergenOptions
                                      .map(
                                        (allergen) => FilterChip(
                                          label: Text(allergen),
                                          selected: allergens.contains(
                                            allergen,
                                          ),
                                          selectedColor: const Color(
                                            0xFFFFD8D2,
                                          ),
                                          onSelected: (selected) =>
                                              setDialogState(() {
                                                selected
                                                    ? allergens.add(allergen)
                                                    : allergens.remove(
                                                        allergen,
                                                      );
                                              }),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                          ),
                          if (itemType == 'Thali') ...[
                            const SizedBox(height: 14),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFF8F1),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFFFFD8BA),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Thali setup',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  SegmentedButton<String>(
                                    segments: const [
                                      ButtonSegment(
                                        value: 'Limited',
                                        label: Text('Limited'),
                                      ),
                                      ButtonSegment(
                                        value: 'Unlimited',
                                        label: Text('Unlimited'),
                                      ),
                                    ],
                                    selected: {serviceType},
                                    onSelectionChanged: (value) =>
                                        setDialogState(
                                          () => serviceType = value.first,
                                        ),
                                  ),
                                  SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    value: dineInOnly,
                                    onChanged: (value) => setDialogState(
                                      () => dineInOnly = value,
                                    ),
                                    title: const Text('Dine-in only'),
                                    subtitle: const Text(
                                      'Recommended for refill-based thalis',
                                    ),
                                  ),
                                  TextField(
                                    controller: servingDuration,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: 'Serving duration (minutes)',
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'Included dishes',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      TextButton.icon(
                                        onPressed: () async {
                                          final dish = await _editThaliDish(
                                            dialogContext,
                                          );
                                          if (dish != null) {
                                            setDialogState(
                                              () => includedItems.add(dish),
                                            );
                                          }
                                        },
                                        icon: const Icon(Icons.add),
                                        label: const Text('Add dish'),
                                      ),
                                    ],
                                  ),
                                  if (includedItems.isEmpty)
                                    const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 10,
                                      ),
                                      child: Text('Add at least one dish.'),
                                    ),
                                  ...includedItems.asMap().entries.map((entry) {
                                    final dish = entry.value;
                                    final refill =
                                        '${dish['refillPolicy'] ?? 'None'}';
                                    return ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      dense: true,
                                      title: Text(
                                        '${dish['name'] ?? ''}${('${dish['nameHi'] ?? ''}').isEmpty ? '' : '  -  ${dish['nameHi']}'}',
                                      ),
                                      subtitle: Text(
                                        '${dish['quantity']} ${dish['unit']}  -  Refill: $refill${refill == 'Limited' ? ' (${dish['refillLimit']})' : ''}',
                                      ),
                                      trailing: Wrap(
                                        children: [
                                          IconButton(
                                            tooltip: 'Edit dish',
                                            onPressed: () async {
                                              final updated =
                                                  await _editThaliDish(
                                                    dialogContext,
                                                    dish: dish,
                                                  );
                                              if (updated != null) {
                                                setDialogState(
                                                  () =>
                                                      includedItems[entry.key] =
                                                          updated,
                                                );
                                              }
                                            },
                                            icon: const Icon(
                                              Icons.edit_outlined,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Remove dish',
                                            onPressed: () => setDialogState(
                                              () => includedItems.removeAt(
                                                entry.key,
                                              ),
                                            ),
                                            icon: const Icon(
                                              Icons.delete_outline,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: const Text('Availability schedule'),
                            subtitle: const Text(
                              'Uses the branch timezone configured in Settings',
                            ),
                            children: [
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: weekDays
                                      .map(
                                        (day) => FilterChip(
                                          label: Text(day.substring(0, 3)),
                                          selected: selectedDays.contains(day),
                                          onSelected: (selected) =>
                                              setDialogState(() {
                                                selected
                                                    ? selectedDays.add(day)
                                                    : selectedDays.remove(day);
                                              }),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: startTime,
                                      decoration: const InputDecoration(
                                        labelText: 'Start time (HH:mm)',
                                        hintText: '11:00',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextField(
                                      controller: endTime,
                                      decoration: const InputDecoration(
                                        labelText: 'End time (HH:mm)',
                                        hintText: '16:00',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          _menuFormHeading(
                            dialogContext,
                            'Pricing',
                            'Base price, tax and optional discount',
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: price,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Base price *',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextField(
                                  controller: tax,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Tax %',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextField(
                                  controller: discount,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Discount %',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          _menuOptionSection(
                            title: 'Variants',
                            emptyText: 'No variants. Base price will be used.',
                            addLabel: 'Add variant',
                            items: variantItems,
                            onAdd: () async {
                              final value = await _editMenuOption(
                                dialogContext,
                                isVariant: true,
                              );
                              if (value != null) {
                                setDialogState(() => variantItems.add(value));
                              }
                            },
                            onEdit: (index) async {
                              final value = await _editMenuOption(
                                dialogContext,
                                isVariant: true,
                                option: variantItems[index],
                              );
                              if (value != null) {
                                setDialogState(
                                  () => variantItems[index] = value,
                                );
                              }
                            },
                            onDelete: (index) => setDialogState(
                              () => variantItems.removeAt(index),
                            ),
                          ),
                          const SizedBox(height: 12),
                          _menuOptionSection(
                            title: 'Add-ons',
                            emptyText: 'No optional extras added.',
                            addLabel: 'Add add-on',
                            items: modifierItems,
                            onAdd: () async {
                              final value = await _editMenuOption(
                                dialogContext,
                                isVariant: false,
                              );
                              if (value != null) {
                                setDialogState(() => modifierItems.add(value));
                              }
                            },
                            onEdit: (index) async {
                              final value = await _editMenuOption(
                                dialogContext,
                                isVariant: false,
                                option: modifierItems[index],
                              );
                              if (value != null) {
                                setDialogState(
                                  () => modifierItems[index] = value,
                                );
                              }
                            },
                            onDelete: (index) => setDialogState(
                              () => modifierItems.removeAt(index),
                            ),
                          ),
                          SwitchListTile(
                            value: isVeg,
                            onChanged: (value) =>
                                setDialogState(() => isVeg = value),
                            title: const Text('Vegetarian'),
                          ),
                          SwitchListTile(
                            value: isAvailable,
                            onChanged: (value) =>
                                setDialogState(() => isAvailable = value),
                            title: const Text('Available'),
                            subtitle: const Text(
                              'Kitchen can currently prepare this item',
                            ),
                          ),
                          const Divider(),
                          _menuFormHeading(
                            dialogContext,
                            'Publishing',
                            'Control when this item appears on the QR menu',
                          ),
                          HeadlessSelectField<String>(
                            label: 'Customer menu status',
                            prefixIcon: Icons.publish_rounded,
                            value: publishStatus,
                            items: publishStatuses
                                .map(
                                  (status) => HeadlessSelectItem(
                                    value: status,
                                    label: status == 'Published'
                                        ? 'Published (Live on QR Menu)'
                                        : status == 'Hidden'
                                        ? 'Hidden (Out of stock)'
                                        : 'Draft / Scheduled',
                                    subtitle: status == 'Published'
                                        ? 'Visible to all customers scanning table QR'
                                        : 'Will not appear on customer mobile menu',
                                    icon: status == 'Published'
                                        ? Icons.visibility_rounded
                                        : Icons.visibility_off_rounded,
                                    iconColor: status == 'Published'
                                        ? const Color(0xFF16A34A)
                                        : const Color(0xFF64748B),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              setDialogState(() {
                                publishStatus = value ?? 'Published';
                                if (value != 'Scheduled') publishAt = null;
                              });
                            },
                          ),
                          if (publishStatus == 'Scheduled')
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(
                                Icons.schedule,
                                color: Color(0xFFD92D20),
                              ),
                              title: Text(
                                publishAt == null
                                    ? 'Choose publish date and time'
                                    : MaterialLocalizations.of(
                                        dialogContext,
                                      ).formatFullDate(publishAt!),
                              ),
                              subtitle: Text(
                                publishAt == null
                                    ? 'Required - uses an exact time'
                                    : TimeOfDay.fromDateTime(
                                        publishAt!,
                                      ).format(dialogContext),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () async {
                                final initial =
                                    publishAt ??
                                    DateTime.now().add(
                                      const Duration(hours: 1),
                                    );
                                final date = await showDatePicker(
                                  context: dialogContext,
                                  initialDate: initial,
                                  firstDate: DateTime.now(),
                                  lastDate: DateTime.now().add(
                                    const Duration(days: 730),
                                  ),
                                );
                                if (date == null || !dialogContext.mounted)
                                  return;
                                final time = await showTimePicker(
                                  context: dialogContext,
                                  initialTime: TimeOfDay.fromDateTime(initial),
                                );
                                if (time == null) return;
                                setDialogState(() {
                                  publishAt = DateTime(
                                    date.year,
                                    date.month,
                                    date.day,
                                    time.hour,
                                    time.minute,
                                  );
                                });
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('Save item'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (saved != true) return;
    final basePrice = double.tryParse(price.text);
    if (name.text.trim().isEmpty || basePrice == null || basePrice < 0) {
      if (context.mounted) {
        _message(context, 'Enter a valid item name and price.');
      }
      return;
    }
    if (publishStatus == 'Scheduled' &&
        (publishAt == null || !publishAt!.isAfter(DateTime.now()))) {
      if (context.mounted) {
        _message(context, 'Choose a future publish date and time.');
      }
      return;
    }
    if (itemType == 'Thali' && includedItems.isEmpty) {
      if (context.mounted) {
        _message(context, 'Add at least one dish to the thali.');
      }
      return;
    }
    final duration = int.tryParse(servingDuration.text);
    if (itemType == 'Thali' &&
        (duration == null || duration < 10 || duration > 300)) {
      if (context.mounted) {
        _message(context, 'Serving duration must be 10 to 300 minutes.');
      }
      return;
    }
    final timePattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    if ((startTime.text.isNotEmpty && !timePattern.hasMatch(startTime.text)) ||
        (endTime.text.isNotEmpty && !timePattern.hasMatch(endTime.text))) {
      if (context.mounted) {
        _message(context, 'Use HH:mm format for availability time.');
      }
      return;
    }
    if (_hasDuplicateOptionNames(variantItems) ||
        _hasDuplicateOptionNames(modifierItems)) {
      if (context.mounted) {
        _message(context, 'Variant and add-on names must be unique.');
      }
      return;
    }
    if (selectedPhoto != null) {
      try {
        imageUrl = await RestaurantApi.uploadImage(
          selectedPhotoBytes!,
          selectedPhoto!.name,
        );
      } catch (error) {
        if (context.mounted) {
          _message(context, RestaurantApi.messageFor(error));
        }
        return;
      }
    }
    final body = {
      'branchId': branchId,
      'categoryId': categoryId,
      'itemType': itemType,
      'name': name.text.trim(),
      'nameHi': nameHi.text.trim(),
      'description': description.text.trim(),
      'descriptionHi': descriptionHi.text.trim(),
      'imageUrl': imageUrl,
      'basePrice': basePrice,
      'areaPrices': [
        if (double.tryParse(acPrice.text.trim()) != null)
          {'area': 'AC', 'price': double.parse(acPrice.text.trim())},
        if (double.tryParse(terracePrice.text.trim()) != null)
          {'area': 'Terrace', 'price': double.parse(terracePrice.text.trim())},
        if (double.tryParse(deliveryPrice.text.trim()) != null)
          {'area': 'Delivery', 'price': double.parse(deliveryPrice.text.trim())},
      ],
      'taxRate': double.tryParse(tax.text) ?? 0,
      'discount': double.tryParse(discount.text) ?? 0,
      'variants': variantItems,
      'modifiers': modifierItems,
      'isVeg': isVeg,
      'spiceLevel': spiceLevel,
      'dietaryTags': dietaryTags.toList(),
      'allergens': allergens.toList(),
      'isAvailable': isAvailable,
      'publishStatus': publishStatus,
      'publishAt': publishStatus == 'Scheduled'
          ? publishAt!.toUtc().toIso8601String()
          : null,
      'thaliConfig': itemType == 'Thali'
          ? {
              'serviceType': serviceType,
              'dineInOnly': dineInOnly,
              'servingDurationMinutes': duration,
              'includedItems': includedItems,
            }
          : null,
      'availabilitySchedule':
          selectedDays.isEmpty &&
              startTime.text.trim().isEmpty &&
              endTime.text.trim().isEmpty
          ? null
          : {
              'days': selectedDays.toList(),
              'startTime': startTime.text.trim(),
              'endTime': endTime.text.trim(),
            },
    };
    try {
      if (item == null) {
        await RestaurantApi.createMenuItem(body);
      } else {
        await RestaurantApi.updateMenuItem('${item['_id']}', body);
      }
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Widget _menuFormHeading(
    BuildContext context,
    String title,
    String subtitle,
  ) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 10),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 2),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    ),
  );

  Widget _menuOptionSection({
    required String title,
    required String emptyText,
    required String addLabel,
    required List<Map<String, dynamic>> items,
    required VoidCallback onAdd,
    required ValueChanged<int> onEdit,
    required ValueChanged<int> onDelete,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFF8F5FC),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE3D9EE)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(addLabel),
            ),
          ],
        ),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              emptyText,
              style: const TextStyle(color: Colors.black54),
            ),
          )
        else
          ...items.asMap().entries.map((entry) {
            final option = entry.value;
            final hindi = '${option['nameHi'] ?? ''}'.trim();
            return ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                '${option['name'] ?? ''}${hindi.isEmpty ? '' : '  -  $hindi'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: (option['sku']?.toString().trim().isNotEmpty ?? false)
                  ? Text('SKU: ${option['sku']}')
                  : null,
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFFFF1D6),
                child: Text(
                  'Rs ${((option['price'] as num?) ?? 0).toStringAsFixed(0)}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              trailing: Wrap(
                spacing: 0,
                children: [
                  IconButton(
                    tooltip: 'Edit',
                    onPressed: () => onEdit(entry.key),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    onPressed: () => onDelete(entry.key),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            );
          }),
      ],
    ),
  );

  Future<Map<String, dynamic>?> _editMenuOption(
    BuildContext context, {
    required bool isVariant,
    Map<String, dynamic>? option,
  }) async {
    final name = TextEditingController(text: '${option?['name'] ?? ''}');
    final nameHi = TextEditingController(text: '${option?['nameHi'] ?? ''}');
    final price = TextEditingController(text: '${option?['price'] ?? ''}');
    final sku = TextEditingController(text: '${option?['sku'] ?? ''}');
    var errorText = '';
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (optionContext) => StatefulBuilder(
        builder: (_, setOptionState) => AlertDialog(
          title: Text(
            '${option == null ? 'Add' : 'Edit'} ${isVariant ? 'variant' : 'add-on'}',
          ),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    autofocus: true,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Name (English) *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: nameHi,
                    maxLength: 100,
                    decoration: const InputDecoration(
                      labelText: 'Item name (Hindi, optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: price,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: isVariant ? 'Selling price *' : 'Extra price *',
                      prefixText: 'Rs  ',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (isVariant) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: sku,
                      maxLength: 80,
                      decoration: const InputDecoration(
                        labelText: 'SKU (optional)',
                        hintText: 'THALI-LARGE',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  if (errorText.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        errorText,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(optionContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final amount = double.tryParse(price.text);
                if (name.text.trim().isEmpty || amount == null || amount < 0) {
                  setOptionState(() {
                    errorText = 'Enter a valid name and price.';
                  });
                  return;
                }
                Navigator.pop(optionContext, <String, dynamic>{
                  'name': name.text.trim(),
                  'nameHi': nameHi.text.trim(),
                  'price': amount,
                  if (isVariant) 'sku': sku.text.trim(),
                });
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  bool _hasDuplicateOptionNames(List<Map<String, dynamic>> items) {
    final names = items
        .map((entry) => '${entry['name'] ?? ''}'.trim().toLowerCase())
        .where((name) => name.isNotEmpty)
        .toList();
    return names.toSet().length != names.length;
  }

  Future<Map<String, dynamic>?> _editThaliDish(
    BuildContext context, {
    Map<String, dynamic>? dish,
  }) async {
    final name = TextEditingController(text: '${dish?['name'] ?? ''}');
    final nameHi = TextEditingController(text: '${dish?['nameHi'] ?? ''}');
    final quantity = TextEditingController(text: '${dish?['quantity'] ?? 1}');
    final unit = TextEditingController(text: '${dish?['unit'] ?? 'portion'}');
    final refillLimit = TextEditingController(
      text: '${dish?['refillLimit'] ?? 1}',
    );
    final extraPrice = TextEditingController(
      text: '${dish?['extraServingPrice'] ?? 0}',
    );
    var refillPolicy = '${dish?['refillPolicy'] ?? 'None'}';
    var isRequired = dish?['isRequired'] != false;
    var replacementAllowed = dish?['replacementAllowed'] == true;
    var errorText = '';
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dishContext) => StatefulBuilder(
        builder: (_, setDishState) => AlertDialog(
          title: Text(
            dish == null ? 'Add included dish' : 'Edit included dish',
          ),
          content: SizedBox(
            width: 430,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Dish name (English) *',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: nameHi,
                    decoration: const InputDecoration(
                      labelText: 'Item name (Hindi, optional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: quantity,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Quantity',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: unit,
                          decoration: const InputDecoration(
                            labelText: 'Unit',
                            hintText: 'piece / bowl',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  HeadlessSelectField<String>(
                    label: 'Refill Rule',
                    prefixIcon: Icons.repeat_rounded,
                    value: refillPolicy,
                    items: const [
                      HeadlessSelectItem(
                        value: 'None',
                        label: 'None (No Refills)',
                        subtitle: 'Included once with thali',
                        icon: Icons.not_interested_rounded,
                      ),
                      HeadlessSelectItem(
                        value: 'Unlimited',
                        label: 'Unlimited Refill',
                        subtitle: 'Guest can request refills anytime',
                        icon: Icons.all_inclusive_rounded,
                        iconColor: Color(0xFF16A34A),
                      ),
                      HeadlessSelectItem(
                        value: 'Limited',
                        label: 'Limited Refill',
                        subtitle: 'Refill up to specified limit',
                        icon: Icons.repeat_one_rounded,
                        iconColor: Color(0xFFF59E0B),
                      ),
                    ],
                    onChanged: (val) => setDishState(() => refillPolicy = val ?? 'None'),
                  ),
                  if (refillPolicy == 'Limited')
                    TextField(
                      controller: refillLimit,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Maximum refills',
                      ),
                    ),
                  TextField(
                    controller: extraPrice,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Extra serving price',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: isRequired,
                    onChanged: (value) =>
                        setDishState(() => isRequired = value),
                    title: const Text('Required in thali'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: replacementAllowed,
                    onChanged: (value) =>
                        setDishState(() => replacementAllowed = value),
                    title: const Text('Customer may request replacement'),
                  ),
                  if (errorText.isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        errorText,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dishContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final amount = double.tryParse(quantity.text);
                final limit = int.tryParse(refillLimit.text);
                final servingPrice = double.tryParse(extraPrice.text);
                if (name.text.trim().isEmpty ||
                    amount == null ||
                    amount <= 0 ||
                    unit.text.trim().isEmpty ||
                    servingPrice == null ||
                    servingPrice < 0 ||
                    (refillPolicy == 'Limited' &&
                        (limit == null || limit < 1))) {
                  setDishState(() {
                    errorText =
                        'Enter valid dish, quantity and refill details.';
                  });
                  return;
                }
                Navigator.pop(dishContext, <String, dynamic>{
                  'name': name.text.trim(),
                  'nameHi': nameHi.text.trim(),
                  'quantity': amount,
                  'unit': unit.text.trim(),
                  'refillPolicy': refillPolicy,
                  if (refillPolicy == 'Limited') 'refillLimit': limit,
                  'extraServingPrice': servingPrice,
                  'isRequired': isRequired,
                  'replacementAllowed': replacementAllowed,
                });
              },
              child: const Text('Save dish'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _availability(
    BuildContext context,
    Map<String, dynamic> item,
    bool value,
  ) async {
    int? durationHours;
    bool untilNextDay = false;
    if (!value) {
      String choice = '2h';
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (_, setDlg) => AlertDialog(
            title: Text('Mark "${item['name']}" Out of Stock'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Choose when this item should automatically turn back ON:',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ('2h', '2 Hours'),
                    ('4h', '4 Hours'),
                    ('24h', '24 Hours'),
                    ('next', 'Next Business Day'),
                    ('manual', 'Until I turn ON'),
                  ].map((opt) {
                    final sel = choice == opt.$1;
                    return ChoiceChip(
                      label: Text(opt.$2),
                      selected: sel,
                      selectedColor: const Color(0xFFD92D20),
                      labelStyle: TextStyle(
                        color: sel ? Colors.white : const Color(0xFF1F2937),
                        fontWeight: FontWeight.w700,
                      ),
                      onSelected: (_) => setDlg(() => choice = opt.$1),
                    );
                  }).toList(),
                ),
              ],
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
                child: const Text('Save Changes'),
              ),
            ],
          ),
        ),
      );
      if (ok != true) return;
      if (choice == '2h') durationHours = 2;
      if (choice == '4h') durationHours = 4;
      if (choice == '24h') durationHours = 24;
      if (choice == 'next') untilNextDay = true;
    }
    try {
      await RestaurantApi.setMenuItemAvailability(
        '${item['_id']}',
        value,
        durationHours: durationHours,
        untilNextDay: untilNextDay,
      );
      reload();
      if (context.mounted) {
        _message(
          context,
          value
              ? '${item['name']} is now IN STOCK.'
              : '${item['name']} marked Out of Stock${durationHours != null ? ' for ${durationHours}h' : untilNextDay ? ' until next business day' : ''}.',
        );
      }
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<void> _deleteMenuItem(
    BuildContext context,
    Map<String, dynamic> item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete menu item?'),
        content: Text('${item['name']} will be removed from this branch.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await RestaurantApi.deleteMenuItem('${item['_id']}');
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Widget _tables(
    BuildContext context,
    List<Map<String, dynamic>> tables,
    List<Map<String, dynamic>> orders,
  ) {
    final runningTotals = <String, double>{};
    final runningOrdersByTable = <String, List<Map<String, dynamic>>>{};
    final oldestOrderTimeByTable = <String, DateTime>{};
    final billRequestedTables = <String>{};

    for (final o in orders) {
      if (o['paymentStatus'] == 'Paid' || o['status'] == 'Cancelled') continue;
      final tid = o['tableId'] is Map
          ? '${o['tableId']['_id'] ?? ''}'
          : '${o['tableId'] ?? ''}';
      if (tid.isEmpty) continue;
      runningTotals[tid] =
          (runningTotals[tid] ?? 0) + ((o['total'] as num?)?.toDouble() ?? 0);
      runningOrdersByTable.putIfAbsent(tid, () => []).add(o);
      if (o['status'] == 'Bill Requested' || o['status'] == 'Served') {
        billRequestedTables.add(tid);
      }
      final created = DateTime.tryParse('${o['createdAt'] ?? ''}')?.toLocal();
      if (created != null) {
        final prev = oldestOrderTimeByTable[tid];
        if (prev == null || created.isBefore(prev)) {
          oldestOrderTimeByTable[tid] = created;
        }
      }
    }

    final available = tables
        .where((table) => table['status'] == 'Available')
        .length;
    final occupied = tables
        .where((table) => table['status'] == 'Occupied')
        .length;
    final cleaning = tables
        .where((table) => table['status'] == 'Cleaning')
        .length;
    final reserved = tables
        .where((table) => table['status'] == 'Reserved')
        .length;
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    // Group tables by section/area (Petpooja-style: AC, Terrace, Main Hall, etc.)
    final sections = <String, List<Map<String, dynamic>>>{};
    for (final t in tables) {
      final sec = '${t['section'] ?? ''}'.trim();
      final key = sec.isEmpty ? 'Main Hall' : sec;
      sections.putIfAbsent(key, () => []).add(t);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isWide)
          _operationsHero(
            title: 'Dining floor',
            subtitle: 'Manage tables, readiness and QR ordering.',
            badges: [
              _floorBadge('Available', available, const Color(0xFF62C58B)),
              _floorBadge('Occupied', occupied, HospitalityColors.turmeric),
              _floorBadge('Cleaning', cleaning, const Color(0xFFFF9C8F)),
            ],
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            isWide ? 0 : 14,
            isWide ? 0 : 12,
            isWide ? 0 : 14,
            28,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Table View',
                          style: GoogleFonts.dmSans(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF111827),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFD92D20),
                            foregroundColor: Colors.white,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          onPressed: _writeBlocked
                              ? null
                              : () => _editTable(context),
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: const Text(
                            'Add Table',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            foregroundColor: const Color(0xFF7C3AED),
                            side: const BorderSide(color: Color(0xFFC4B5FD)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                          onPressed: () =>
                              _openReservationsDialog(context, tables),
                          icon: const Icon(Icons.event_seat_rounded, size: 16),
                          label: const Text(
                            'Reservations',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (onOpenTablePos != null) ...[
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFB42318),
                              foregroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(7),
                              ),
                            ),
                            onPressed: () => onOpenTablePos!('__delivery__'),
                            icon: const Icon(
                              Icons.delivery_dining_rounded,
                              size: 16,
                            ),
                            label: const Text(
                              'Delivery',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF1F2937),
                              foregroundColor: Colors.white,
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(7),
                              ),
                            ),
                            onPressed: () => onOpenTablePos!('__pickup__'),
                            icon: const Icon(
                              Icons.shopping_bag_outlined,
                              size: 16,
                            ),
                            label: const Text(
                              'Pick Up',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 16,
                      runSpacing: 6,
                      children: [
                        _tableLegendDot(
                          'Blank Table ($available)',
                          const Color(0xFFE5E7EB),
                          const Color(0xFF6B7280),
                        ),
                        _tableLegendDot(
                          'Running Table ($occupied)',
                          const Color(0xFFFDE047),
                          const Color(0xFF854D0E),
                        ),
                        _tableLegendDot(
                          'Bill / Ready (${billRequestedTables.length})',
                          const Color(0xFF86EFAC),
                          const Color(0xFF166534),
                        ),
                        _tableLegendDot(
                          'Reserved ($reserved)',
                          const Color(0xFFE9D5FF),
                          const Color(0xFF6B21A8),
                        ),
                        _tableLegendDot(
                          'Cleaning ($cleaning)',
                          const Color(0xFFBFDBFE),
                          const Color(0xFF1E40AF),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_writeBlocked) ...[
                const SizedBox(height: 12),
                _writeNotice(context),
              ],
              const SizedBox(height: 16),
              if (tables.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    vertical: 42,
                    horizontal: 20,
                  ),
                  decoration: BoxDecoration(
                    color: HospitalityColors.surface,
                    borderRadius: BorderRadius.circular(
                      HospitalityRadius.medium,
                    ),
                    border: Border.all(color: HospitalityColors.outline),
                  ),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.table_restaurant_outlined,
                        size: 38,
                        color: Color(0xFFD92D20),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'No tables added',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        'Add a table to generate its secure customer QR.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                )
              else
                for (final entry in sections.entries) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10, top: 4),
                    child: Row(
                      children: [
                        Text(
                          entry.key,
                          style: GoogleFonts.dmSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF374151),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '${entry.value.length}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF6B7280),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Divider(color: Color(0xFFE5E7EB), height: 1),
                        ),
                      ],
                    ),
                  ),
                  LayoutBuilder(
                    builder: (_, box) {
                      final isPhone = box.maxWidth < 520;
                      final gap = isPhone ? 8.0 : 10.0;
                      final tileWidth = isPhone
                          ? (box.maxWidth - gap * 2) / 3
                          : 132.0;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: entry.value.map((table) {
                          final tid = '${table['_id'] ?? ''}';
                          return _petpoojaTableTile(
                            context,
                            table,
                            tileWidth: tileWidth,
                            allTables: tables,
                            runningTotal: runningTotals[tid] ?? 0,
                            runningOrders: runningOrdersByTable[tid] ?? const [],
                            oldestOrderAt: oldestOrderTimeByTable[tid],
                            isBillReady: billRequestedTables.contains(tid),
                          );
                        }).toList(),
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _tableLegendDot(String label, Color dotColor, Color textColor) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 11,
        height: 11,
        decoration: BoxDecoration(
          color: dotColor,
          shape: BoxShape.circle,
          border: Border.all(color: textColor.withValues(alpha: .35)),
        ),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF4B5563),
        ),
      ),
    ],
  );

  Widget _petpoojaTableTile(
    BuildContext context,
    Map<String, dynamic> table, {
    double tileWidth = 132,
    required List<Map<String, dynamic>> allTables,
    required double runningTotal,
    required List<Map<String, dynamic>> runningOrders,
    required DateTime? oldestOrderAt,
    required bool isBillReady,
  }) {
    final tid = '${table['_id'] ?? ''}';
    final name = '${table['name'] ?? 'Table'}';
    final status = '${table['status'] ?? 'Available'}';
    final isRunning = runningOrders.isNotEmpty || status == 'Occupied';
    final isCleaning = !isRunning && status == 'Cleaning';
    final isReserved = !isRunning && status == 'Reserved';
    final elapsedMins = oldestOrderAt != null
        ? DateTime.now().difference(oldestOrderAt).inMinutes.clamp(0, 999)
        : 0;

    final Color bgColor;
    final Color borderColor;
    final Color titleColor;
    if (isRunning && isBillReady) {
      bgColor = const Color(0xFFDCFCE7);
      borderColor = const Color(0xFF4ADE80);
      titleColor = const Color(0xFF14532D);
    } else if (isRunning) {
      bgColor = const Color(0xFFFEF08A);
      borderColor = const Color(0xFFEAB308);
      titleColor = const Color(0xFF713F12);
    } else if (isReserved) {
      bgColor = const Color(0xFFF3E8FF);
      borderColor = const Color(0xFFA855F7);
      titleColor = const Color(0xFF581C87);
    } else if (isCleaning) {
      bgColor = const Color(0xFFDBEAFE);
      borderColor = const Color(0xFF60A5FA);
      titleColor = const Color(0xFF1E3A8A);
    } else {
      bgColor = const Color(0xFFF3F4F6);
      borderColor = const Color(0xFFD1D5DB);
      titleColor = const Color(0xFF374151);
    }

    return SizedBox(
      width: tileWidth,
      height: tileWidth < 120 ? 96 : 102,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: borderColor, width: isRunning ? 1.4 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            if (isCleaning) {
              _tableStatus(context, table, 'Available');
            } else if (onOpenTablePos != null) {
              onOpenTablePos!(tid);
            }
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    if (isRunning)
                      Text(
                        '${elapsedMins}m',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: titleColor,
                        ),
                      )
                    else
                      Text(
                        '${table['capacity'] ?? 4}p',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    const Spacer(),
                    SizedBox(
                      width: 22,
                      height: 22,
                      child: PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        iconSize: 16,
                        icon: Icon(
                          Icons.more_vert_rounded,
                          size: 15,
                          color: titleColor.withValues(alpha: .75),
                        ),
                        onSelected: (v) {
                          if (v == 'pos' && onOpenTablePos != null) {
                            onOpenTablePos!(tid);
                          } else if (v == 'qr') {
                            _openTableQr(context, table);
                          } else if (v == 'shift') {
                            _transferTableDialog(context, table, allTables);
                          } else if (v == 'merge') {
                            _mergeTablesDialog(context, table, allTables);
                          } else if (v == 'edit') {
                            _editTable(context, table: table);
                          } else if (v == 'delete') {
                            _deleteTableConfirm(context, table);
                          } else if (v == 'available') {
                            _tableStatus(context, table, 'Available');
                          } else if (v == 'cleaning') {
                            _tableStatus(context, table, 'Cleaning');
                          }
                        },
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'pos',
                            child: Text('Open in POS'),
                          ),
                          const PopupMenuItem(
                            value: 'qr',
                            child: Text('Table QR Code'),
                          ),
                          if (isRunning) ...[
                            const PopupMenuItem(
                              value: 'shift',
                              child: Text('Shift Table'),
                            ),
                            const PopupMenuItem(
                              value: 'merge',
                              child: Text('Merge Another Table Here'),
                            ),
                          ],
                          const PopupMenuItem(
                            value: 'available',
                            child: Text('Mark Available'),
                          ),
                          const PopupMenuItem(
                            value: 'cleaning',
                            child: Text('Mark Cleaning'),
                          ),
                          const PopupMenuItem(
                            value: 'edit',
                            child: Text('Edit Table'),
                          ),
                          if (!isRunning)
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text(
                                'Delete Table',
                                style: TextStyle(color: Color(0xFFD92D20)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                Column(
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: titleColor,
                      ),
                    ),
                    if (isRunning && runningTotal > 0)
                      Text(
                        '₹${runningTotal.toStringAsFixed(0)}',
                        style: GoogleFonts.dmSans(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: titleColor,
                        ),
                      )
                    else if (isCleaning)
                      Text(
                        'Tap to clean',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (isRunning && runningOrders.isNotEmpty) ...[
                      _miniTileIcon(
                        tooltip: 'Print Bill',
                        icon: Icons.print_rounded,
                        color: titleColor,
                        onTap: () => _printOrderSlip(
                          context,
                          '${runningOrders.last['_id'] ?? ''}',
                          isKot: false,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _miniTileIcon(
                        tooltip: 'Settle & Free Table',
                        icon: Icons.currency_rupee_rounded,
                        color: const Color(0xFFD92D20),
                        onTap: () => _quickSettleFromTable(
                          context,
                          table,
                          runningOrders,
                          runningTotal,
                        ),
                      ),
                    ] else
                      _miniTileIcon(
                        tooltip: 'Show Table QR',
                        icon: Icons.qr_code_2_rounded,
                        color: const Color(0xFF6B7280),
                        onTap: () => _openTableQr(context, table),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniTileIcon({
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) => Tooltip(
    message: tooltip,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .85),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(icon, size: 14, color: color),
      ),
    ),
  );

  Future<void> _quickSettleFromTable(
    BuildContext context,
    Map<String, dynamic> table,
    List<Map<String, dynamic>> running,
    double runningTotal,
  ) async {
    String method = 'Cash';
    final paidCtrl = TextEditingController(
      text: runningTotal.toStringAsFixed(0),
    );
    final cashSplitCtrl = TextEditingController();
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) {
          final paid = double.tryParse(paidCtrl.text) ?? 0;
          final change = (paid - runningTotal).clamp(0, double.infinity);
          return AlertDialog(
            title: Text(
              'Settle & Save · ${table['name']} (₹${runningTotal.toStringAsFixed(0)})',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: ['Cash', 'UPI', 'Card', 'Split', 'Credit'].map((m) {
                      final sel = method == m;
                      return ChoiceChip(
                        label: Text(m == 'Split' ? 'Part (Cash+UPI)' : m),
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
                    const SizedBox(height: 12),
                    TextField(
                      controller: paidCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setDlg(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Customer Paid (₹)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Return to Customer: ₹${change.toStringAsFixed(0)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF15803D),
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
                        labelText: 'Cash Amount (₹)',
                        helperText:
                            'UPI Balance: ₹${(runningTotal - (double.tryParse(cashSplitCtrl.text) ?? 0)).clamp(0, runningTotal).toStringAsFixed(0)}',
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
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, 'save_print'),
                child: const Text('Save & Print'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF15803D),
                  side: const BorderSide(color: Color(0xFF15803D)),
                ),
                onPressed: () => Navigator.pop(ctx, 'save_whatsapp'),
                icon: const Icon(Icons.chat_rounded, size: 16),
                label: const Text('Save & WhatsApp'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD92D20),
                ),
                onPressed: () => Navigator.pop(ctx, 'save'),
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );
    final cashSplit = double.tryParse(cashSplitCtrl.text) ?? 0;
    paidCtrl.dispose();
    cashSplitCtrl.dispose();
    if (res == null) return;
    try {
      String? lastId;
      double remainingCash = cashSplit.clamp(0, runningTotal);
      for (final o in running) {
        final oid = '${o['_id'] ?? ''}';
        if (oid.isEmpty) continue;
        lastId = oid;
        final oTotal = (o['total'] as num? ?? 0).toDouble();
        Map<String, dynamic> payload;
        if (method == 'Split') {
          if (remainingCash >= oTotal - 0.005) {
            payload = {'paymentMethod': 'Cash'};
            remainingCash = (remainingCash - oTotal).clamp(0, runningTotal);
          } else if (remainingCash <= 0.005) {
            payload = {'paymentMethod': 'UPI'};
          } else {
            final cashPart = double.parse(remainingCash.toStringAsFixed(2));
            final upiPart = double.parse((oTotal - cashPart).toStringAsFixed(2));
            payload = {
              'paymentMethod': 'Split',
              'splitPayments': [
                {'paymentMethod': 'Cash', 'amount': cashPart},
                {'paymentMethod': 'UPI', 'amount': upiPart},
              ],
            };
            remainingCash = 0;
          }
        } else {
          payload = {'paymentMethod': method};
        }
        await RestaurantApi.createBill(oid, payload);
      }
      await RestaurantApi.updateTableStatus('${table['_id']}', 'Available');
      reload();
      if (context.mounted) {
        if (res == 'save_whatsapp' && lastId != null) {
          _message(context, '${table['name']} settled ($method). Opening WhatsApp bill...');
          await _sendOrderWhatsApp(context, lastId);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              backgroundColor: const Color(0xFF15803D),
              duration: const Duration(seconds: 7),
              content: Text('${table['name']} settled ($method) & freed.'),
              action: lastId == null
                  ? null
                  : SnackBarAction(
                      label: 'Send WhatsApp Bill',
                      textColor: Colors.white,
                      onPressed: () => _sendOrderWhatsApp(context, lastId!),
                    ),
            ),
          );
          if (res == 'save_print' && lastId != null) {
            await _printOrderSlip(context, lastId, isKot: false);
          }
        }
      }
    } catch (e) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(e));
    }
  }

  Widget _floorBadge(String label, int value, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      label + ' ' + value.toString(),
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800),
    ),
  );

  Widget _tableSummaryCard(
    double width,
    String label,
    String value,
    IconData icon,
    Color accent,
  ) => Container(
    width: width,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE2E8F0)),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.025),
          blurRadius: 8,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.10),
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
                  color: const Color(0xFF64748B),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                value,
                style: GoogleFonts.dmSans(
                  color: const Color(0xFF0F172A),
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _tableVisualCard(
    BuildContext context,
    Map<String, dynamic> table, {
    List<Map<String, dynamic>> allTables = const [],
    double runningTotal = 0,
  }) {
    final id = '${table['_id'] ?? ''}';
    final name = (table['name'] ?? 'Table').toString();
    final status = (table['status'] ?? 'Available').toString();
    final qrActive = table['qrTokenActive'] != false;
    final color = _tableStatusColor(status);
    final circular = table['shape'] == 'Circle';
    final hasRunningBill = runningTotal > 0;
    final tileBg = status == 'Occupied' || hasRunningBill
        ? const Color(0xFFEFF6FF)
        : status == 'Cleaning'
        ? const Color(0xFFFEF2F2)
        : status == 'Reserved'
        ? const Color(0xFFFFFBEB)
        : Colors.white;
    return MouseRegion(
      cursor: onOpenTablePos != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onOpenTablePos != null && id.isNotEmpty
            ? () => onOpenTablePos!(id)
            : null,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: tileBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: status == 'Available' && !hasRunningBill
                  ? const Color(0xFFE5E7EB)
                  : color.withValues(alpha: 0.45),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(height: 4, width: double.infinity, color: color),
              Padding(
                padding: const EdgeInsets.all(15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.12),
                            shape: circular
                                ? BoxShape.circle
                                : BoxShape.rectangle,
                            borderRadius: circular
                                ? null
                                : BorderRadius.circular(12),
                            border: Border.all(
                              color: color.withValues(alpha: 0.45),
                              width: 1.4,
                            ),
                          ),
                          child: Icon(
                            Icons.table_restaurant_rounded,
                            color: color,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.dmSans(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: const Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  const Icon(
                                    Icons.chair_alt_rounded,
                                    size: 13,
                                    color: Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    hasRunningBill
                                        ? '₹${runningTotal.toStringAsFixed(0)} running'
                                        : '${table['capacity'] ?? 4} Seater',
                                    style: GoogleFonts.dmSans(
                                      fontSize: 12.5,
                                      fontWeight: hasRunningBill
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: hasRunningBill
                                          ? const Color(0xFFD92D20)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'Table actions',
                          onSelected: (action) {
                            if (action == 'transfer') {
                              _transferTableDialog(context, table, allTables);
                            } else {
                              _tableAction(context, table, action);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'transfer',
                              child: Text('Shift / Transfer table →'),
                            ),
                            PopupMenuDivider(),
                            PopupMenuItem(
                              value: 'Available',
                              child: Text('Mark available'),
                            ),
                            PopupMenuItem(
                              value: 'Occupied',
                              child: Text('Mark occupied'),
                            ),
                            PopupMenuItem(
                              value: 'Reserved',
                              child: Text('Mark reserved'),
                            ),
                            PopupMenuItem(
                              value: 'Cleaning',
                              child: Text('Mark cleaning'),
                            ),
                            PopupMenuDivider(),
                            PopupMenuItem(
                              value: 'edit',
                              child: Text('Edit table'),
                            ),
                            PopupMenuItem(
                              value: 'qr',
                              child: Text('Generate new QR'),
                            ),
                            PopupMenuItem(
                              value: 'toggleQr',
                              child: Text('Activate / deactivate QR'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete table'),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: _tableStateChip(status, color)),
                        const SizedBox(width: 6),
                        _tableStateChip(
                          qrActive ? 'QR Active' : 'QR Paused',
                          qrActive
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFDC2626),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: hasRunningBill
                                  ? const Color(0xFFD92D20)
                                  : const Color(0xFF0F172A),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            onPressed: onOpenTablePos != null && id.isNotEmpty
                                ? () => onOpenTablePos!(id)
                                : null,
                            icon: Icon(
                              hasRunningBill
                                  ? Icons.receipt_long_rounded
                                  : Icons.add_shopping_cart_rounded,
                              size: 16,
                            ),
                            label: Text(
                              hasRunningBill ? 'Open Bill' : 'Take Order',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          style: IconButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFE2E8F0)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                          ),
                          tooltip: 'View Table QR Code',
                          onPressed: () {
                            final rawToken = '${table['qrToken'] ?? ''}'.trim();
                            final token = rawToken.isNotEmpty
                                ? rawToken
                                : '${table['_id'] ?? table['name'] ?? ''}'
                                      .trim();
                            _showQr(context, name, token);
                          },
                          icon: const Icon(
                            Icons.qr_code_2_rounded,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _transferTableDialog(
    BuildContext context,
    Map<String, dynamic> sourceTable,
    List<Map<String, dynamic>> allTables,
  ) async {
    final sourceId = '${sourceTable['_id'] ?? ''}';
    final sourceName = '${sourceTable['name'] ?? 'Table'}';
    final candidates = allTables
        .where((t) => '${t['_id']}' != sourceId)
        .toList();
    if (candidates.isEmpty) {
      _message(context, 'Add another table first to shift orders.');
      return;
    }
    String? targetId = '${candidates.first['_id']}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (_, setDlg) => AlertDialog(
          title: Text('Shift / Transfer $sourceName'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Move all running unpaid orders & active session from $sourceName to:',
                style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: targetId,
                decoration: const InputDecoration(
                  labelText: 'Destination Table',
                  border: OutlineInputBorder(),
                ),
                items: candidates
                    .map(
                      (t) => DropdownMenuItem<String>(
                        value: '${t['_id']}',
                        child: Text(
                          '${t['name'] ?? 'Table'} (${t['status'] ?? 'Available'})',
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setDlg(() => targetId = v),
              ),
            ],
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
              child: const Text('Transfer Now'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || targetId == null || !context.mounted) return;
    try {
      final res = await RestaurantApi.transferTable(sourceId, targetId!);
      reload();
      if (context.mounted) {
        _message(
          context,
          res['message']?.toString() ?? 'Table shifted successfully.',
        );
      }
    } catch (e) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(e));
    }
  }

  Widget _tableStateChip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      label,
      textAlign: TextAlign.center,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800),
    ),
  );

  Color _tableStatusColor(String status) => switch (status) {
    'Occupied' => HospitalityColors.saffron,
    'Reserved' => const Color(0xFF7546A8),
    'Cleaning' => const Color(0xFF3456A4),
    _ => HospitalityColors.leaf,
  };

  Future<void> _tableAction(
    BuildContext context,
    Map<String, dynamic> table,
    String action,
  ) async {
    if (['Available', 'Occupied', 'Reserved', 'Cleaning'].contains(action)) {
      await _tableStatus(context, table, action);
      return;
    }
    if (action == 'edit') {
      await _editTable(context, table: table);
      return;
    }
    if (action == 'qr') {
      await _rotateQr(context, table);
      return;
    }
    if (action == 'toggleQr') {
      try {
        await RestaurantApi.setTableQrActive(
          '${table['_id']}',
          table['qrTokenActive'] == false,
        );
        reload();
      } catch (error) {
        if (context.mounted) _message(context, RestaurantApi.messageFor(error));
      }
      return;
    }
    if (action == 'delete') await _deleteTable(context, table);
  }

  Future<void> _openTableQr(BuildContext context, Map<String, dynamic> table) {
    final rawToken = '${table['qrToken'] ?? ''}'.trim();
    final token = rawToken.isNotEmpty
        ? rawToken
        : '${table['_id'] ?? table['name'] ?? ''}'.trim();
    return _showQr(context, '${table['name'] ?? 'Table'}', token);
  }

  Future<void> _editTable(
    BuildContext context, {
    Map<String, dynamic>? table,
  }) async {
    if (branchId == null) return;
    final name = TextEditingController(text: '${table?['name'] ?? ''}');
    final capacity = TextEditingController(text: '${table?['capacity'] ?? 4}');
    final section = TextEditingController(
      text: '${table?['section'] ?? ''}'.trim().isEmpty
          ? 'Main Hall'
          : '${table?['section']}'.trim(),
    );
    var shape = '${table?['shape'] ?? 'Rectangle'}';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialogState) => AlertDialog(
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 20,
          ),
          title: Text(table == null ? 'Add table' : 'Edit table'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(
                      labelText: 'Table name / number *',
                      hintText: 'e.g. Table 1 or AC-01',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: section,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Area / Section',
                      hintText: 'Main Hall, AC Room, Terrace...',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: const [
                      'Main Hall',
                      'AC Room',
                      'Terrace',
                      'Family Room',
                      'Garden',
                    ].map((area) {
                      final selected = section.text.trim() == area;
                      return ChoiceChip(
                        label: Text(area, style: const TextStyle(fontSize: 11.5)),
                        selected: selected,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setDialogState(() {
                          section.text = area;
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: capacity,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Capacity (Seats) *',
                      hintText: '4',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  HeadlessSelectField<String>(
                    label: 'Table Shape',
                    prefixIcon: Icons.crop_din_rounded,
                    value: shape,
                    items: const [
                      HeadlessSelectItem(
                        value: 'Rectangle',
                        label: 'Rectangle (Standard 4-6 Seats)',
                        icon: Icons.crop_landscape_rounded,
                      ),
                      HeadlessSelectItem(
                        value: 'Circle',
                        label: 'Round Table (Family / Banquet)',
                        icon: Icons.circle_outlined,
                      ),
                    ],
                    onChanged: (value) {
                      setDialogState(() => shape = value ?? 'Rectangle');
                    },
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
    if (saved != true) return;
    final seats = int.tryParse(capacity.text);
    final areaName = section.text.trim().isEmpty
        ? 'Main Hall'
        : section.text.trim();
    if (name.text.trim().isEmpty || seats == null || seats < 1) {
      if (context.mounted)
        _message(context, 'Enter a valid table name and capacity.');
      return;
    }
    try {
      if (table == null) {
        final created = await RestaurantApi.createTable({
          'branchId': branchId,
          'name': name.text.trim(),
          'section': areaName,
          'capacity': seats,
          'shape': shape,
        });
        if (context.mounted && created['qrToken'] != null)
          await _showQr(
            context,
            '${created['name'] ?? name.text}',
            '${created['qrToken']}',
          );
      } else {
        await RestaurantApi.updateTable('${table['_id']}', {
          'name': name.text.trim(),
          'section': areaName,
          'capacity': seats,
          'shape': shape,
        });
      }
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  Future<void> _rotateQr(
    BuildContext context,
    Map<String, dynamic> table,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Generate new QR?'),
        content: const Text('The previous QR will stop working immediately.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Generate'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final result = await RestaurantApi.rotateTableQr('${table['_id']}');
      if (context.mounted)
        await _showQr(context, '${table['name']}', '${result['qrToken']}');
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  String _customerQrUrl(String token) {
    final clean = token.trim();
    final target = clean.isNotEmpty ? clean : '1';
    const configured = String.fromEnvironment('CUSTOMER_APP_URL');
    final base = configured.trim().replaceFirst(RegExp(r'/$'), '');
    if (base.isNotEmpty) return '$base/?table=${Uri.encodeComponent(target)}';
    if (kIsWeb && Uri.base.hasAuthority) {
      if (Uri.base.host.endsWith('github.io') &&
          Uri.base.pathSegments.isNotEmpty) {
        return '${Uri.base.origin}/${Uri.base.pathSegments.first}/?table=${Uri.encodeComponent(target)}';
      }
      if (!Uri.base.host.endsWith('github.io')) {
        return '${Uri.base.origin}/?table=${Uri.encodeComponent(target)}';
      }
    }
    // High-performance GitHub Pages web menu with zero cold starts and instant CDN delivery
    return 'https://ashish1332005.github.io/Restaurent/?table=${Uri.encodeComponent(target)}';
  }

  Future<void> _showQr(
    BuildContext context,
    String tableName,
    String token,
  ) {
    final qrUrl = _customerQrUrl(token);
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.qr_code_2_rounded, color: HospitalityColors.ink),
            const SizedBox(width: 8),
            Expanded(child: Text('$tableName QR')),
          ],
        ),
        content: SizedBox(
          width: 290,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: QrImageView(
                  data: qrUrl,
                  size: 220,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                "Save or print this QR. Scanning it opens this table's live customer menu.",
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.35),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: SelectableText(
                  qrUrl,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11,
                    fontFamily: 'monospace',
                    color: Colors.blueGrey.shade800,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              final uri = Uri.tryParse(qrUrl);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            icon: const Icon(Icons.open_in_browser_rounded, size: 18),
            label: const Text('Open Menu'),
          ),
          TextButton.icon(
            onPressed: () => _downloadQr(context, tableName, qrUrl),
            icon: const Icon(Icons.download_outlined, size: 18),
            label: const Text('Download PNG'),
          ),
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: qrUrl));
              if (dialogContext.mounted) {
                _message(dialogContext, 'Customer QR link copied: $qrUrl');
              }
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Copy link'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _downloadQr(
    BuildContext context,
    String tableName,
    String token,
  ) async {
    try {
      final painter = QrPainter(
        data: token,
        version: QrVersions.auto,
        gapless: true,
        color: Colors.black,
        emptyColor: Colors.white,
      );
      final byteData = await painter.toImageData(
        1024,
        format: ui.ImageByteFormat.png,
      );
      if (byteData == null) throw StateError('Could not render QR image.');
      final safeName = tableName.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      await downloadQrPng(byteData.buffer.asUint8List(), '${safeName}_QR.png');
    } catch (error) {
      if (context.mounted)
        _message(
          context,
          error.toString().replaceFirst('Unsupported operation: ', ''),
        );
    }
  }

  Future<void> _deleteTable(
    BuildContext context,
    Map<String, dynamic> table,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete table?'),
        content: Text(
          '${table['name']} must be Available and have no active customer session.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await RestaurantApi.deleteTable('${table['_id']}');
      reload();
    } catch (error) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(error));
    }
  }

  String _id(dynamic raw) {
    final value = '$raw';
    return value.length > 6
        ? value.substring(value.length - 6).toUpperCase()
        : value;
  }

  Future<void> _printOrderSlip(
    BuildContext context,
    String orderId, {
    bool isKot = false,
    bool reprint = false,
  }) async {
    if (orderId.isEmpty) return;
    try {
      final paperWidth =
          (LocalStorage.getPrinterConfig()['paperWidth'] as num?)?.toInt() ?? 80;
      final data = isKot
          ? await RestaurantApi.getKotReceipt(orderId, width: paperWidth)
          : await RestaurantApi.getBillReceipt(
              orderId,
              width: paperWidth,
              reprint: reprint,
            );
      final rawText = '${data['rawText'] ?? ''}';
      if (rawText.trim().isEmpty) {
        if (context.mounted) _message(context, 'Receipt is empty.');
        return;
      }
      if (kIsWeb) {
        final escaped = rawText
            .replaceAll('&', '&amp;')
            .replaceAll('<', '&lt;')
            .replaceAll('>', '&gt;');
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
            '<div class="receipt"><pre style="margin:0;font-size:11px;line-height:1.35;white-space:pre-wrap;font-family:monospace;">$escaped</pre>$qrBlock</div>';
        await printReceiptHtml(html, title: isKot ? 'KOT Slip' : 'Thermal Bill');
      } else {
        final btRes = await BluetoothPrintService.printRawSlip(
          rawText: rawText,
          upiString: isKot ? null : '${data['upiString'] ?? ''}'.trim(),
          title: isKot ? 'KOT SLIP' : null,
          paperWidthMm: paperWidth,
        );
        if (btRes.ok) {
          if (context.mounted) {
            _message(
              context,
              isKot
                  ? 'KOT printed on Bluetooth printer!'
                  : 'Bill printed on Bluetooth printer!',
            );
          }
          return;
        }
        if (context.mounted) {
          _message(context, btRes.message);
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
                    _message(context, 'Receipt copied for Bluetooth printer.');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            ),
          );
        }
      }
    } catch (e) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(e));
    }
  }

  Future<void> _sendOrderWhatsApp(BuildContext context, String orderId) async {
    if (orderId.isEmpty) return;
    try {
      final data = await RestaurantApi.getWhatsAppBill(orderId);
      final urlStr = '${data['shareUrl'] ?? ''}';
      if (urlStr.isEmpty) return;
      final uri = Uri.parse(urlStr);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        await Clipboard.setData(ClipboardData(text: '${data['message'] ?? urlStr}'));
        if (context.mounted) {
          _message(context, 'WhatsApp bill copied to clipboard.');
        }
      }
    } catch (e) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(e));
    }
  }

  Future<void> _deleteTableConfirm(
    BuildContext context,
    Map<String, dynamic> table,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${table['name']}?'),
        content: const Text(
          'This will permanently remove the table and invalidate its QR code.',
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
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await RestaurantApi.deleteTable('${table['_id']}');
      reload();
      if (context.mounted) _message(context, '${table['name']} deleted.');
    } catch (e) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(e));
    }
  }

  Future<void> _splitOrderDialog(
    BuildContext context,
    Map<String, dynamic> order,
  ) async {
    final oid = '${order['_id'] ?? ''}';
    final items = (order['items'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    if (oid.isEmpty || items.isEmpty) return;
    final splitQty = List<int>.filled(items.length, 0);
    final guestCtrl = TextEditingController(
      text: '${order['customerName'] ?? 'Guest'} (Split)',
    );
    bool saving = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setD) {
          final selectedCount = splitQty.fold<int>(0, (s, q) => s + q);
          return AlertDialog(
            title: const Text('Split Bill (Move Items to New Bill)'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: guestCtrl,
                    decoration: const InputDecoration(
                      labelText: 'New Bill Guest Name',
                    ),
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final it = items[i];
                        final maxQ = (it['quantity'] as num?)?.toInt() ?? 1;
                        final name = it['itemName'] is String &&
                                '${it['itemName']}'.isNotEmpty
                            ? '${it['itemName']}'
                            : (it['menuItem'] is Map
                                  ? '${it['menuItem']['name'] ?? 'Item'}'
                                  : 'Item');
                        final price = (it['price'] as num?)?.toDouble() ?? 0;
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '$name (₹${price.toStringAsFixed(0)} × $maxQ)',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline),
                                onPressed: splitQty[i] > 0
                                    ? () => setD(() => splitQty[i]--)
                                    : null,
                              ),
                              Text(
                                '${splitQty[i]}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline),
                                onPressed: splitQty[i] < maxQ
                                    ? () => setD(() => splitQty[i]++)
                                    : null,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: saving || selectedCount == 0
                    ? null
                    : () async {
                        setD(() => saving = true);
                        try {
                          final payload = <Map<String, dynamic>>[];
                          for (int i = 0; i < splitQty.length; i++) {
                            if (splitQty[i] > 0) {
                              payload.add({
                                'index': i,
                                'quantity': splitQty[i],
                              });
                            }
                          }
                          await RestaurantApi.splitOrder(
                            oid,
                            items: payload,
                            customerName: guestCtrl.text.trim(),
                          );
                          if (ctx.mounted) Navigator.pop(ctx);
                          reload();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Bill split into 2 orders!'),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        } catch (e) {
                          setD(() => saving = false);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(RestaurantApi.messageFor(e)),
                              ),
                            );
                          }
                        }
                      },
                icon: const Icon(Icons.call_split_rounded, size: 17),
                label: Text('Split ($selectedCount items)'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _refundOrderDialog(
    BuildContext context,
    Map<String, dynamic> order,
  ) async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Refund Order #${_id(order['_id'])} (₹${order['total'] ?? 0})'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Marks the order & invoice as Refunded and logs it in the Owner Audit Log.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF6B7280)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Refund Reason *',
                hintText: 'e.g. Wrong dish served / Double payment',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFD92D20),
            ),
            onPressed: () {
              final r = ctrl.text.trim();
              if (r.isEmpty) return;
              Navigator.pop(ctx, r);
            },
            child: const Text('Confirm Refund'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (reason == null || reason.isEmpty) return;
    try {
      await RestaurantApi.refundOrder('${order['_id']}', reason);
      reload();
      if (context.mounted) _message(context, 'Order refunded & logged.');
    } catch (e) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(e));
    }
  }

  Future<void> _mergeTablesDialog(
    BuildContext context,
    Map<String, dynamic> targetTable,
    List<Map<String, dynamic>> allTables,
  ) async {
    final targetId = '${targetTable['_id']}';
    final candidates = allTables
        .where((t) => '${t['_id']}' != targetId && t['status'] == 'Occupied')
        .toList();
    if (candidates.isEmpty) {
      _message(context, 'No other occupied tables available to merge.');
      return;
    }
    final selectedIds = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) => AlertDialog(
          title: Text('Merge Tables into ${targetTable['name']}'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: candidates.map((t) {
                final id = '${t['_id']}';
                return CheckboxListTile(
                  dense: true,
                  value: selectedIds.contains(id),
                  title: Text('${t['name']} (${t['section'] ?? 'Main Hall'})'),
                  onChanged: (v) => setDlg(
                    () => v == true
                        ? selectedIds.add(id)
                        : selectedIds.remove(id),
                  ),
                );
              }).toList(),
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
              onPressed: selectedIds.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: const Text('Merge Bills'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || selectedIds.isEmpty) return;
    try {
      await RestaurantApi.mergeTables(targetId, selectedIds.toList());
      reload();
      if (context.mounted) {
        _message(context, 'Tables merged into ${targetTable['name']}.');
      }
    } catch (e) {
      if (context.mounted) _message(context, RestaurantApi.messageFor(e));
    }
  }

  Future<void> _openReservationsDialog(
    BuildContext context,
    List<Map<String, dynamic>> tables,
  ) async {
    if (branchId == null) return;
    List<Map<String, dynamic>> bookings = [];
    bool loadingRes = true;
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final guestsCtrl = TextEditingController(text: '4');
    String slot = '19:30 - 21:00';
    String? pickedTableId;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) {
          if (loadingRes) {
            loadingRes = false;
            RestaurantApi.getReservations(branchId: branchId).then((rows) {
              if (ctx.mounted) setDlg(() => bookings = rows);
            }).catchError((_) {});
          }
          return AlertDialog(
            title: const Text('Table Reservations'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        SizedBox(
                          width: 170,
                          child: TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Guest Name *',
                              isDense: true,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 140,
                          child: TextField(
                            controller: phoneCtrl,
                            keyboardType: TextInputType.phone,
                            decoration: const InputDecoration(
                              labelText: 'Phone',
                              isDense: true,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 75,
                          child: TextField(
                            controller: guestsCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Guests',
                              isDense: true,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 150,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: slot,
                            decoration: const InputDecoration(
                              labelText: 'Time Slot',
                              isDense: true,
                            ),
                            items: const [
                              '12:30 - 14:00',
                              '14:00 - 15:30',
                              '19:30 - 21:00',
                              '21:00 - 22:30',
                            ].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                            onChanged: (v) => setDlg(() => slot = v ?? slot),
                          ),
                        ),
                        SizedBox(
                          width: 150,
                          child: DropdownButtonFormField<String?>(
                            isExpanded: true,
                            initialValue: pickedTableId,
                            decoration: const InputDecoration(
                              labelText: 'Assign Table',
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem(value: null, child: Text('Any Table')),
                              ...tables.map(
                                (t) => DropdownMenuItem(
                                  value: '${t['_id']}',
                                  child: Text('${t['name']} (${t['capacity']}p)'),
                                ),
                              ),
                            ],
                            onChanged: (v) => setDlg(() => pickedTableId = v),
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFD92D20),
                          ),
                          onPressed: () async {
                            if (nameCtrl.text.trim().isEmpty) return;
                            try {
                              await RestaurantApi.createReservation({
                                'branchId': branchId,
                                'customerName': nameCtrl.text.trim(),
                                'customerPhone': phoneCtrl.text.trim(),
                                'guests': int.tryParse(guestsCtrl.text) ?? 2,
                                'timeSlot': slot,
                                'date': DateTime.now().toIso8601String(),
                                if (pickedTableId != null) 'tableId': pickedTableId,
                              });
                              nameCtrl.clear();
                              phoneCtrl.clear();
                              final refreshed = await RestaurantApi.getReservations(
                                branchId: branchId,
                              );
                              reload();
                              if (ctx.mounted) setDlg(() => bookings = refreshed);
                            } catch (e) {
                              if (context.mounted) {
                                _message(context, RestaurantApi.messageFor(e));
                              }
                            }
                          },
                          child: const Text('+ Book'),
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    if (bookings.isEmpty)
                      const Text(
                        'No reservations yet.',
                        style: TextStyle(color: Color(0xFF6B7280)),
                      )
                    else
                      ...bookings.map((b) {
                        final st = '${b['status'] ?? 'Confirmed'}';
                        final tbl = b['tableId'] is Map
                            ? '${b['tableId']['name']}'
                            : 'Unassigned';
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${b['customerName']} (${b['guests']}p) · $tbl',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            '${b['timeSlot']} · ${b['customerPhone'] ?? ''} · $st',
                          ),
                          trailing: st == 'Confirmed'
                              ? Wrap(
                                  spacing: 6,
                                  children: [
                                    TextButton(
                                      onPressed: () async {
                                        await RestaurantApi.updateReservationStatus(
                                          '${b['_id']}',
                                          'Seated',
                                        );
                                        reload();
                                        final refreshed =
                                            await RestaurantApi.getReservations(
                                              branchId: branchId,
                                            );
                                        if (ctx.mounted) {
                                          setDlg(() => bookings = refreshed);
                                        }
                                      },
                                      child: const Text('Seat'),
                                    ),
                                    TextButton(
                                      onPressed: () async {
                                        await RestaurantApi.updateReservationStatus(
                                          '${b['_id']}',
                                          'Cancelled',
                                        );
                                        reload();
                                        final refreshed =
                                            await RestaurantApi.getReservations(
                                              branchId: branchId,
                                            );
                                        if (ctx.mounted) {
                                          setDlg(() => bookings = refreshed);
                                        }
                                      },
                                      child: const Text('Cancel'),
                                    ),
                                  ],
                                )
                              : Text(
                                  st,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF6B7280),
                                  ),
                                ),
                        );
                      }),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    guestsCtrl.dispose();
  }

  Future<void> _orderStatus(
    BuildContext context,
    Map<String, dynamic> order,
    String status,
  ) async {
    String? cancelReason;
    if (status == 'Cancelled') {
      final ctrl = TextEditingController();
      String quick = '';
      cancelReason = await showDialog<String>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (_, setDlg) => AlertDialog(
            title: const Text('Cancel Order · Reason Required'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'This cancellation will be logged in the Owner Audit Log.',
                  style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    'Customer cancelled',
                    'Wrong item entered',
                    'Item out of stock',
                    'Duplicate KOT',
                  ].map((r) {
                    final sel = quick == r;
                    return ChoiceChip(
                      label: Text(r, style: const TextStyle(fontSize: 11.5)),
                      selected: sel,
                      selectedColor: const Color(0xFFD92D20),
                      labelStyle: TextStyle(
                        color: sel ? Colors.white : const Color(0xFF1F2937),
                      ),
                      onSelected: (_) {
                        setDlg(() {
                          quick = r;
                          ctrl.text = r;
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: ctrl,
                  decoration: const InputDecoration(
                    labelText: 'Cancellation Reason *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Back'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD92D20),
                ),
                onPressed: () {
                  final text = ctrl.text.trim();
                  if (text.isEmpty) return;
                  Navigator.pop(dialogCtx, text);
                },
                child: const Text('Confirm Cancel'),
              ),
            ],
          ),
        ),
      );
      ctrl.dispose();
      if (cancelReason == null || cancelReason.trim().isEmpty) return;
    }
    try {
      await RestaurantApi.updateOrderStatus(
        '${order['_id']}',
        status,
        reason: cancelReason,
      );
      reload();
    } catch (error) {
      if (context.mounted) {
        _message(context, RestaurantApi.messageFor(error));
      }
    }
  }

  Future<void> _tableStatus(
    BuildContext context,
    Map<String, dynamic> table,
    String status,
  ) async {
    try {
      await RestaurantApi.updateTableStatus('${table['_id']}', status);
      reload();
    } catch (error) {
      if (context.mounted) {
        _message(context, RestaurantApi.messageFor(error));
      }
    }
  }

  void _message(BuildContext context, String text) =>
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
      );
}

class _OperationsArchPainter extends CustomPainter {
  const _OperationsArchPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final gold = Paint()
      ..color = RoyalAdminColors.gold.withValues(alpha: .52)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final faint = Paint()
      ..color = RoyalAdminColors.gold.withValues(alpha: .14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final center = size.width / 2;
    final arch = Path()
      ..moveTo(15, 82)
      ..cubicTo(15, 26, center - 82, 42, center, 8)
      ..cubicTo(center + 82, 42, size.width - 15, 26, size.width - 15, 82);
    canvas.drawPath(arch, gold);
    canvas.drawLine(const Offset(15, 0), const Offset(15, 82), faint);
    canvas.drawLine(
      Offset(size.width - 15, 0),
      Offset(size.width - 15, 82),
      faint,
    );
  }

  @override
  bool shouldRepaint(covariant _OperationsArchPainter oldDelegate) => false;
}
