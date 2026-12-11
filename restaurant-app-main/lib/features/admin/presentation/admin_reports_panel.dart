import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/network/restaurant_api.dart';
import '../../../core/services/report_download_service.dart';

class AdminReportsPanel extends StatefulWidget {
  const AdminReportsPanel({super.key, required this.branchId});
  final String? branchId;
  @override
  State<AdminReportsPanel> createState() => _AdminReportsPanelState();
}

class _AdminReportsPanelState extends State<AdminReportsPanel> {
  int days = 30;
  int activeTab = 0;
  bool loading = true;
  bool cashBusy = false;
  String customerSearch = '';
  Map<String, dynamic> sales = {}, menu = {}, cashSummary = {};
  List<Map<String, dynamic>> customers = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminReportsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchId != widget.branchId) _load();
  }

  Map<String, dynamic> get query {
    final end = DateTime.now(), start = end.subtract(Duration(days: days));
    return {
      'branchId': widget.branchId,
      'startDate': start.toUtc().toIso8601String(),
      'endDate': end.toUtc().toIso8601String(),
      'limit': 10,
    };
  }

  Future<void> _load() async {
    if (widget.branchId == null) {
      if (mounted) setState(() => loading = false);
      return;
    }
    setState(() => loading = true);
    try {
      final result = await Future.wait([
        RestaurantApi.getSalesReport(query),
        RestaurantApi.getMenuPerformanceReport(query),
        RestaurantApi.getCustomerInsightsReport(query),
        RestaurantApi.getCashRegisterSummary(widget.branchId!).catchError(
          (_) => <String, dynamic>{},
        ),
      ]);
      if (mounted)
        setState(() {
          sales = result[0] as Map<String, dynamic>;
          menu = result[1] as Map<String, dynamic>;
          customers = result[2] as List<Map<String, dynamic>>;
          cashSummary = result[3] as Map<String, dynamic>;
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
    final best = (menu['bestSelling'] as List? ?? const [])
            .whereType<Map>()
            .toList(),
        low = (menu['lowSelling'] as List? ?? const [])
            .whereType<Map>()
            .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Reports & insights',
              style: GoogleFonts.playfairDisplay(
                fontSize: 27,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(
              width: 150,
              child: DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: days,
                decoration: const InputDecoration(labelText: 'Period'),
                items: [7, 30, 90]
                    .map(
                      (v) => DropdownMenuItem(
                        value: v,
                        child: Text('Last $v days'),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  setState(() => days = v ?? 30);
                  _load();
                },
              ),
            ),
            OutlinedButton.icon(
              onPressed: loading ? null : _export,
              icon: const Icon(Icons.download_outlined),
              label: const Text('Export CSV'),
            ),
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _tabPill(0, Icons.analytics_outlined, 'Sales & Customers'),
            _tabPill(1, Icons.point_of_sale_rounded, 'Cash Register (Z-Report)'),
            _tabPill(2, Icons.shield_outlined, 'Staff Audit Log'),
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
          _cashRegisterView()
        else if (activeTab == 2)
          _auditLogView()
        else ...[
          LayoutBuilder(
            builder: (_, box) {
              final width = box.maxWidth >= 800
                  ? (box.maxWidth - 28) / 3
                  : box.maxWidth;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  _metric(
                    'Total sales',
                    '₹${_money(sales['totalSales'])}',
                    Icons.currency_rupee,
                    width,
                    const Color(0xFF2F8A61),
                  ),
                  _metric(
                    'Paid orders',
                    '${sales['totalOrders'] ?? 0}',
                    Icons.receipt_long_outlined,
                    width,
                    const Color(0xFF3B74B9),
                  ),
                  _metric(
                    'Average bill',
                    '₹${_money(sales['averageOrderValue'])}',
                    Icons.analytics_outlined,
                    width,
                    const Color(0xFFD66A2C),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (_, box) {
              final wide = box.maxWidth >= 920;
              final blocks = [
                _ranked('Best selling', best, false),
                _ranked('Low selling', low, true),
                _customers(),
              ];
              return wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (int i = 0; i < blocks.length; i++) ...[
                          Expanded(child: blocks[i]),
                          if (i < blocks.length - 1) const SizedBox(width: 14),
                        ],
                      ],
                    )
                  : Column(
                      children: blocks
                          .map(
                            (b) => Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: b,
                            ),
                          )
                          .toList(),
                    );
            },
          ),
        ],
      ],
    );
  }

  Widget _tabPill(int index, IconData icon, String label) {
    final selected = activeTab == index;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 16,
        color: selected ? Colors.white : const Color(0xFF475569),
      ),
      label: Text(label),
      selected: selected,
      selectedColor: const Color(0xFFD92D20),
      backgroundColor: Colors.white,
      side: BorderSide(
        color: selected ? const Color(0xFFD92D20) : const Color(0xFFE2E8F0),
      ),
      labelStyle: TextStyle(
        color: selected ? Colors.white : const Color(0xFF1E293B),
        fontWeight: FontWeight.w700,
        fontSize: 12.5,
      ),
      onSelected: (_) => setState(() => activeTab = index),
    );
  }

  Future<void> _openShiftDialog() async {
    if (widget.branchId == null || cashBusy) return;
    final ctrl = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open Cash Register Shift'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Opening Cash in Drawer (₹)',
            border: OutlineInputBorder(),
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
            child: const Text('Open Shift'),
          ),
        ],
      ),
    );
    final amount = double.tryParse(ctrl.text.trim()) ?? 0;
    ctrl.dispose();
    if (ok != true) return;
    setState(() => cashBusy = true);
    try {
      await RestaurantApi.openCashShift(widget.branchId!, amount);
      await _load();
      if (mounted) _message('Cash shift opened with ₹${amount.toStringAsFixed(0)}.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    } finally {
      if (mounted) setState(() => cashBusy = false);
    }
  }

  Future<void> _addExpenseDialog() async {
    if (widget.branchId == null || cashBusy) return;
    final titleCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    String category = 'Supplies';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) => AlertDialog(
          title: const Text('Add Petty Cash Expense'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Expense Description (e.g., Milk, Vegetables, Gas)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amtCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Amount (₹)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  border: OutlineInputBorder(),
                ),
                items: const ['Supplies', 'Staff Advance', 'Gas / Utility', 'Maintenance', 'Other']
                    .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                    .toList(),
                onChanged: (v) => setDlg(() => category = v ?? 'Supplies'),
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
              child: const Text('Save Expense'),
            ),
          ],
        ),
      ),
    );
    final title = titleCtrl.text.trim();
    final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
    titleCtrl.dispose();
    amtCtrl.dispose();
    if (ok != true || title.isEmpty || amt <= 0) return;
    setState(() => cashBusy = true);
    try {
      await RestaurantApi.addCashExpense(
        widget.branchId!,
        title: title,
        amount: amt,
        category: category,
      );
      await _load();
      if (mounted) _message('Petty expense ₹${amt.toStringAsFixed(0)} saved.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    } finally {
      if (mounted) setState(() => cashBusy = false);
    }
  }

  Future<void> _closeShiftDialog(double expectedCash) async {
    if (widget.branchId == null || cashBusy) return;
    final actualCtrl = TextEditingController(
      text: expectedCash.toStringAsFixed(0),
    );
    final notesCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) {
          final actual = double.tryParse(actualCtrl.text.trim()) ?? 0;
          final diff = actual - expectedCash;
          return AlertDialog(
            title: const Text('Close Day & Generate Z-Report'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Expected Cash in Drawer: ₹${expectedCash.toStringAsFixed(0)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: actualCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setDlg(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Actual Counted Cash (₹)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  diff == 0
                      ? 'Cash matches perfectly (₹0 difference)'
                      : diff > 0
                      ? 'Excess cash: +₹${diff.toStringAsFixed(0)}'
                      : 'Cash short: -₹${diff.abs().toStringAsFixed(0)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: diff == 0
                        ? const Color(0xFF15803D)
                        : diff > 0
                        ? const Color(0xFF2563EB)
                        : const Color(0xFFD92D20),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Closing Notes (optional)',
                    border: OutlineInputBorder(),
                  ),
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
                child: const Text('Close Shift & Save Z-Report'),
              ),
            ],
          );
        },
      ),
    );
    final actual = double.tryParse(actualCtrl.text.trim()) ?? 0;
    final notes = notesCtrl.text.trim();
    actualCtrl.dispose();
    notesCtrl.dispose();
    if (ok != true) return;
    setState(() => cashBusy = true);
    try {
      await RestaurantApi.closeCashShift(
        widget.branchId!,
        actualClosingCash: actual,
        notes: notes,
      );
      await _load();
      if (mounted) _message('Shift closed & Day-End Z-Report saved.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    } finally {
      if (mounted) setState(() => cashBusy = false);
    }
  }

  Widget _cashRegisterView() {
    final activeShift = cashSummary['activeShift'] as Map?;
    final live = cashSummary['liveSummary'] as Map? ?? const {};
    final recent = (cashSummary['recentShifts'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final expenses = (activeShift?['expenses'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final expectedCash = (live['expectedClosingCash'] as num? ?? 0).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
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
                  Icon(
                    activeShift != null
                        ? Icons.lock_open_rounded
                        : Icons.lock_outline_rounded,
                    color: activeShift != null
                        ? const Color(0xFF15803D)
                        : const Color(0xFFD92D20),
                  ),
                  Text(
                    activeShift != null
                        ? 'Active Cash Register Shift (Opened by ${activeShift['openedByName'] ?? 'Owner'})'
                        : 'Cash Register is Currently Closed',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (activeShift == null)
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFD92D20),
                      ),
                      onPressed: cashBusy ? null : _openShiftDialog,
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: const Text('Open Shift'),
                    )
                  else ...[
                    OutlinedButton.icon(
                      onPressed: cashBusy ? null : _addExpenseDialog,
                      icon: const Icon(Icons.remove_circle_outline, size: 16),
                      label: const Text('Add Expense'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFD92D20),
                      ),
                      onPressed: cashBusy
                          ? null
                          : () => _closeShiftDialog(expectedCash),
                      icon: const Icon(Icons.task_alt_rounded, size: 16),
                      label: const Text('Close Day (Z-Report)'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _miniStat('Opening Cash', '₹${_money(live['openingCash'])}', const Color(0xFF475569)),
                  _miniStat('Cash Sales', '₹${_money(live['cashSales'])}', const Color(0xFF15803D)),
                  _miniStat('UPI / PhonePe', '₹${_money(live['upiSales'])}', const Color(0xFF2563EB)),
                  _miniStat('Card Sales', '₹${_money(live['cardSales'])}', const Color(0xFF7C3AED)),
                  _miniStat('Petty Expenses', '-₹${_money(live['totalExpenses'])}', const Color(0xFFD97706)),
                  _miniStat('Expected Drawer Cash', '₹${_money(expectedCash)}', const Color(0xFFD92D20)),
                ],
              ),
              if (expenses.isNotEmpty) ...[
                const SizedBox(height: 16),
                const Text(
                  'Today\'s Petty Cash Expenses',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                ),
                const SizedBox(height: 8),
                ...expenses.map(
                  (e) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${e['title'] ?? ''} (${e['category'] ?? ''})',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        Text(
                          '-₹${_money(e['amount'])}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFD92D20),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: _box(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Past Day-End Z-Reports',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              if (recent.isEmpty)
                const Text(
                  'No closed shifts yet. Open a shift and close it at day-end to generate your first Z-Report.',
                  style: TextStyle(color: Color(0xFF64748B)),
                )
              else
                ...recent.map((s) {
                  final variance = (s['variance'] as num? ?? 0).toDouble();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Closed by ${s['closedByName'] ?? 'Owner'} · ${(s['closedAt'] ?? '').toString().split('T').first}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Total ₹${_money(s['totalSales'])} (Cash ₹${_money(s['cashSales'])} | UPI ₹${_money(s['upiSales'])} | Exp ₹${_money(s['totalExpenses'])})',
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
                              'Drawer: ₹${_money(s['actualClosingCash'])}',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            Text(
                              variance == 0
                                  ? 'Exact Match'
                                  : '${variance > 0 ? '+' : ''}₹${variance.toStringAsFixed(0)} diff',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: variance == 0
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFFD92D20),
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
        ),
      ],
    );
  }

  Widget _miniStat(String label, String value, Color color) => Container(
    width: 170,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .06),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: color.withValues(alpha: .2)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569)),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
      ],
    ),
  );

  Widget _auditLogView() {
    final logs = (cashSummary['auditLogs'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.shield_outlined, color: Color(0xFFD92D20)),
              SizedBox(width: 8),
              Text(
                'Staff Theft Control & Security Audit Log',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Tracks every cancelled order (with reason), manual POS discount, petty cash expense, and shift close.',
            style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 14),
          if (logs.isEmpty)
            const Text(
              'No audit events recorded yet.',
              style: TextStyle(color: Color(0xFF64748B)),
            )
          else
            ...logs.map((log) {
              final action = '${log['action'] ?? ''}';
              final isDanger = action == 'ORDER_CANCELLED' || action == 'MANUAL_DISCOUNT';
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDanger
                      ? const Color(0xFFFEF2F2)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isDanger
                        ? const Color(0xFFFECACA)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${action.replaceAll('_', ' ')} · ${log['actorName'] ?? 'Staff'} (${log['actorRole'] ?? ''})',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: isDanger
                                  ? const Color(0xFF991B1B)
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${log['reason'] ?? ''}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '₹${_money(log['amount'])}',
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                        Text(
                          '${(log['createdAt'] ?? '').toString().replaceFirst('T', ' ').split('.').first}',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF64748B),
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
  }

  Widget _metric(
    String label,
    String value,
    IconData icon,
    double width,
    Color color,
  ) => SizedBox(
    width: width,
    child: Container(
      padding: const EdgeInsets.all(18),
      decoration: _box(),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: .1),
            child: Icon(icon, color: color),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF667085)),
                ),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  Widget _ranked(String title, List<Map> rows, bool low) => _section(
    title,
    rows.isEmpty
        ? [const ListTile(title: Text('No sales data.'))]
        : rows.asMap().entries.map((entry) {
            final row = entry.value;
            return ListTile(
              dense: true,
              leading: CircleAvatar(
                radius: 16,
                backgroundColor: (low
                    ? const Color(0xFFFFE2DE)
                    : const Color(0xFFE3F3E9)),
                child: Text(
                  '${entry.key + 1}',
                  style: TextStyle(
                    color: low
                        ? const Color(0xFFC84435)
                        : const Color(0xFF2F8A61),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              title: Text(
                '${row['name']}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text('${row['quantitySold'] ?? 0} portions'),
              trailing: Text('₹${_money(row['revenue'])}'),
            );
          }).toList(),
  );
  Widget _customers() {
    final q = customerSearch.trim().toLowerCase();
    final filtered = customers.where((c) {
      if (q.isEmpty) return true;
      final name = '${c['name'] ?? ''}'.toLowerCase();
      final phone = '${c['phone'] ?? ''}'.toLowerCase();
      return name.contains(q) || phone.contains(q);
    }).toList();
    return Container(
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Customer Directory (${customers.length} Guests)',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'All visited guests with mobile number, visits & total spend',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: TextField(
                    onChanged: (v) => setState(() => customerSearch = v),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      hintText: 'Search name or phone...',
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          if (filtered.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('No matching customer records found.'),
            )
          else
            ...filtered.take(50).map(
              (c) => ListTile(
                dense: true,
                leading: const CircleAvatar(
                  radius: 17,
                  backgroundColor: Color(0xFFFEF2F2),
                  child: Icon(
                    Icons.person_outline,
                    size: 18,
                    color: Color(0xFFD92D20),
                  ),
                ),
                title: Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${c['name'] ?? 'Guest'}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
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
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${c['visitCount'] ?? 1} visits',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF374151),
                        ),
                      ),
                    ),
                  ],
                ),
                subtitle: Text(
                  '📞 ${c['phone'] ?? '—'} · Fav: ${c['favoriteDish'] ?? '—'}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: Text(
                  '₹${_money(c['totalSpending'])}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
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
        ...rows,
      ],
    ),
  );
  Future<void> _export() async {
    final out = StringBuffer(
      'Section,Name,Phone,Quantity/Visits,Revenue/Spending,Favorite Dish\n',
    );
    for (final raw in (menu['bestSelling'] as List? ?? const [])) {
      if (raw is Map)
        out.writeln(
          'Best Selling,"${_csv(raw['name'])}","",${raw['quantitySold'] ?? 0},${raw['revenue'] ?? 0},',
        );
    }
    for (final c in customers) {
      out.writeln(
        'Customer,"${_csv(c['name'])}","${_csv(c['phone'])}",${c['visitCount'] ?? 0},${c['totalSpending'] ?? 0},"${_csv(c['favoriteDish'])}"',
      );
    }
    try {
      await downloadReportCsv(
        out.toString(),
        'restaurant-report-$days-days.csv',
      );
      if (mounted) _message('CSV report downloaded.');
    } catch (e) {
      if (mounted) _message('$e');
    }
  }

  String _csv(dynamic value) => '${value ?? ''}'.replaceAll('"', '""');
  String _money(dynamic value) => (value as num? ?? 0).toStringAsFixed(2);
  BoxDecoration _box() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: const Color(0xFFE6DED2)),
  );
  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
  );
}
