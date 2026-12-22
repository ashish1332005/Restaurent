import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/network/restaurant_api.dart';
import '../../../core/services/report_download_service.dart';
import '../../../core/storage/local_storage.dart';

class AdminReportsPanel extends StatefulWidget {
  const AdminReportsPanel({super.key, required this.branchId});
  final String? branchId;
  @override
  State<AdminReportsPanel> createState() => _AdminReportsPanelState();
}

class _AdminReportsPanelState extends State<AdminReportsPanel> {
  int days = 30;
  int activeTab = 0;
  int reportSubTab = 0; // 0=Category, 1=Tax CGST/SGST, 2=POS Collection, 3=Discounts
  bool allOutlets = false;
  bool loading = true;
  bool cashBusy = false;
  bool aiBusy = false;
  final TextEditingController aiCtrl = TextEditingController();
  final List<Map<String, dynamic>> aiMessages = [];
  String customerSearch = '';
  Map<String, dynamic> sales = {}, menu = {}, cashSummary = {}, exec = {};
  List<Map<String, dynamic>> customers = [];
  bool get _isCashierOnly => (LocalStorage.getRole() ?? '') == 'Cashier';

  @override
  void initState() {
    super.initState();
    if (_isCashierOnly) activeTab = 1;
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminReportsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchId != widget.branchId) _load();
  }

  Map<String, dynamic> get query {
    final end = DateTime.now();
    final start = days == 1
        ? DateTime(end.year, end.month, end.day)
        : end.subtract(Duration(days: days));
    return {
      'branchId': widget.branchId,
      'allOutlets': allOutlets ? 'true' : 'false',
      'startDate': start.toUtc().toIso8601String(),
      'endDate': end.toUtc().toIso8601String(),
      'limit': 200,
    };
  }

  Future<void> _load() async {
    if (widget.branchId == null) {
      if (mounted) setState(() => loading = false);
      return;
    }
    setState(() => loading = true);
    try {
      if (_isCashierOnly) {
        final cash = await RestaurantApi.getCashRegisterSummary(widget.branchId!)
            .catchError((_) => <String, dynamic>{});
        if (mounted) {
          setState(() {
            cashSummary = cash;
            activeTab = 1;
            loading = false;
          });
        }
        return;
      }
      final result = await Future.wait([
        RestaurantApi.getSalesReport(query),
        RestaurantApi.getMenuPerformanceReport(query),
        RestaurantApi.getCustomerInsightsReport(query),
        RestaurantApi.getCashRegisterSummary(widget.branchId!).catchError(
          (_) => <String, dynamic>{},
        ),
        RestaurantApi.getExecutiveDashboard(query).catchError(
          (_) => <String, dynamic>{},
        ),
      ]);
      if (mounted)
        setState(() {
          sales = result[0] as Map<String, dynamic>;
          menu = result[1] as Map<String, dynamic>;
          customers = result[2] as List<Map<String, dynamic>>;
          cashSummary = result[3] as Map<String, dynamic>;
          exec = result[4] as Map<String, dynamic>;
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
  void dispose() {
    aiCtrl.dispose();
    super.dispose();
  }

  Future<void> _askAi(String question) async {
    final q = question.trim();
    if (q.isEmpty || widget.branchId == null || aiBusy) return;
    setState(() {
      aiBusy = true;
      aiCtrl.clear();
      aiMessages.add({'role': 'user', 'text': q});
    });
    try {
      final res = await RestaurantApi.askMehmaanAi(
        branchId: widget.branchId!,
        question: q,
        days: days,
      );
      if (mounted) {
        setState(() {
          aiMessages.add({
            'role': 'ai',
            'text': '${res['answer'] ?? 'No answer available.'}',
            'executed': res['executed'] == true,
            'highlights': (res['highlights'] as List? ?? const [])
                .whereType<Map>()
                .toList(),
          });
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          aiMessages.add({
            'role': 'ai',
            'text': 'Error: ${RestaurantApi.messageFor(e)}',
            'highlights': const [],
          });
        });
      }
    } finally {
      if (mounted) setState(() => aiBusy = false);
    }
  }

  Map<String, dynamic> intelData = {};
  Map<String, dynamic> feedbackData = {};
  bool intelLoading = false;

  Future<void> _loadIntelligence() async {
    if (widget.branchId == null || intelLoading) return;
    setState(() => intelLoading = true);
    try {
      final results = await Future.wait([
        RestaurantApi.getHealthAndCosting(
          branchId: widget.branchId,
          days: days,
        ),
        RestaurantApi.getBranchFeedback(branchId: widget.branchId),
      ]);
      if (mounted) {
        setState(() {
          intelData = results[0];
          feedbackData = results[1];
        });
      }
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    } finally {
      if (mounted) setState(() => intelLoading = false);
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
              style: GoogleFonts.inter(
                fontSize: 27,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(
              width: 150,
              child: DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: days,
                decoration: const InputDecoration(
                  labelText: 'Period',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('Today')),
                  DropdownMenuItem(value: 7, child: Text('Last 7 days')),
                  DropdownMenuItem(value: 30, child: Text('Last 30 days')),
                  DropdownMenuItem(value: 90, child: Text('Last 90 days')),
                ],
                onChanged: (v) {
                  setState(() => days = v ?? 30);
                  _load();
                },
              ),
            ),
            FilterChip(
              avatar: Icon(
                Icons.store_mall_directory_outlined,
                size: 16,
                color: allOutlets ? Colors.white : const Color(0xFF475569),
              ),
              label: const Text('All Outlets'),
              selected: allOutlets,
              selectedColor: const Color(0xFF1F2937),
              labelStyle: TextStyle(
                color: allOutlets ? Colors.white : const Color(0xFF1E293B),
                fontWeight: FontWeight.w700,
              ),
              onSelected: (v) {
                setState(() => allOutlets = v);
                _load();
              },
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
          children: _isCashierOnly
              ? [
                  _tabPill(
                    1,
                    Icons.point_of_sale_rounded,
                    'Cash Register (Z-Report)',
                  ),
                ]
              : [
                  _tabPill(0, Icons.bar_chart_rounded, 'Executive Dashboard'),
                  _tabPill(6, Icons.monitor_heart_outlined, 'Health & Food Cost'),
                  _tabPill(5, Icons.auto_awesome_rounded, 'Ask Mehmaan AI'),
                  _tabPill(3, Icons.table_chart_outlined, 'Categorized Reports'),
                  _tabPill(4, Icons.people_alt_outlined, 'CRM & Customers'),
                  _tabPill(
                    1,
                    Icons.point_of_sale_rounded,
                    'Cash Register (Z-Report)',
                  ),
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
        else if (activeTab == 3)
          _categorizedReportsView()
        else if (activeTab == 4)
          _crmDashboardView()
        else if (activeTab == 5)
          _askAiView()
        else if (activeTab == 6)
          _healthAndCostingView()
        else
          _executiveDashboardView(best, low),
      ],
    );
  }

  Widget _askAiView() {
    const prompts = [
      'Paneer 5 kg add karo',
      'WELCOME20 coupon banao 20% off',
      'Low stock ka PO banao',
      'Purane orders clear karo',
      'Mera Restaurant Health Score kya hai?',
      'Aaj kitna Cash vs UPI aaya?',
      'Kaunse dish ka food cost zyada hai?',
    ];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: Color(0xFFD92D20),
                  size: 22,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ask Mehmaan AI 3.0 · Action Copilot',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Ask questions OR give direct commands: add/delete stock, create coupons, change dish prices, toggle items, add tables, create POs, or clear stale orders!',
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: prompts
                .map(
                  (p) => ActionChip(
                    avatar: const Icon(
                      Icons.bolt_rounded,
                      size: 15,
                      color: Color(0xFFD92D20),
                    ),
                    label: Text(
                      p,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: aiBusy ? null : () => _askAi(p),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 14),
          Container(
            constraints: const BoxConstraints(minHeight: 180, maxHeight: 380),
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: aiMessages.isEmpty
                ? const Center(
                    child: Text(
                      'Tap any quick question above or type your own question below.',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: aiMessages.length,
                    itemBuilder: (_, idx) {
                      final m = aiMessages[idx];
                      final isUser = m['role'] == 'user';
                      final highs = (m['highlights'] as List? ?? const [])
                          .whereType<Map>()
                          .toList();
                      return Align(
                        alignment: isUser
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(12),
                          constraints: const BoxConstraints(maxWidth: 620),
                          decoration: BoxDecoration(
                            color: isUser
                                ? const Color(0xFFD92D20)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: isUser
                                ? null
                                : Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (!isUser && m['executed'] == true) ...[
                                Container(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFECFDF5),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: const Color(0xFFA7F3D0),
                                    ),
                                  ),
                                  child: const Text(
                                    '⚡ Action Executed Live',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF047857),
                                    ),
                                  ),
                                ),
                              ],
                              Text(
                                '${m['text'] ?? ''}',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.4,
                                  color: isUser
                                      ? Colors.white
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                              if (highs.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: highs
                                      .map(
                                        (h) => Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 6,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFFEF2F2),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(
                                              color: const Color(0xFFFECACA),
                                            ),
                                          ),
                                          child: Text(
                                            '${h['label']}: ${h['value']}',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF991B1B),
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: aiCtrl,
                  onSubmitted: (v) => _askAi(v),
                  decoration: const InputDecoration(
                    hintText:
                        'Ask Mehmaan AI... e.g. "Aaj kitna cash vs UPI aaya?"',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFD92D20),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 13,
                  ),
                ),
                onPressed: aiBusy ? null : () => _askAi(aiCtrl.text),
                icon: aiBusy
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 17),
                label: const Text('Ask'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _executiveDashboardView(List<Map> best, List<Map> low) {
    final execSum = exec['summary'] as Map? ?? const {};
    final totalSalesVal = execSum['totalSales'] ?? sales['totalSales'] ?? 0;
    final netSalesVal = execSum['netSales'] ?? totalSalesVal;
    final totalOrdersVal = execSum['totalOrders'] ?? sales['totalOrders'] ?? 0;
    final avgBillVal =
        execSum['averageOrderValue'] ?? sales['averageOrderValue'] ?? 0;
    final pay = exec['paymentBreakdown'] as Map? ?? const {};
    final orderTypes = exec['orderTypeBreakdown'] as Map? ?? const {};
    final trend = (exec['salesTrend'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final leakage = exec['revenueLeakage'] as Map? ?? const {};
    final outlets = (exec['outletComparison'] as List? ?? const [])
        .whereType<Map>()
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (_, box) {
            final cols = box.maxWidth >= 900 ? 4 : (box.maxWidth >= 520 ? 2 : 1);
            final w = (box.maxWidth - (cols - 1) * 12) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _metric(
                  'Total Sales (Gross)',
                  '₹${_money(totalSalesVal)}',
                  Icons.currency_rupee,
                  w,
                  const Color(0xFF15803D),
                ),
                _metric(
                  'Net Sales (Ex-GST)',
                  '₹${_money(netSalesVal)}',
                  Icons.trending_up_rounded,
                  w,
                  const Color(0xFF2563EB),
                ),
                _metric(
                  'Paid Orders',
                  '$totalOrdersVal',
                  Icons.receipt_long_outlined,
                  w,
                  const Color(0xFFD92D20),
                ),
                _metric(
                  'Average Bill',
                  '₹${_money(avgBillVal)}',
                  Icons.analytics_outlined,
                  w,
                  const Color(0xFFD97706),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        // Sales Bar Chart + Payment Mode Split
        LayoutBuilder(
          builder: (_, box) {
            final wide = box.maxWidth >= 860;
            final chartCard = Container(
              padding: const EdgeInsets.all(18),
              decoration: _box(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.bar_chart_rounded,
                        color: Color(0xFFD92D20),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        days == 1 ? 'Hourly Sales Trend' : 'Daily Sales Trend',
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _salesBarChart(trend),
                ],
              ),
            );
            final payCard = Container(
              padding: const EdgeInsets.all(18),
              decoration: _box(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.account_balance_wallet_outlined,
                        color: Color(0xFF2563EB),
                        size: 19,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Payment Modes',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _paymentBarRow('Cash', pay['Cash'], totalSalesVal, const Color(0xFF15803D)),
                  _paymentBarRow('UPI / PhonePe', pay['UPI'], totalSalesVal, const Color(0xFF2563EB)),
                  _paymentBarRow('Card', pay['Card'], totalSalesVal, const Color(0xFF7C3AED)),
                  _paymentBarRow('Wallet / Other', (pay['Wallet'] ?? 0) + (pay['Other'] ?? 0), totalSalesVal, const Color(0xFFD97706)),
                ],
              ),
            );
            return wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: chartCard),
                      const SizedBox(width: 14),
                      Expanded(flex: 2, child: payCard),
                    ],
                  )
                : Column(
                    children: [
                      chartCard,
                      const SizedBox(height: 14),
                      payCard,
                    ],
                  );
          },
        ),
        const SizedBox(height: 14),
        // Order Types (Dine-In / Pick Up / Delivery) + Revenue Leakage
        LayoutBuilder(
          builder: (_, box) {
            final wide = box.maxWidth >= 860;
            final dineIn = orderTypes['Dine-In'] as Map? ?? const {};
            final pickup = orderTypes['Takeaway'] as Map? ?? const {};
            final delivery = orderTypes['Delivery'] as Map? ?? const {};
            final channelsCard = Container(
              padding: const EdgeInsets.all(18),
              decoration: _box(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Business by Order Type',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _miniStat(
                        'Dine-In (${dineIn['count'] ?? 0})',
                        '₹${_money(dineIn['total'])}',
                        const Color(0xFFD92D20),
                      ),
                      _miniStat(
                        'Pick Up (${pickup['count'] ?? 0})',
                        '₹${_money(pickup['total'])}',
                        const Color(0xFF2563EB),
                      ),
                      _miniStat(
                        'Delivery (${delivery['count'] ?? 0})',
                        '₹${_money(delivery['total'])}',
                        const Color(0xFF15803D),
                      ),
                    ],
                  ),
                ],
              ),
            );
            final leakageCard = Container(
              padding: const EdgeInsets.all(18),
              decoration: _box(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: Color(0xFFD92D20),
                        size: 19,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Revenue Leakage & Expenses',
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _miniStat(
                        'Cancelled (${leakage['cancelledCount'] ?? 0})',
                        '₹${_money(leakage['cancelledAmount'])}',
                        const Color(0xFFD92D20),
                      ),
                      _miniStat(
                        'Discounts Given',
                        '₹${_money(leakage['totalDiscounts'])}',
                        const Color(0xFFD97706),
                      ),
                      _miniStat(
                        'Petty Expenses',
                        '₹${_money(leakage['pettyExpenses'])}',
                        const Color(0xFF7C3AED),
                      ),
                    ],
                  ),
                ],
              ),
            );
            return wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: channelsCard),
                      const SizedBox(width: 14),
                      Expanded(child: leakageCard),
                    ],
                  )
                : Column(
                    children: [
                      channelsCard,
                      const SizedBox(height: 14),
                      leakageCard,
                    ],
                  );
          },
        ),
        if (allOutlets && outlets.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: _box(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Multi-Outlet Sales Comparison',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                ...outlets.map(
                  (o) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${o['branchName'] ?? 'Outlet'} (${o['orders'] ?? 0} orders)',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          '₹${_money(o['sales'])}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF15803D),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (_, box) {
            final wide = box.maxWidth >= 820;
            final b1 = _ranked('Top Performing Items', best, false);
            final b2 = _ranked('Low Performing Items', low, true);
            return wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: b1),
                      const SizedBox(width: 14),
                      Expanded(child: b2),
                    ],
                  )
                : Column(
                    children: [
                      b1,
                      const SizedBox(height: 14),
                      b2,
                    ],
                  );
          },
        ),
      ],
    );
  }

  Widget _salesBarChart(List<Map> points) {
    if (points.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: Text(
            'No paid sales in this period yet.',
            style: TextStyle(color: Color(0xFF64748B)),
          ),
        ),
      );
    }
    final maxVal = points.fold<double>(
      1,
      (m, p) => (p['total'] as num? ?? 0).toDouble() > m
          ? (p['total'] as num).toDouble()
          : m,
    );
    final display = points.length > 14 ? points.sublist(points.length - 14) : points;
    return SizedBox(
      height: 175,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: display.map((p) {
          final val = (p['total'] as num? ?? 0).toDouble();
          final h = (val / maxVal) * 125;
          return Expanded(
            child: Tooltip(
              message: '${p['label']}: ₹${val.toStringAsFixed(0)} (${p['orders']} orders)',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      val >= 1000
                          ? '${(val / 1000).toStringAsFixed(1)}k'
                          : val.toStringAsFixed(0),
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: h.clamp(6, 125),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2563EB),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${p['label'] ?? ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _paymentBarRow(String label, dynamic val, dynamic total, Color color) {
    final v = (val as num? ?? 0).toDouble();
    final t = (total as num? ?? 0).toDouble();
    final pct = t > 0 ? (v / t).clamp(0.0, 1.0) : 0.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '₹${v.toStringAsFixed(0)} (${(pct * 100).toStringAsFixed(0)}%)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 7,
              backgroundColor: const Color(0xFFF1F5F9),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _categorizedReportsView() {
    final cats = (exec['categorySales'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final taxes = (exec['taxBifurcation'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final discounts = (exec['discountOrders'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final pay = exec['paymentBreakdown'] as Map? ?? const {};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in const [
              (0, 'Category-Wise Sales'),
              (1, 'CGST / SGST Tax Report'),
              (2, 'POS Collection'),
              (3, 'Discount & Coupon Report'),
            ])
              ChoiceChip(
                label: Text(e.$2),
                selected: reportSubTab == e.$1,
                selectedColor: const Color(0xFF1F2937),
                labelStyle: TextStyle(
                  color: reportSubTab == e.$1
                      ? Colors.white
                      : const Color(0xFF1E293B),
                  fontWeight: FontWeight.w700,
                  fontSize: 12,
                ),
                onSelected: (_) => setState(() => reportSubTab = e.$1),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: _box(),
          child: switch (reportSubTab) {
            0 => _simpleDataTable(
              title: 'Category-Wise Sales Breakdown',
              columns: const ['Category', 'Qty Sold', 'Sales (₹)', 'Share %'],
              rows: cats
                  .map(
                    (c) => [
                      '${c['category'] ?? ''}',
                      '${c['qty'] ?? 0}',
                      '₹${_money(c['sales'])}',
                      '${c['sharePct'] ?? 0}%',
                    ],
                  )
                  .toList(),
            ),
            1 => _simpleDataTable(
              title: 'GST Tax Bifurcation Report (CA Filing Ready)',
              columns: const [
                'Date',
                'Orders',
                'Taxable (₹)',
                'CGST (₹)',
                'SGST (₹)',
                'Grand Total (₹)',
              ],
              rows: taxes
                  .map(
                    (t) => [
                      '${t['date'] ?? ''}',
                      '${t['orders'] ?? 0}',
                      '₹${_money(t['taxableValue'])}',
                      '₹${_money(t['cgst'])}',
                      '₹${_money(t['sgst'])}',
                      '₹${_money(t['grandTotal'])}',
                    ],
                  )
                  .toList(),
            ),
            2 => _simpleDataTable(
              title: 'POS Collection Summary by Payment Method',
              columns: const ['Payment Mode', 'Collected Amount (₹)'],
              rows: [
                ['Cash', '₹${_money(pay['Cash'])}'],
                ['UPI / PhonePe', '₹${_money(pay['UPI'])}'],
                ['Card', '₹${_money(pay['Card'])}'],
                ['Wallet', '₹${_money(pay['Wallet'])}'],
                ['Other', '₹${_money(pay['Other'])}'],
              ],
            ),
            _ => _simpleDataTable(
              title: 'Discount & Coupon Usage Report',
              columns: const [
                'Order #',
                'Date',
                'Customer',
                'Coupon / Type',
                'Discount (₹)',
                'Net Bill (₹)',
              ],
              rows: discounts
                  .map(
                    (d) => [
                      '#${d['orderId'] ?? ''}',
                      '${d['date'] ?? ''}',
                      '${d['customerName'] ?? ''}',
                      '${d['couponCode'] ?? ''}',
                      '-₹${_money(d['discount'])}',
                      '₹${_money(d['total'])}',
                    ],
                  )
                  .toList(),
            ),
          },
        ),
      ],
    );
  }

  Widget _simpleDataTable({
    required String title,
    required List<String> columns,
    required List<List<String>> rows,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 12),
      if (rows.isEmpty)
        const Text(
          'No records found for the selected period.',
          style: TextStyle(color: Color(0xFF64748B)),
        )
      else
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
            columns: columns
                .map(
                  (c) => DataColumn(
                    label: Text(
                      c,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                )
                .toList(),
            rows: rows
                .map(
                  (r) => DataRow(
                    cells: r.map((cell) => DataCell(Text(cell))).toList(),
                  ),
                )
                .toList(),
          ),
        ),
    ],
  );

  Widget _crmDashboardView() {
    final crm = exec['crmStats'] as Map? ?? const {};
    final last7 = (crm['last7DaysNew'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _miniStat(
              'Total Unique Guests',
              '${crm['totalUniqueCustomers'] ?? customers.length}',
              const Color(0xFF2563EB),
            ),
            _miniStat(
              'Repeat Customers',
              '${crm['repeatCustomers'] ?? 0}',
              const Color(0xFF15803D),
            ),
            _miniStat(
              'First-Time Guests',
              '${crm['newCustomers'] ?? 0}',
              const Color(0xFFD97706),
            ),
          ],
        ),
        if (last7.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: _box(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Last 7 Days New Customers',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                _salesBarChart(
                  last7
                      .map(
                        (e) => {
                          'label': e['label'],
                          'total': e['count'],
                          'orders': e['count'],
                        },
                      )
                      .toList(),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        _customers(),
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

  Future<void> _shareZReportWhatsApp(Map<String, dynamic> live) async {
    final totalSales = (live['totalSales'] as num?)?.toDouble() ?? 0;
    final totalExp = (live['totalExpenses'] as num?)?.toDouble() ?? 0;
    final netProfit = totalSales - totalExp;
    final text = '${live['zReportWhatsAppText'] ?? ''}'.trim().isNotEmpty
        ? '${live['zReportWhatsAppText']}'
        : [
            'Mehmaan OS — Shift Z-Report',
            'Total Sales: ₹${totalSales.toStringAsFixed(0)}',
            'Cash: ₹${_money(live['cashSales'])} | UPI: ₹${_money(live['upiSales'])} | Card: ₹${_money(live['cardSales'])}',
            'Expenses: ₹${totalExp.toStringAsFixed(0)}',
            'Net Profit: ₹${netProfit.toStringAsFixed(0)}',
            'Expected Drawer Cash: ₹${_money(live['expectedClosingCash'])}',
          ].join('\n');
    final uri = Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent(text)}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openKhataDialog() async {
    if (widget.branchId == null) return;
    Map<String, dynamic> khata = {};
    bool busy = true;
    String? err;

    Future<void> loadKhata(StateSetter setD) async {
      setD(() {
        busy = true;
        err = null;
      });
      try {
        final data = await RestaurantApi.getKhataLedger(
          branchId: widget.branchId,
        );
        setD(() {
          khata = data;
          busy = false;
        });
      } catch (e) {
        setD(() {
          err = RestaurantApi.messageFor(e);
          busy = false;
        });
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        bool started = false;
        return StatefulBuilder(
          builder: (_, setD) {
            if (!started) {
              started = true;
              Future.microtask(() => loadKhata(setD));
            }
            final ledger = (khata['ledger'] as List? ?? const [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
            final totalDue = (khata['totalOutstanding'] as num?)?.toDouble() ?? 0;

            Future<void> settle(String invoiceId, String method) async {
              try {
                await RestaurantApi.settleKhataBill(
                  invoiceId,
                  paymentMethod: method,
                );
                await loadKhata(setD);
                if (mounted) _message('Khata bill settled via $method');
              } catch (e) {
                if (mounted) _message(RestaurantApi.messageFor(e));
              }
            }

            return AlertDialog(
              title: Row(
                children: [
                  const Icon(Icons.menu_book_outlined),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Customer Khata / Udhaar Ledger')),
                  Text(
                    'Due: ₹${totalDue.toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFD92D20),
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: 560,
                height: 380,
                child: busy
                    ? const Center(child: CircularProgressIndicator())
                    : err != null
                    ? Center(child: Text(err!))
                    : ledger.isEmpty
                    ? const Center(
                        child: Text(
                          'No pending Credit / Udhaar bills. All settled!',
                        ),
                      )
                    : ListView.separated(
                        itemCount: ledger.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final row = ledger[i];
                          final invs = (row['invoices'] as List? ?? const [])
                              .whereType<Map>()
                              .toList();
                          return ExpansionTile(
                            title: Text(
                              '${row['customerName'] ?? 'Guest'}${('${row['customerPhone'] ?? ''}').isEmpty ? '' : ' · ${row['customerPhone']}'}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            trailing: Text(
                              '₹${((row['totalDue'] as num?)?.toDouble() ?? 0).toStringAsFixed(0)}',
                              style: const TextStyle(
                                color: Color(0xFFD92D20),
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            children: invs.map((inv) {
                              final iid = '${inv['_id'] ?? ''}';
                              final amt = (inv['amount'] as num?)?.toDouble() ?? 0;
                              return ListTile(
                                dense: true,
                                title: Text(
                                  '${inv['invoiceNumber'] ?? 'Bill'} · ₹${amt.toStringAsFixed(0)}',
                                ),
                                trailing: Wrap(
                                  spacing: 6,
                                  children: [
                                    TextButton(
                                      onPressed: () => settle(iid, 'Cash'),
                                      child: const Text('Cash'),
                                    ),
                                    TextButton(
                                      onPressed: () => settle(iid, 'UPI'),
                                      child: const Text('UPI'),
                                    ),
                                    TextButton(
                                      onPressed: () => settle(iid, 'Card'),
                                      child: const Text('Card'),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          );
                        },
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
        );
      },
    );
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

  Widget _healthAndCostingView() {
    if (intelData.isEmpty && !intelLoading) {
      Future.microtask(_loadIntelligence);
    }
    if (intelLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(40),
          child: CircularProgressIndicator(),
        ),
      );
    }
    final hs = intelData['healthScore'] is Map
        ? Map<String, dynamic>.from(intelData['healthScore'] as Map)
        : <String, dynamic>{};
    final score = (hs['total'] as num?)?.toInt() ?? 0;
    final grade = '${hs['grade'] ?? 'Loading'}';
    final pillars = (hs['pillars'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final alerts = (intelData['smartAlerts'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final dishes = (intelData['foodCosting'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final staffRows = (intelData['staffIntelligence'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    final scoreColor = score >= 85
        ? const Color(0xFF059669)
        : score >= 70
        ? const Color(0xFF2563EB)
        : score >= 50
        ? const Color(0xFFD97706)
        : const Color(0xFFD92D20);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: _box(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: scoreColor.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                      border: Border.all(color: scoreColor, width: 3),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '$score',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: scoreColor,
                          ),
                        ),
                        const Text(
                          '/100',
                          style: TextStyle(
                            fontSize: 9.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Restaurant Health Score · $grade',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Live score from food cost, stock readiness, order accuracy & repeat guests (last ${intelData['lookbackDays'] ?? days}d).',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton.outlined(
                    tooltip: 'Recalculate',
                    onPressed: _loadIntelligence,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: pillars.map((p) {
                  final val = (p['score'] as num?)?.toDouble() ?? 0;
                  final max = (p['max'] as num?)?.toDouble() ?? 25;
                  return SizedBox(
                    width: 220,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${p['label']}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                '${val.toInt()}/${max.toInt()}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(
                            value: max > 0 ? (val / max).clamp(0.0, 1.0) : 0,
                            minHeight: 6,
                            borderRadius: BorderRadius.circular(4),
                            backgroundColor: const Color(0xFFE2E8F0),
                            color: scoreColor,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '${p['metric'] ?? ''}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _trueProfitCard(),
        if (alerts.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: _box(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Smart Actionable Recommendations',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
                const SizedBox(height: 8),
                ...alerts.map((a) {
                  final lvl = '${a['level'] ?? 'info'}';
                  final c = lvl == 'danger'
                      ? const Color(0xFFD92D20)
                      : lvl == 'warning'
                      ? const Color(0xFFD97706)
                      : lvl == 'success'
                      ? const Color(0xFF059669)
                      : const Color(0xFF2563EB);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.lightbulb_outline_rounded, size: 17, color: c),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${a['title']}: ${a['action']}',
                            style: const TextStyle(fontSize: 12.5),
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
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _box(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Real-Time Dish Food Cost & Profit Engine${intelData['avgFoodCostPct'] != null ? ' (Avg ${intelData['avgFoodCostPct']}%)' : ''}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
              const SizedBox(height: 8),
              if (dishes.isEmpty)
                const Text(
                  'No menu dishes found. Add dishes and link recipes to calculate live profit.',
                  style: TextStyle(color: Color(0xFF64748B)),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowHeight: 38,
                    dataRowMinHeight: 38,
                    columns: const [
                      DataColumn(label: Text('Dish')),
                      DataColumn(label: Text('Sell ₹'), numeric: true),
                      DataColumn(label: Text('Cost ₹'), numeric: true),
                      DataColumn(label: Text('Profit ₹'), numeric: true),
                      DataColumn(label: Text('Cost %'), numeric: true),
                      DataColumn(label: Text('Sold'), numeric: true),
                      DataColumn(label: Text('Status')),
                    ],
                    rows: dishes.take(25).map((d) {
                      final st = '${d['status'] ?? 'No Recipe'}';
                      final sc = st == 'Healthy'
                          ? const Color(0xFF059669)
                          : st == 'High Cost'
                          ? const Color(0xFFD92D20)
                          : st == 'Watch'
                          ? const Color(0xFFD97706)
                          : const Color(0xFF64748B);
                      return DataRow(
                        cells: [
                          DataCell(Text('${d['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600))),
                          DataCell(Text('₹${_money(d['sellingPrice'])}')),
                          DataCell(Text('₹${_money(d['foodCost'])}')),
                          DataCell(Text('₹${_money(d['grossMargin'])}')),
                          DataCell(Text(d['foodCostPct'] == null ? '—' : '${d['foodCostPct']}%')),
                          DataCell(Text('${d['unitsSold'] ?? 0}')),
                          DataCell(
                            Text(
                              st,
                              style: TextStyle(
                                color: sc,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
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
        ),
        const SizedBox(height: 14),
        _customerFeedbackCard(),
        if (staffRows.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _box(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Staff Activity & Voids Summary',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
                const SizedBox(height: 8),
                ...staffRows.map(
                  (s) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      radius: 15,
                      child: Icon(Icons.person_outline, size: 16),
                    ),
                    title: Text(
                      '${s['name']}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${s['actions']} actions · ${s['cancels']} cancels (₹${_money(s['cancelAmount'])}) · ${s['refunds']} refunds',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _editFixedCostDialog(double currentCost) async {
    if (widget.branchId == null) return;
    final ctrl = TextEditingController(
      text: currentCost > 0 ? currentCost.toStringAsFixed(0) : '',
    );
    final saved = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Monthly Fixed Expenses'),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Rent + Electricity + Gas + Misc (₹/month)',
            hintText: 'e.g. 45000',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              (double.tryParse(ctrl.text.trim()) ?? 0).clamp(0, 10000000).toDouble(),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    try {
      await RestaurantApi.updateBranchSettings(
        widget.branchId!,
        {'monthlyFixedCost': saved},
      );
      await _loadIntelligence();
      if (mounted) _message('Monthly fixed cost updated.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Widget _trueProfitCard() {
    final tp = intelData['trueProfit'] is Map
        ? Map<String, dynamic>.from(intelData['trueProfit'] as Map)
        : <String, dynamic>{};
    final revenue = (tp['revenue'] as num?)?.toDouble() ?? 0;
    final cogs = (tp['cogs'] as num?)?.toDouble() ?? 0;
    final petty = (tp['pettyExpenses'] as num?)?.toDouble() ?? 0;
    final fixedProrated = (tp['fixedCostProrated'] as num?)?.toDouble() ?? 0;
    final salaryProrated = (tp['salaryProrated'] as num?)?.toDouble() ?? 0;
    final monthlyFixed = (tp['monthlyFixedCost'] as num?)?.toDouble() ?? 0;
    final netProfit = (tp['estimatedNetProfit'] as num?)?.toDouble() ?? 0;
    final isPos = netProfit >= 0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance_outlined, size: 19, color: Color(0xFF0F172A)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'True Profit Dashboard (${intelData['lookbackDays'] ?? days}d)',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              TextButton.icon(
                onPressed: () => _editFixedCostDialog(monthlyFixed),
                icon: const Icon(Icons.edit_outlined, size: 15),
                label: Text(
                  monthlyFixed > 0
                      ? 'Rent/Fixed: ₹${monthlyFixed.toStringAsFixed(0)}/mo'
                      : 'Set Rent/Fixed Cost',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _miniStat('Revenue', '₹${revenue.toStringAsFixed(0)}', const Color(0xFF0F172A)),
              _miniStat('− Food Cost (COGS)', '₹${cogs.toStringAsFixed(0)}', const Color(0xFFD97706)),
              _miniStat('− Petty Expenses', '₹${petty.toStringAsFixed(0)}', const Color(0xFFDC2626)),
              _miniStat('− Fixed Cost', '₹${fixedProrated.toStringAsFixed(0)}', const Color(0xFF7C3AED)),
              _miniStat('− Staff Payroll', '₹${salaryProrated.toStringAsFixed(0)}', const Color(0xFF2563EB)),
              _miniStat(
                'Est. Net Profit',
                '${isPos ? '' : '-'}₹${netProfit.abs().toStringAsFixed(0)}',
                isPos ? const Color(0xFF059669) : const Color(0xFFD92D20),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _customerFeedbackCard() {
    final avg = (feedbackData['avgRating'] as num?)?.toDouble() ?? 0;
    final total = (feedbackData['totalCount'] as num?)?.toInt() ?? 0;
    final items = (feedbackData['feedbacks'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 22),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Customer Ratings & Feedback',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  total > 0 ? '${avg.toStringAsFixed(1)} ★ ($total reviews)' : 'No reviews yet',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: Color(0xFFB45309),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const Text(
              'Guest ratings submitted from the QR Menu ("View Bill → Rate Your Dining Experience") will appear here.',
              style: TextStyle(color: Color(0xFF64748B), fontSize: 12.5),
            )
          else
            ...items.take(20).map((f) {
              final r = (f['rating'] as num?)?.toInt() ?? 0;
              final stars = '★' * r.clamp(0, 5) + '☆' * (5 - r.clamp(0, 5));
              final comment = '${f['comments'] ?? ''}'.trim();
              final phone = '${f['customerPhone'] ?? ''}'.trim();
              final dt = DateTime.tryParse('${f['createdAt'] ?? ''}')?.toLocal();
              final dateStr = dt == null ? '' : '${dt.day}/${dt.month}/${dt.year}';
              return ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Row(
                  children: [
                    Text(
                      stars,
                      style: const TextStyle(
                        color: Color(0xFFF59E0B),
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${f['customerName'] ?? 'Guest'}${phone.isEmpty ? '' : ' · $phone'}',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      dateStr,
                      style: const TextStyle(color: Color(0xFF64748B), fontSize: 11.5),
                    ),
                  ],
                ),
                subtitle: comment.isEmpty
                    ? null
                    : Text(comment, style: const TextStyle(fontSize: 12.5)),
              );
            }),
        ],
      ),
    );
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
                      onPressed: _openKhataDialog,
                      icon: const Icon(Icons.menu_book_outlined, size: 16),
                      label: const Text('Khata / Dues'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _shareZReportWhatsApp(Map<String, dynamic>.from(live)),
                      icon: const Icon(Icons.share_outlined, size: 16),
                      label: const Text('WhatsApp Z-Report'),
                    ),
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
                  _miniStat(
                    'Net Profit',
                    '₹${_money((live['totalSales'] as num? ?? 0) - (live['totalExpenses'] as num? ?? 0))}',
                    const Color(0xFF059669),
                  ),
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
    border: Border.all(color: const Color(0xFFE5E7EB)),
  );
  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
  );
}
