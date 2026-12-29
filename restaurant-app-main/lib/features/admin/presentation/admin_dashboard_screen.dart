import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../../../core/network/api_client.dart';
import '../../../core/network/restaurant_api.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/hospitality_theme.dart';
import '../../../core/theme/royal_admin_ui.dart';
import 'admin_operations_panel.dart';
import 'widgets/desktop_admin_shell.dart';

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});
  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  final scaffoldKey = GlobalKey<ScaffoldState>();
  int selected = 0;
  bool sidebarCollapsed = false;
  String? activePosTableId;
  int _pendingOrdersCount = 0;
  Timer? _autoPollTimer;
  io.Socket? _liveSocket;
  late final String role;
  late final String userName;
  late Future<List<List<Map<String, dynamic>>>> data;
  List<Map<String, dynamic>> branches = const [];
  String? branchId;
  String restaurantName = '';
  String restaurantLogoUrl = '';
  bool branchesLoading = true;
  // Every admin page shares the same brand-level top bar.
  // Only operational pages add a larger royal hero below it.
  bool get _usesRoyalTopBar => true;
  static const items = <(IconData, String)>[
    (Icons.dashboard_rounded, 'Dashboard'),
    (Icons.receipt_long_rounded, 'Orders'),
    (Icons.restaurant_menu_rounded, 'Menu'),
    (Icons.table_restaurant_rounded, 'Tables'),
    (Icons.soup_kitchen_rounded, 'Kitchen'),
    (Icons.point_of_sale_rounded, 'Take Order'),
    (Icons.room_service_rounded, 'Waiter'),
    (Icons.inventory_2_rounded, 'Inventory'),
    (Icons.groups_rounded, 'Staff'),
    (Icons.schedule_rounded, 'Attendance'),
    (Icons.analytics_rounded, 'Reports'),
    (Icons.settings_rounded, 'Settings'),
  ];
  @override
  void initState() {
    super.initState();
    role = LocalStorage.getRole() ?? '';
    selected = _allowedPages(role).first;
    final profile = LocalStorage.getCustomerProfile() ?? const {};
    userName = '${profile['name'] ?? 'Owner'}'.trim();
    final storedBranch = '${profile['branchId'] ?? ''}'.trim();
    branchId = storedBranch.isEmpty ? null : storedBranch;
    data = _load();
    _autoPollTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _pollIncomingOrders(),
    );
    _connectLiveSocket();
    if ({
      'Admin',
      'Restaurant Admin',
      'Manager',
      'Super Admin',
    }.contains(role)) {
      _loadBranches();
    } else {
      branchesLoading = false;
    }
  }

  @override
  void dispose() {
    _autoPollTimer?.cancel();
    _liveSocket?.dispose();
    super.dispose();
  }

  void _connectLiveSocket() {
    final token = LocalStorage.getToken();
    if (token == null || token.isEmpty) return;
    final origin = ApiClient.baseUrl.replaceFirst(RegExp(r'/api/v1/?$'), '');
    try {
      _liveSocket?.dispose();
      final socket = io.io(
        origin,
        io.OptionBuilder()
            .setTransports(['websocket', 'polling'])
            .setAuth({'token': token})
            .enableReconnection()
            .build(),
      );
      socket.onConnect((_) {
        if (branchId != null && branchId!.isNotEmpty) {
          socket.emit('joinBranch', branchId);
        }
      });
      void onLiveEvent(String label) {
        if (!mounted) return;
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
        setState(() => data = _load());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFD92D20),
            behavior: SnackBarBehavior.floating,
            content: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        );
      }
      socket.on('newOrder', (_) => onLiveEvent('⚡ Live New Order Received!'));
      socket.on('tableServiceRequested', (_) => onLiveEvent('🔔 Table Service Request!'));
      _liveSocket = socket;
    } catch (_) {}
  }

  Future<void> _pollIncomingOrders() async {
    if (!mounted) return;
    try {
      final orders = await RestaurantApi.getOrders(branchId: branchId);
      if (!mounted) return;
      final nextPending = orders
          .where((o) => o['status'] == 'Pending')
          .length;
      if (nextPending > _pendingOrdersCount) {
        SystemSound.play(SystemSoundType.alert);
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFD92D20),
            behavior: SnackBarBehavior.floating,
            content: Text(
              '🔔 New Order Received! ($nextPending pending in queue)',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            action: SnackBarAction(
              label: 'View Orders',
              textColor: Colors.white,
              onPressed: () => setState(() => selected = 1),
            ),
          ),
        );
        setState(() {
          _pendingOrdersCount = nextPending;
          data = _load();
        });
      } else if (nextPending != _pendingOrdersCount) {
        setState(() => _pendingOrdersCount = nextPending);
      }
    } catch (_) {}
  }

  List<int> _allowedPages(String value) => switch (value) {
    'Kitchen' => const [4, 7],
    'Waiter' => const [5, 1, 3, 6],
    'Cashier' => const [5, 3, 1, 10],
    'Admin' ||
    'Restaurant Admin' ||
    'Manager' ||
    'Super Admin' => List<int>.generate(items.length, (index) => index),
    _ => const [0],
  };
  Future<List<List<Map<String, dynamic>>>> _load() => Future.wait([
    RestaurantApi.getOrders(branchId: branchId),
    RestaurantApi.getMenuItems(branchId: branchId),
    RestaurantApi.getTables(branchId: branchId),
  ]);

  Future<void> _loadBranches() async {
    final profile = LocalStorage.getCustomerProfile() ?? const {};
    final restaurantId = '${profile['restaurantId'] ?? ''}'.trim();
    if (restaurantId.isEmpty) {
      if (mounted) setState(() => branchesLoading = false);
      return;
    }
    try {
      final records = await RestaurantApi.getBranches(restaurantId);
      try {
        final rests = await RestaurantApi.getRestaurants();
        final match = rests.where((r) => '${r['_id']}' == restaurantId);
        final rest = match.isNotEmpty
            ? match.first
            : (rests.isNotEmpty ? rests.first : const <String, dynamic>{});
        if (rest.isNotEmpty) {
          restaurantName = '${rest['name'] ?? ''}'.trim();
          restaurantLogoUrl = RestaurantApi.mediaUrl(rest['logo']);
        }
      } catch (_) {}
      if (!mounted) return;
      final ids = records.map((branch) => '${branch['_id']}').toSet();
      final nextBranch = branchId != null && ids.contains(branchId)
          ? branchId
          : records.isEmpty
          ? null
          : '${records.first['_id']}';
      setState(() {
        branches = records;
        branchesLoading = false;
        branchId = nextBranch;
        data = _load();
      });
      if (nextBranch != null) {
        await LocalStorage.saveCustomerProfile({
          ...profile,
          'branchId': nextBranch,
        });
      }
    } catch (_) {
      if (mounted) setState(() => branchesLoading = false);
    }
  }

  Future<void> _selectBranch(String? value) async {
    if (value == null || value == branchId) return;
    final profile = LocalStorage.getCustomerProfile() ?? const {};
    await LocalStorage.saveCustomerProfile({...profile, 'branchId': value});
    if (!mounted) return;
    setState(() {
      branchId = value;
      data = _load();
    });
    _liveSocket?.emit('joinBranch', value);
  }

  Widget _branchSelector() => Container(
    constraints: const BoxConstraints(maxWidth: 180),
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE5E7EB)),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: branchId,
        isExpanded: true,
        icon: const Icon(Icons.keyboard_arrow_down),
        items: branches
            .map(
              (branch) => DropdownMenuItem(
                value: '${branch['_id']}',
                child: Text(
                  '${branch['name'] ?? 'Branch'}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            )
            .toList(),
        onChanged: _selectBranch,
      ),
    ),
  );
  Widget _royalBranchPicker() => PopupMenuButton<String>(
    tooltip: 'Select branch',
    initialValue: branchId,
    onSelected: _selectBranch,
    itemBuilder: (_) => branches
        .map(
          (branch) => PopupMenuItem<String>(
            value: (branch['_id'] ?? '').toString(),
            child: Text(branch['name']?.toString() ?? 'Main branch'),
          ),
        )
        .toList(),
    child: Container(
      constraints: const BoxConstraints(maxWidth: 190),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        border: Border.all(color: RoyalAdminColors.gold.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.account_balance_outlined,
            color: RoyalAdminColors.goldLight,
            size: 19,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              branches
                      .where(
                        (branch) =>
                            (branch['_id'] ?? '').toString() == branchId,
                      )
                      .map(
                        (branch) => branch['name']?.toString() ?? 'Main branch',
                      )
                      .firstOrNull ??
                  'Main branch',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 4),
          const Icon(
            Icons.keyboard_arrow_down_rounded,
            color: RoyalAdminColors.goldLight,
            size: 18,
          ),
        ],
      ),
    ),
  );

  Future<void> _signOut() async {
    await LocalStorage.clearToken();
    if (!mounted) return;
    context.go('/admin/login');
  }

  void _openCommandPalette() {
    showDesktopCommandPalette(
      context: context,
      items: items,
      allowedPages: _allowedPages(role),
      onSelectPage: (page) => setState(() => selected = page),
      onRefresh: () => setState(() => data = _load()),
      onOpenPlans: () => context.push('/subscription'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1050;
    final allowed = _allowedPages(role);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openCommandPalette,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _openCommandPalette,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          key: scaffoldKey,
          backgroundColor: wide
              ? const Color(0xFFF3F4F6)
              : HospitalityColors.canvas,
          drawer: wide ? null : Drawer(child: SafeArea(child: _nav(true))),
          bottomNavigationBar: wide ? null : _mobileNavigation(),
          body: Row(
            children: [
              if (wide)
                DesktopAdminSidebar(
                  items: items,
                  allowedPages: allowed,
                  selected: selected,
                  collapsed: sidebarCollapsed,
                  userName: userName,
                  userRole: role,
                  onSelect: (page) => setState(() => selected = page),
                  onToggleCollapse: () =>
                      setState(() => sidebarCollapsed = !sidebarCollapsed),
                  onSignOut: _signOut,
                  restaurantName: restaurantName,
                  restaurantLogoUrl: restaurantLogoUrl,
                ),
              Expanded(
                child: wide
                    ? Column(
                        children: [
                          DesktopCommandTopBar(
                            pageTitle: items[selected].$2,
                            branches: branches,
                            branchId: branchId,
                            branchesLoading: branchesLoading,
                            canTakeOrder: allowed.contains(5),
                            pendingOrdersCount: _pendingOrdersCount,
                            onSelectBranch: _selectBranch,
                            onOpenSearch: _openCommandPalette,
                            onTakeOrder: () => setState(() => selected = 5),
                            onOpenTables: allowed.contains(3)
                                ? () => setState(() => selected = 3)
                                : null,
                            onOpenOrders: allowed.contains(1)
                                ? () => setState(() => selected = 1)
                                : null,
                            onOpenPlans: () => context.push('/subscription'),
                            onRefresh: () => setState(() => data = _load()),
                          ),
                          Expanded(child: _desktopBody()),
                        ],
                      )
                    : _body(wide),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _desktopBody() => SingleChildScrollView(
    padding: selected == 0
        ? const EdgeInsets.fromLTRB(28, 24, 28, 36)
        : const EdgeInsets.fromLTRB(28, 22, 28, 32),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1440),
        child: selected == 0
            ? _dashboard(wide: true)
            : selected <= 11
            ? AdminOperationsPanel(
                page: selected,
                data: data,
                reload: () => setState(() => data = _load()),
                branchId: branchId,
                initialPosTableId: activePosTableId,
                onOpenTablePos: (tId) => setState(() {
                  activePosTableId = tId;
                  selected = 5;
                }),
                onBackToTables: () => setState(() => selected = 3),
              )
            : const SizedBox.shrink(),
      ),
    ),
  );

  Widget _nav(bool drawer) => ColoredBox(
    color: HospitalityColors.ink,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: Row(
            children: [
              const CircleAvatar(
                backgroundColor: HospitalityColors.saffron,
                child: Icon(Icons.restaurant, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Text(
                'Mehmaan',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            itemCount: _allowedPages(role).length,
            itemBuilder: (_, i) {
              final page = _allowedPages(role)[i];
              return ListTile(
                selected: selected == page,
                selectedTileColor: RoyalAdminColors.navySoft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: Icon(items[page].$1, color: Colors.white70),
                title: Text(
                  items[page].$2,
                  style: GoogleFonts.dmSans(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onTap: () {
                  setState(() => selected = page);
                  if (drawer) Navigator.pop(context);
                },
              );
            },
          ),
        ),
      ],
    ),
  );
  Widget _mobileNavigation() {
    final allowed = _allowedPages(role);
    final List<int> primary;
    final bool includeMore;
    if (role == 'Waiter') {
      primary = const [5, 1, 3, 6];
      includeMore = false;
    } else if (role == 'Kitchen') {
      primary = const [4, 1];
      includeMore = false;
    } else if (role == 'Cashier') {
      primary = const [5, 3, 1, 10];
      includeMore = true;
    } else {
      primary = const [0, 3, 5, 1];
      includeMore = true;
    }
    final shortLabels = <int, String>{
      0: 'Home',
      1: 'Orders',
      3: 'Tables',
      4: 'KDS',
      5: 'POS',
      6: 'Waiter',
      10: 'Reports',
    };
    final selectedIndex = primary.contains(selected)
        ? primary.indexOf(selected)
        : (includeMore ? primary.length : 0);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(
          top: BorderSide(color: Color(0xFFE5E7EB), width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: NavigationBar(
        height: 64,
        elevation: 0,
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFFEF2F2),
        selectedIndex: selectedIndex,
        onDestinationSelected: (value) {
          HapticFeedback.selectionClick();
          if (value < primary.length) {
            setState(() => selected = primary[value]);
          } else if (includeMore && allowed.isNotEmpty) {
            scaffoldKey.currentState?.openDrawer();
          }
        },
        destinations: [
          ...primary.map(
            (page) => NavigationDestination(
              icon: Icon(
                items[page].$1,
                color: const Color(0xFF64748B),
              ),
              selectedIcon: Icon(
                items[page].$1,
                color: const Color(0xFFD92D20),
              ),
              label: shortLabels[page] ?? items[page].$2,
            ),
          ),
          if (includeMore)
            const NavigationDestination(
              icon: Icon(Icons.menu_rounded, color: Color(0xFF64748B)),
              selectedIcon: Icon(Icons.menu_rounded, color: Color(0xFFD92D20)),
              label: 'More',
            ),
        ],
      ),
    );
  }

  Widget _body(bool wide) => CustomScrollView(
    slivers: [
      SliverAppBar(
        pinned: true,
        toolbarHeight: 62,
        backgroundColor: _usesRoyalTopBar
            ? RoyalAdminColors.navy
            : HospitalityColors.canvas,
        foregroundColor: _usesRoyalTopBar
            ? Colors.white
            : HospitalityColors.ink,
        surfaceTintColor: Colors.transparent,
        title: selected == 0 && branches.isNotEmpty
            ? _royalBranchPicker()
            : Text(
                items[selected].$2,
                style: GoogleFonts.dmSans(
                  color: _usesRoyalTopBar
                      ? Colors.white
                      : HospitalityColors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
        actions: [
          if (branchesLoading)
            const Padding(
              padding: EdgeInsets.all(14),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (branches.isNotEmpty && wide && selected != 0)
            _branchSelector(),
          if (!wide && branches.isNotEmpty && selected != 0)
            PopupMenuButton<String>(
              tooltip: 'Select branch',
              icon: const Icon(Icons.store_mall_directory_outlined),
              initialValue: branchId,
              onSelected: _selectBranch,
              itemBuilder: (_) => branches
                  .map(
                    (branch) => PopupMenuItem<String>(
                      value: (branch['_id'] ?? '').toString(),
                      child: Text((branch['name'] ?? 'Branch').toString()),
                    ),
                  )
                  .toList(),
            ),
          if (!wide && _allowedPages(role).contains(11))
            IconButton(
              tooltip: 'Printer Setup',
              onPressed: () => setState(() => selected = 11),
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.print_outlined),
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: '${LocalStorage.getPrinterConfig()['mac'] ?? ''}'
                                .trim()
                                .isNotEmpty
                            ? const Color(0xFF059669)
                            : const Color(0xFF94A3B8),
                        border: Border.all(color: Colors.white, width: 1.2),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          IconButton(
            tooltip: 'Plans & Online Activation',
            onPressed: () => context.push('/subscription'),
            icon: const Icon(Icons.workspace_premium_rounded, color: Color(0xFFFFB076)),
          ),
          IconButton(
            onPressed: () => setState(() => data = _load()),
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Sign out',
            onPressed: () async {
              await LocalStorage.clearToken();
              if (!mounted) return;
              context.go('/admin/login');
            },
            icon: const Icon(Icons.logout_rounded),
          ),
          const SizedBox(width: 10),
        ],
      ),
      SliverPadding(
        padding: selected == 0 || selected == 1 || selected == 3
            ? EdgeInsets.zero
            : EdgeInsets.all(wide ? 28 : 18),
        sliver: SliverToBoxAdapter(
          child: selected == 0
              ? _dashboard(wide: false)
              : selected <= 11
              ? AdminOperationsPanel(
                  page: selected,
                  data: data,
                  reload: () => setState(() => data = _load()),
                  branchId: branchId,
                  initialPosTableId: activePosTableId,
                  onOpenTablePos: (tId) => setState(() {
                    activePosTableId = tId;
                    selected = 5;
                  }),
                  onBackToTables: () => setState(() => selected = 3),
                )
              : const SizedBox.shrink(),
        ),
      ),
    ],
  );
  Widget _dashboard({bool wide = false}) =>
      FutureBuilder<List<List<Map<String, dynamic>>>>(
    future: data,
    builder: (_, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(50),
            child: CircularProgressIndicator(),
          ),
        );
      }
      if (snapshot.hasError) {
        return Center(child: Text(RestaurantApi.messageFor(snapshot.error!)));
      }
      final orders = snapshot.data![0];
      final menu = snapshot.data![1];
      final tables = snapshot.data![2];
      final allPaid = orders
          .where((order) => order['paymentStatus'] == 'Paid')
          .toList();
      final now = DateTime.now();
      bool isRecentOrder(Map<String, dynamic> o) {
        final dt = DateTime.tryParse('${o['createdAt'] ?? ''}')?.toLocal();
        return dt != null && now.difference(dt) <= const Duration(hours: 18);
      }
      final paid = allPaid.where((order) {
        final createdAt = DateTime.tryParse('${order['createdAt'] ?? ''}')?.toLocal();
        return createdAt != null &&
            createdAt.year == now.year &&
            createdAt.month == now.month &&
            createdAt.day == now.day;
      }).toList();
      final unpaid = orders
          .where(
            (order) =>
                order['paymentStatus'] != 'Paid' &&
                order['status'] != 'Cancelled' &&
                isRecentOrder(order),
          )
          .toList();
      final active = orders
          .where((order) =>
              !['Paid', 'Cancelled'].contains(order['status']) &&
              order['paymentStatus'] != 'Paid' &&
              isRecentOrder(order))
          .length;
      final ready = orders
          .where((order) =>
              order['status'] == 'Ready' &&
              order['paymentStatus'] != 'Paid' &&
              isRecentOrder(order))
          .length;
      final occupied = tables
          .where((table) => table['status'] == 'Occupied')
          .length;
      final sales = paid.fold<double>(
        0,
        (sum, order) => sum + (order['total'] as num? ?? 0).toDouble(),
      );
      final dishSales = <String, int>{};
      final customerVisits = <String, Map<String, dynamic>>{};
      for (final order in allPaid) {
        final phone = '${order['customerPhone'] ?? ''}'.trim();
        if (phone.isNotEmpty) {
          final customer = customerVisits.putIfAbsent(
            phone,
            () => {
              'name': order['customerName'] ?? 'Guest',
              'visits': 0,
              'spend': 0.0,
              'favorites': <String, int>{},
            },
          );
          customer['visits'] = (customer['visits'] as int) + 1;
          customer['spend'] =
              (customer['spend'] as double) +
              (order['total'] as num? ?? 0).toDouble();
        }
        for (final raw in (order['items'] as List? ?? const [])) {
          if (raw is! Map) continue;
          final item = Map<String, dynamic>.from(raw);
          final menuItem = item['menuItem'];
          final name = menuItem is Map
              ? '${menuItem['name'] ?? 'Menu item'}'
              : '${item['name'] ?? 'Menu item'}';
          dishSales[name] =
              (dishSales[name] ?? 0) + (item['quantity'] as num? ?? 0).toInt();
          if (phone.isNotEmpty) {
            final favourites =
                customerVisits[phone]!['favorites'] as Map<String, int>;
            favourites[name] =
                (favourites[name] ?? 0) +
                (item['quantity'] as num? ?? 0).toInt();
          }
        }
      }
      final rankedDishes = dishSales.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      final menuNames = menu
          .map((item) => '${item['name'] ?? 'Menu item'}')
          .toList();
      final lowSelling = menuNames
        ..sort((a, b) => (dishSales[a] ?? 0).compareTo(dishSales[b] ?? 0));
      final regulars =
          customerVisits.values
              .where((customer) => (customer['visits'] as int) > 1)
              .toList()
            ..sort(
              (a, b) => (b['visits'] as int).compareTo(a['visits'] as int),
            );
      final cleaning = tables
          .where((table) => table['status'] == 'Cleaning')
          .length;
      final unavailable = menu
          .where((item) => item['isAvailable'] == false)
          .length;
      final pending = orders
          .where((order) => order['status'] == 'Pending')
          .length;
      if (wide) {
        return _desktopExecutiveDashboard(
          now: now,
          sales: sales,
          active: active,
          pending: pending,
          ready: ready,
          occupied: occupied,
          totalTables: tables.length,
          paidCount: paid.length,
          unpaidCount: unpaid.length,
          cleaning: cleaning,
          unavailable: unavailable,
          rankedDishes: rankedDishes,
          lowSellingCount: lowSelling.length,
          regularsCount: regulars.length,
          trackedDishesCount: dishSales.length,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _royalDashboardHeader(active: active, now: now),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 0),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 390 ? 4 : 2;
                    final gap = 10.0;
                    final width =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        SizedBox(
                          width: width,
                          child: RoyalMetricCard(
                            icon: Icons.currency_rupee_rounded,
                            iconColor: const Color(0xFF21854A),
                            label:
                                'Today'
                                's sales',
                            value: 'Rs ${sales.toStringAsFixed(0)}',
                            detail: 'Paid today',
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: RoyalMetricCard(
                            icon: Icons.shopping_bag_outlined,
                            iconColor: const Color(0xFF245DE8),
                            label: 'Active orders',
                            value: '$active',
                            detail: '$pending new',
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: RoyalMetricCard(
                            icon: Icons.table_restaurant_outlined,
                            iconColor: const Color(0xFF7140C5),
                            label: 'Occupied tables',
                            value: '$occupied / ${tables.length}',
                            detail: 'Live dining',
                          ),
                        ),
                        SizedBox(
                          width: width,
                          child: RoyalMetricCard(
                            icon: Icons.receipt_long_outlined,
                            iconColor: const Color(0xFFD16B22),
                            label: 'Avg. bill value',
                            value: paid.isEmpty
                                ? 'Rs 0'
                                : 'Rs ${(sales / paid.length).toStringAsFixed(0)}',
                            detail: 'Today',
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _dashboardActionChip(
                        icon: Icons.receipt_long_rounded,
                        color: HospitalityColors.saffron,
                        label: 'Live Orders',
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => selected = 1);
                        },
                      ),
                      const SizedBox(width: 8),
                      _dashboardActionChip(
                        icon: Icons.table_restaurant_rounded,
                        color: const Color(0xFF245DE8),
                        label: 'Floor Tables',
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => selected = 3);
                        },
                      ),
                      const SizedBox(width: 8),
                      _dashboardActionChip(
                        icon: Icons.restaurant_menu_rounded,
                        color: const Color(0xFF21854A),
                        label: 'Menu & Dishes',
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => selected = 2);
                        },
                      ),
                      const SizedBox(width: 8),
                      _dashboardActionChip(
                        icon: Icons.soup_kitchen_rounded,
                        color: const Color(0xFFD92D20),
                        label: 'Kitchen KDS',
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => selected = 4);
                        },
                      ),
                      const SizedBox(width: 8),
                      _dashboardActionChip(
                        icon: Icons.analytics_rounded,
                        color: const Color(0xFF7140C5),
                        label: 'Reports & Revenue',
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => selected = 10);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                _commandCenterRow(orders, tables),
                const SizedBox(height: 20),
                const RoyalSectionHeading(
                  title: 'Live overview',
                  actionLabel: 'View all',
                ),
                const SizedBox(height: 10),
                _royalGrid([
                  RoyalInsightTile(
                    icon: Icons.assignment_outlined,
                    color: const Color(0xFF1D9250),
                    title: 'Active orders',
                    value: '$active',
                  ),
                  RoyalInsightTile(
                    icon: Icons.room_service_outlined,
                    color: const Color(0xFF2764D9),
                    title: 'Ready orders',
                    value: '$ready',
                  ),
                  RoyalInsightTile(
                    icon: Icons.receipt_long_outlined,
                    color: const Color(0xFFD65031),
                    title: 'Unpaid orders',
                    value: '${unpaid.length}',
                  ),
                  RoyalInsightTile(
                    icon: Icons.soup_kitchen_outlined,
                    color: const Color(0xFF7140C5),
                    title: 'Kitchen pending',
                    value: '$pending',
                  ),
                ]),
                const SizedBox(height: 22),
                RoyalSectionHeading(
                  title: 'Insights',
                  actionLabel: 'This week',
                  onAction: () {},
                ),
                const SizedBox(height: 10),
                _royalGrid([
                  RoyalInsightTile(
                    icon: Icons.workspace_premium_outlined,
                    color: const Color(0xFF5D9E30),
                    title: 'Top selling dishes',
                    value: '${rankedDishes.length} tracked',
                  ),
                  RoyalInsightTile(
                    icon: Icons.trending_down_rounded,
                    color: const Color(0xFFD92D20),
                    title: 'Low selling dishes',
                    value: '${lowSelling.length} tracked',
                  ),
                  RoyalInsightTile(
                    icon: Icons.groups_outlined,
                    color: const Color(0xFF2378D4),
                    title: 'Repeat customers',
                    value: '${regulars.length} guests',
                  ),
                  RoyalInsightTile(
                    icon: Icons.favorite_border_rounded,
                    color: const Color(0xFFE64D75),
                    title: 'Favourite dishes',
                    value: '${dishSales.length} dishes',
                  ),
                  RoyalInsightTile(
                    icon: Icons.account_balance_wallet_outlined,
                    color: const Color(0xFF6E43C1),
                    title: 'Paid vs pending',
                    value: '${paid.length} / ${unpaid.length}',
                  ),
                  RoyalInsightTile(
                    icon: Icons.pending_actions_outlined,
                    color: const Color(0xFF285DE5),
                    title: 'Pending orders',
                    value: '$pending',
                  ),
                  RoyalInsightTile(
                    icon: Icons.cleaning_services_outlined,
                    color: const Color(0xFF119A9C),
                    title: 'Cleaning tables',
                    value: '$cleaning',
                  ),
                  RoyalInsightTile(
                    icon: Icons.inventory_2_outlined,
                    color: const Color(0xFF6F7782),
                    title: 'Unavailable items',
                    value: '$unavailable',
                  ),
                ]),
                const SizedBox(height: 22),
                RoyalSectionHeading(
                  title: 'Top selling dishes',
                  actionLabel: 'Full report',
                  onAction: () => setState(() => selected = 10),
                ),
                const SizedBox(height: 10),
                RoyalAdminSurface(
                  child: rankedDishes.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'Orders will reveal your top-selling dishes here.',
                          ),
                        )
                      : Column(
                          children: rankedDishes.take(3).toList().indexed.map((
                            entry,
                          ) {
                            final dish = entry.$2;
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFFFFF0D3),
                                child: Text('${entry.$1 + 1}'),
                              ),
                              title: Text(
                                dish.key,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text('${dish.value} orders'),
                              trailing: const Icon(
                                Icons.chevron_right_rounded,
                                color: RoyalAdminColors.gold,
                              ),
                            );
                          }).toList(),
                        ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _desktopExecutiveDashboard({
    required DateTime now,
    required double sales,
    required int active,
    required int pending,
    required int ready,
    required int occupied,
    required int totalTables,
    required int paidCount,
    required int unpaidCount,
    required int cleaning,
    required int unavailable,
    required List<MapEntry<String, int>> rankedDishes,
    required int lowSellingCount,
    required int regularsCount,
    required int trackedDishesCount,
  }) {
    final greeting = now.hour < 12
        ? 'Good morning'
        : now.hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    final avgBill = paidCount == 0 ? 0.0 : sales / paidCount;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final dateLabel = '${now.day} ${months[now.month - 1]} ${now.year}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Executive Welcome Strip
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$greeting, ${userName.isEmpty ? 'Owner' : userName}',
                    style: GoogleFonts.dmSans(
                      color: const Color(0xFF0F172A),
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Live restaurant pulse for $dateLabel • $active active orders in progress',
                    style: GoogleFonts.dmSans(
                      color: const Color(0xFF64748B),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _desktopQuickPill(
                  icon: Icons.receipt_long_rounded,
                  label: 'Live Orders',
                  onTap: () => setState(() => selected = 1),
                ),
                _desktopQuickPill(
                  icon: Icons.table_restaurant_rounded,
                  label: 'Floor Plan',
                  onTap: () => setState(() => selected = 3),
                ),
                _desktopQuickPill(
                  icon: Icons.soup_kitchen_rounded,
                  label: 'Kitchen KDS',
                  onTap: () => setState(() => selected = 4),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 22),
        // 4-Column Shadcn KPI Grid
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 900 ? 4 : 2;
            const gap = 16.0;
            final cardW = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(
                  width: cardW,
                  child: DesktopKpiCard(
                    icon: Icons.currency_rupee_rounded,
                    accent: const Color(0xFF059669),
                    tint: const Color(0xFFECFDF5),
                    label: "Today's Revenue",
                    value: '₹${sales.toStringAsFixed(0)}',
                    badge: '$paidCount paid',
                    onTap: () => setState(() => selected = 10),
                  ),
                ),
                SizedBox(
                  width: cardW,
                  child: DesktopKpiCard(
                    icon: Icons.shopping_bag_outlined,
                    accent: const Color(0xFF2563EB),
                    tint: const Color(0xFFEFF6FF),
                    label: 'Active Orders',
                    value: '$active',
                    badge: '$pending new',
                    onTap: () => setState(() => selected = 1),
                  ),
                ),
                SizedBox(
                  width: cardW,
                  child: DesktopKpiCard(
                    icon: Icons.table_restaurant_outlined,
                    accent: const Color(0xFFD97706),
                    tint: const Color(0xFFFFFBEB),
                    label: 'Occupied Tables',
                    value: '$occupied / $totalTables',
                    badge: '$cleaning cleaning',
                    onTap: () => setState(() => selected = 3),
                  ),
                ),
                SizedBox(
                  width: cardW,
                  child: DesktopKpiCard(
                    icon: Icons.receipt_long_outlined,
                    accent: const Color(0xFFDC2626),
                    tint: const Color(0xFFFEF2F2),
                    label: 'Avg. Bill Value',
                    value: '₹${avgBill.toStringAsFixed(0)}',
                    badge: '$unpaidCount unpaid',
                    onTap: () => setState(() => selected = 10),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        // Quiet, minimal live operations summary bar (AI insights live in Reports)
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (pending > 0 || unpaidCount > 0)
                          ? const Color(0xFFD97706)
                          : const Color(0xFF059669),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${pending > 0 ? '$pending KOT waiting · ' : ''}'
                    '${unavailable > 0 ? '$unavailable sold out · ' : ''}'
                    '${unpaidCount > 0 ? '$unpaidCount unpaid bill(s) open' : 'All operations running smoothly'}',
                    style: const TextStyle(
                      color: Color(0xFF334155),
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFF0F172A),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => setState(() => selected = 10),
                icon: const Icon(Icons.bar_chart_rounded, size: 16),
                label: const Text(
                  'Reports & Insights',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        // 2-Column Bento Grid
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Left Bento Column (Floor & Operations)
            Expanded(
              flex: 7,
              child: Column(
                children: [
                  _desktopBentoCard(
                    title: 'Live Kitchen & Floor',
                    subtitle: 'Pending items & billing status',
                    actionLabel: 'Open Orders',
                    onAction: () => setState(() => selected = 1),
                    child: LayoutBuilder(
                      builder: (context, c) {
                        const gap = 12.0;
                        final w = (c.maxWidth - gap) / 2;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            _desktopMiniStat(
                              width: w,
                              icon: Icons.soup_kitchen_rounded,
                              color: const Color(0xFF7C3AED),
                              title: 'Kitchen Pending',
                              value: '$pending',
                              onTap: () => setState(() => selected = 4),
                            ),
                            _desktopMiniStat(
                              width: w,
                              icon: Icons.room_service_rounded,
                              color: const Color(0xFF2563EB),
                              title: 'Ready to Serve',
                              value: '$ready',
                              onTap: () => setState(() => selected = 6),
                            ),
                            _desktopMiniStat(
                              width: w,
                              icon: Icons.payments_outlined,
                              color: const Color(0xFFDC2626),
                              title: 'Unpaid Bills',
                              value: '$unpaidCount',
                              onTap: () => setState(() => selected = 1),
                            ),
                            _desktopMiniStat(
                              width: w,
                              icon: Icons.cleaning_services_outlined,
                              color: const Color(0xFF0D9488),
                              title: 'Tables Cleaning',
                              value: '$cleaning',
                              onTap: () => setState(() => selected = 3),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            // Right Bento Column (Top Dishes & Quick Launch)
            Expanded(
              flex: 5,
              child: Column(
                children: [
                  _desktopBentoCard(
                    title: 'Top Selling Dishes',
                    subtitle: 'Best performers from paid orders',
                    actionLabel: 'Report',
                    onAction: () => setState(() => selected = 10),
                    child: rankedDishes.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Center(
                              child: Text(
                                'Completed orders will populate your bestseller leaderboard here.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.dmSans(
                                  color: const Color(0xFF64748B),
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          )
                        : Column(
                            children: rankedDishes.take(5).toList().indexed.map(
                              (entry) {
                                final rank = entry.$1 + 1;
                                final dish = entry.$2;
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 26,
                                        height: 26,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: rank == 1
                                              ? const Color(0xFFFEF3C7)
                                              : Colors.white,
                                          borderRadius:
                                              BorderRadius.circular(7),
                                          border: Border.all(
                                            color: rank == 1
                                                ? const Color(0xFFF59E0B)
                                                : const Color(0xFFE2E8F0),
                                          ),
                                        ),
                                        child: Text(
                                          '#$rank',
                                          style: GoogleFonts.dmSans(
                                            color: rank == 1
                                                ? const Color(0xFFB45309)
                                                : const Color(0xFF475569),
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          dish.key,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.dmSans(
                                            color: const Color(0xFF0F172A),
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${dish.value} sold',
                                        style: GoogleFonts.dmSans(
                                          color: const Color(0xFF16A34A),
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ).toList(),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _desktopQuickPill({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => OutlinedButton.icon(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      backgroundColor: Colors.white,
      foregroundColor: const Color(0xFF0F172A),
      side: const BorderSide(color: Color(0xFFE2E8F0)),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    icon: Icon(icon, size: 16, color: const Color(0xFF475569)),
    label: Text(
      label,
      style: GoogleFonts.dmSans(fontSize: 13, fontWeight: FontWeight.w600),
    ),
  );

  Widget _desktopBentoCard({
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    required Widget child,
  }) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFE2E8F0)),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.025),
          blurRadius: 10,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.dmSans(
                      color: const Color(0xFF0F172A),
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: GoogleFonts.dmSans(
                      color: const Color(0xFF64748B),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(
                onPressed: onAction,
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFD92D20),
                  textStyle: GoogleFonts.dmSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(actionLabel),
                    const SizedBox(width: 3),
                    const Icon(Icons.arrow_forward_rounded, size: 14),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        child,
      ],
    ),
  );

  Widget _desktopMiniStat({
    required double width,
    required IconData icon,
    required Color color,
    required String title,
    required String value,
    VoidCallback? onTap,
  }) => SizedBox(
    width: width,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(
                      color: const Color(0xFF64748B),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(
                      color: const Color(0xFF0F172A),
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _desktopShortcutChip({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: const Color(0xFF334155)),
          const SizedBox(width: 7),
          Text(
            label,
            style: GoogleFonts.dmSans(
              color: const Color(0xFF0F172A),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _royalDashboardHeader({
    required int active,
    required DateTime now,
  }) => SizedBox(
    height: 212,
    width: double.infinity,
    child: DecoratedBox(
      decoration: const BoxDecoration(color: RoyalAdminColors.navy),
      child: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _RoyalArchPainter()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 60, 24, 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Namaste, Owner',
                        style: GoogleFonts.inter(
                          color: RoyalAdminColors.goldLight,
                          fontSize: 23,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Here is what is happening at your\nrestaurant today.',
                        style: TextStyle(color: Colors.white70, fontSize: 12),
                      ),
                      const Spacer(),
                      Text(
                        '$active active orders',
                        style: const TextStyle(
                          color: Color(0xFF9BE6B4),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  margin: const EdgeInsets.only(top: 22),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: RoyalAdminColors.ivory,
                    border: Border.all(
                      color: RoyalAdminColors.gold.withValues(alpha: .65),
                    ),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.calendar_month_outlined,
                        color: RoyalAdminColors.gold,
                        size: 19,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        '${now.day} ${_monthName(now.month)} ${now.year}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  Widget _commandCenterRow(
    List<Map<String, dynamic>> orders,
    List<Map<String, dynamic>> tables,
  ) {
    final now = DateTime.now();
    final dayTotals = <String, double>{};
    final dayLabels = <String>[];
    for (int i = 6; i >= 0; i--) {
      final d = now.subtract(Duration(days: i));
      final key =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      dayTotals[key] = 0;
      dayLabels.add(key);
    }
    final tableTotals = <String, double>{};
    for (final o in orders) {
      if (o['paymentStatus'] == 'Paid') {
        final created = DateTime.tryParse('${o['createdAt'] ?? ''}')?.toLocal();
        if (created != null) {
          final k =
              '${created.year}-${created.month.toString().padLeft(2, '0')}-${created.day.toString().padLeft(2, '0')}';
          if (dayTotals.containsKey(k)) {
            dayTotals[k] =
                (dayTotals[k] ?? 0) + ((o['total'] as num?)?.toDouble() ?? 0);
          }
        }
      } else if (o['status'] != 'Cancelled') {
        final tid = o['tableId'] is Map
            ? '${o['tableId']['_id'] ?? ''}'
            : '${o['tableId'] ?? ''}';
        if (tid.isNotEmpty) {
          tableTotals[tid] =
              (tableTotals[tid] ?? 0) + ((o['total'] as num?)?.toDouble() ?? 0);
        }
      }
    }
    final maxVal = dayTotals.values.fold<double>(
      1,
      (m, v) => v > m ? v : m,
    );
    final runningTables = tables
        .where(
          (t) =>
              t['status'] == 'Occupied' ||
              (tableTotals['${t['_id']}'] ?? 0) > 0,
        )
        .toList();

    final chartCard = Container(
      padding: const EdgeInsets.all(18),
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
              const Icon(
                Icons.bar_chart_rounded,
                color: Color(0xFFD92D20),
                size: 19,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  '7-Day Live Revenue',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => selected = 10),
                child: const Text('Full Reports →'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 145,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: dayLabels.map((k) {
                final val = dayTotals[k] ?? 0;
                final h = (val / maxVal) * 100;
                final shortDate = k.substring(5);
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          val >= 1000
                              ? '${(val / 1000).toStringAsFixed(1)}k'
                              : val.toStringAsFixed(0),
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4B5563),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          height: h.clamp(6, 100),
                          decoration: BoxDecoration(
                            color: k == dayLabels.last
                                ? const Color(0xFFD92D20)
                                : const Color(0xFF2563EB),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          shortDate,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF6B7280),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );

    final runningCard = Container(
      padding: const EdgeInsets.all(18),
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
              const Icon(
                Icons.table_restaurant_rounded,
                color: Color(0xFFD97706),
                size: 19,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Running Tables (${runningTables.length})',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => selected = 3),
                child: const Text('Floor Plan →'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (runningTables.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 34),
              child: Center(
                child: Text(
                  'All tables are currently free.',
                  style: TextStyle(color: Color(0xFF6B7280), fontSize: 13),
                ),
              ),
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: runningTables.take(8).map((t) {
                final tid = '${t['_id']}';
                final tot = tableTotals[tid] ?? 0;
                return InkWell(
                  onTap: () => setState(() {
                    activePosTableId = tid;
                    selected = 5;
                  }),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF08A),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFEAB308)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${t['name']}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                            color: Color(0xFF713F12),
                          ),
                        ),
                        Text(
                          '₹${tot.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 11.5,
                            color: Color(0xFF854D0E),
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
    );

    return LayoutBuilder(
      builder: (_, box) {
        if (box.maxWidth >= 820) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: chartCard),
              const SizedBox(width: 14),
              Expanded(flex: 2, child: runningCard),
            ],
          );
        }
        return Column(
          children: [
            chartCard,
            const SizedBox(height: 14),
            runningCard,
          ],
        );
      },
    );
  }

  Widget _dashboardActionChip({
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: color.withValues(alpha: 0.3)),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(
                color: HospitalityColors.ink,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _royalGrid(List<Widget> children) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 900 ? 4 : 2;
      final gap = 10.0;
      final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: children
            .map((child) => SizedBox(width: width, child: child))
            .toList(),
      );
    },
  );

  String _monthName(int month) => const [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ][month - 1];
  // ignore: unused_element
  Widget _insightCard(
    String title,
    String subtitle,
    IconData icon,
    double width,
    List<(String, String)> rows,
    Color accent,
  ) => Container(
    width: width,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: HospitalityColors.surface,
      borderRadius: BorderRadius.circular(HospitalityRadius.medium),
      border: Border.all(color: HospitalityColors.outline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: accent, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No data yet',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          ...rows.indexed.map(
            (entry) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: HospitalityColors.canvas,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '${entry.$1 + 1}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      entry.$2.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      entry.$2.$2,
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(color: accent),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  // ignore: unused_element
  Widget _metric(
    String label,
    String value,
    IconData icon,
    double width,
    Color iconBackground,
    Color iconColor,
  ) => Container(
    width: width,
    constraints: const BoxConstraints(minHeight: 116),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: HospitalityColors.surface,
      borderRadius: BorderRadius.circular(HospitalityRadius.medium),
      border: Border.all(color: HospitalityColors.outline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconBackground,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: iconColor, size: 19),
            ),
            const Spacer(),
            const Icon(
              Icons.north_east_rounded,
              size: 15,
              color: HospitalityColors.mutedInk,
            ),
          ],
        ),
        const SizedBox(height: 12),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: Theme.of(context).textTheme.headlineSmall),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

class _RoyalArchPainter extends CustomPainter {
  const _RoyalArchPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final gold = Paint()
      ..color = RoyalAdminColors.gold.withValues(alpha: .58)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final faint = Paint()
      ..color = RoyalAdminColors.gold.withValues(alpha: .14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final center = size.width / 2;
    final arch = Path()
      ..moveTo(16, 92)
      ..cubicTo(16, 28, center - 92, 48, center, 8)
      ..cubicTo(center + 92, 48, size.width - 16, 28, size.width - 16, 92);
    canvas.drawPath(arch, gold);
    canvas.drawLine(const Offset(16, 0), const Offset(16, 92), faint);
    canvas.drawLine(
      Offset(size.width - 16, 0),
      Offset(size.width - 16, 92),
      faint,
    );
    canvas.drawCircle(Offset(center, 34), 13, faint);
    canvas.drawCircle(const Offset(16, 92), 4, gold);
    canvas.drawCircle(Offset(size.width - 16, 92), 4, gold);
  }

  @override
  bool shouldRepaint(covariant _RoyalArchPainter oldDelegate) => false;
}
