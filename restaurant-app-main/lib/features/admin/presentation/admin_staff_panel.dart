import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/network/restaurant_api.dart';
import '../../../core/theme/headless_select_field.dart';

class AdminStaffPanel extends StatefulWidget {
  const AdminStaffPanel({super.key, required this.branchId});
  final String? branchId;
  @override
  State<AdminStaffPanel> createState() => _AdminStaffPanelState();
}

class _AdminStaffPanelState extends State<AdminStaffPanel> {
  List<Map<String, dynamic>> staff = [], roles = [];
  bool loading = true;
  String query = '', roleFilter = 'All';
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminStaffPanel oldWidget) {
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
      final data = await Future.wait([
        RestaurantApi.getStaffUsers(branchId: widget.branchId),
        RestaurantApi.getAssignableRoles(),
      ]);
      if (mounted)
        setState(() {
          staff = data[0];
          roles = data[1];
          loading = false;
          if (roleFilter != 'All' && !roles.any((r) => r['name'] == roleFilter))
            roleFilter = 'All';
        });
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        _message(RestaurantApi.messageFor(e));
      }
    }
  }

  List<Map<String, dynamic>> get _effectiveRoles {
    if (roles.isNotEmpty) return roles;
    return const [
      {'_id': 'Kitchen', 'name': 'Kitchen'},
      {'_id': 'Waiter', 'name': 'Waiter'},
      {'_id': 'Cashier', 'name': 'Cashier'},
      {'_id': 'Manager', 'name': 'Manager'},
    ];
  }

  @override
  Widget build(BuildContext context) {
    final active = staff.where((u) => u['status'] == 'Active').length;
    final visible = staff.where((u) {
      final role = u['role'] is Map ? '${u['role']['name']}' : '';
      final text = '${u['name']} ${u['phone']} ${u['email'] ?? ''}'
          .toLowerCase();
      return text.contains(query.toLowerCase()) &&
          (roleFilter == 'All' || role == roleFilter);
    }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Staff Management',
                style: GoogleFonts.dmSans(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF0F172A),
                  letterSpacing: -0.4,
                ),
              ),
            ),
            FilledButton.icon(
              onPressed: () => _staffDialog(),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('Add Staff Member'),
            ),
            const SizedBox(width: 6),
            IconButton(
              onPressed: _load,
              tooltip: 'Refresh',
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ['All', ..._effectiveRoles.map((r) => '${r['name']}')]
              .map((v) {
                final selectedRole = roleFilter == v;
                return ChoiceChip(
                  label: Text(v),
                  selected: selectedRole,
                  selectedColor: const Color(0xFF0F172A),
                  backgroundColor: Colors.white,
                  labelStyle: GoogleFonts.dmSans(
                    color: selectedRole
                        ? Colors.white
                        : const Color(0xFF334155),
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                  side: BorderSide(
                    color: selectedRole
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFE2E8F0),
                  ),
                  onSelected: (_) => setState(() => roleFilter = v),
                );
              })
              .toList(),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: 360,
          child: TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: InputDecoration(
              filled: true,
              fillColor: Colors.white,
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Search name, phone or email...',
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
        ),
        const SizedBox(height: 14),
        if (loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(45),
              child: CircularProgressIndicator(),
            ),
          )
        else
          _staffGrid(visible),
      ],
    );
  }

  Widget _staffGrid(List<Map<String, dynamic>> records) => LayoutBuilder(
    builder: (_, box) {
      if (records.isEmpty)
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(42),
          decoration: _box(),
          child: const Text(
            'No staff members found.',
            textAlign: TextAlign.center,
          ),
        );
      final columns = box.maxWidth >= 1100
          ? 3
          : box.maxWidth >= 700
          ? 2
          : 1;
      final width = (box.maxWidth - (columns - 1) * 14) / columns;
      return Wrap(
        spacing: 14,
        runSpacing: 14,
        children: records
            .map((u) => SizedBox(width: width, child: _staffCard(u)))
            .toList(),
      );
    },
  );
  Widget _staffCard(Map<String, dynamic> user) {
    final role = user['role'] is Map ? '${user['role']['name']}' : 'Staff';
    final status = '${user['status'] ?? 'Inactive'}';
    final active = status == 'Active';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _box(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: const Color(0xFFFFF1D6),
                child: Text(
                  _initials('${user['name']}'),
                  style: const TextStyle(
                    color: Color(0xFFD66A2C),
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${user['name']}',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      role,
                      style: const TextStyle(color: Color(0xFF667085)),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color:
                      (active
                              ? const Color(0xFF2F8A61)
                              : const Color(0xFFC84435))
                          .withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: active
                        ? const Color(0xFF2F8A61)
                        : const Color(0xFFC84435),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 26),
          _detail(Icons.phone_outlined, '${user['phone'] ?? '—'}'),
          _detail(Icons.email_outlined, '${user['email'] ?? 'No email'}'),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _staffDialog(user: user),
                  icon: const Icon(Icons.edit_outlined, size: 17),
                  label: const Text('Edit'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD92D20),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => _permissionsDialog(user),
                  icon: const Icon(Icons.verified_user_outlined, size: 17),
                  label: const Text('Rights'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _detail(IconData icon, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Row(
      children: [
        Icon(icon, size: 17, color: const Color(0xFF667085)),
        const SizedBox(width: 8),
        Expanded(child: Text(value, overflow: TextOverflow.ellipsis)),
      ],
    ),
  );
  Future<void> _staffDialog({Map<String, dynamic>? user}) async {
    final editing = user != null;
    final name = TextEditingController(text: user?['name']?.toString() ?? ''),
        phone = TextEditingController(text: user?['phone']?.toString() ?? ''),
        email = TextEditingController(text: user?['email']?.toString() ?? ''),
        password = TextEditingController();
    final availableRoles = _effectiveRoles;
    String? roleId = editing && user['role'] is Map
        ? '${user['role']['_id']}'
        : '${availableRoles.first['_id']}';
    String status = '${user?['status'] ?? 'Active'}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (_, setDialog) => AlertDialog(
          title: Text(editing ? 'Edit staff' : 'Add staff member'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Full name'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phone,
                    enabled: !editing,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Mobile number',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email (optional)',
                    ),
                  ),
                  if (!editing) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: password,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Temporary password',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  HeadlessSelectField<String?>(
                    label: 'Role / Designation',
                    prefixIcon: Icons.badge_outlined,
                    value: roleId,
                    items: availableRoles
                        .map(
                          (r) => HeadlessSelectItem(
                            value: '${r['_id']}',
                            label: '${r['name']}',
                            subtitle: r['name'] == 'Waiter'
                                ? 'Take table orders, manage floor service'
                                : r['name'] == 'Kitchen'
                                ? 'View live KDS, mark items cooking and ready'
                                : r['name'] == 'Cashier'
                                ? 'Settle bills and handle payments'
                                : 'Manager access to restaurant',
                            icon: r['name'] == 'Waiter'
                                ? Icons.room_service_rounded
                                : r['name'] == 'Kitchen'
                                ? Icons.soup_kitchen_rounded
                                : r['name'] == 'Cashier'
                                ? Icons.point_of_sale_rounded
                                : Icons.manage_accounts_rounded,
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setDialog(() => roleId = v),
                  ),
                  if (editing) ...[
                    HeadlessSelectField<String>(
                      label: 'Account status',
                      prefixIcon: Icons.shield_outlined,
                      value: status,
                      items: const [
                        HeadlessSelectItem(
                          value: 'Active',
                          label: 'Active (Can login and work)',
                          icon: Icons.check_circle_rounded,
                          iconColor: Color(0xFF16A34A),
                        ),
                        HeadlessSelectItem(
                          value: 'Inactive',
                          label: 'Inactive (Login disabled)',
                          icon: Icons.pause_circle_rounded,
                          iconColor: Color(0xFFF59E0B),
                        ),
                        HeadlessSelectItem(
                          value: 'Suspended',
                          label: 'Suspended',
                          icon: Icons.block_rounded,
                          iconColor: Color(0xFFDC2626),
                        ),
                      ],
                      onChanged: (v) => setDialog(() => status = v ?? 'Active'),
                    ),
                  ],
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
              child: Text(editing ? 'Save changes' : 'Create staff'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    if (name.text.trim().length < 2 ||
        roleId == null ||
        (!editing &&
            (phone.text.trim().length < 10 || password.text.length < 6))) {
      _message('Enter valid staff details, role and 6+ character password.');
      return;
    }
    try {
      if (editing) {
        await RestaurantApi.updateStaffUser('${user['_id']}', {
          'name': name.text.trim(),
          if (email.text.trim().isNotEmpty) 'email': email.text.trim(),
          'role': roleId,
          'status': status,
        });
      } else {
        await RestaurantApi.createStaffUser({
          'branchId': widget.branchId,
          'name': name.text.trim(),
          'phone': phone.text.trim(),
          if (email.text.trim().isNotEmpty) 'email': email.text.trim(),
          'password': password.text,
          'role': roleId,
          'status': 'Active',
        });
      }
      await _load();
      if (mounted)
        _message(editing ? 'Staff updated.' : 'Staff account created.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Future<void> _permissionsDialog(Map<String, dynamic> user) async {
    final existing = user['permissions'] is Map
        ? Map<String, dynamic>.from(user['permissions'] as Map)
        : <String, dynamic>{};
    final perms = <String, bool>{
      'canGiveDiscount': existing['canGiveDiscount'] != false,
      'canCancelOrder': existing['canCancelOrder'] != false,
      'canHoldOrder': existing['canHoldOrder'] != false,
      'canPrintBill': existing['canPrintBill'] != false,
      'canViewReports': existing['canViewReports'] == true,
      'canManageCashRegister': existing['canManageCashRegister'] == true,
    };
    const labels = <String, (String, String)>{
      'canGiveDiscount': ('Allow Manual Discounts', 'Can apply POS bill discounts or complimentary'),
      'canCancelOrder': ('Allow Order / KOT Cancel', 'Can void or cancel active kitchen orders'),
      'canHoldOrder': ('Allow Hold / Recall Order', 'Can park and resume POS bills'),
      'canPrintBill': ('Allow Print Bill & KOT', 'Can print 80mm receipts & WhatsApp eBills'),
      'canViewReports': ('Access Sales & GST Reports', 'Can open Executive Dashboard & Reports'),
      'canManageCashRegister': ('Manage Cash Register (Z-Report)', 'Can open/close shift & add petty expenses'),
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) => AlertDialog(
          title: Text('User Rights · ${user['name'] ?? 'Staff'}'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: labels.entries.map((entry) {
                  final k = entry.key;
                  final info = entry.value;
                  return CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeColor: const Color(0xFFD92D20),
                    value: perms[k] ?? false,
                    title: Text(
                      info.$1,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    subtitle: Text(
                      info.$2,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onChanged: (v) => setDlg(() => perms[k] = v ?? false),
                  );
                }).toList(),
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
              child: const Text('Save Rights'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    try {
      await RestaurantApi.updateStaffUser('${user['_id']}', {
        'permissions': perms,
      });
      await _load();
      if (mounted) _message('Permissions updated for ${user['name']}.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    return parts.take(2).map((p) => p[0].toUpperCase()).join();
  }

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
  BoxDecoration _box() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: const Color(0xFFE6DED2)),
  );
  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
  );
}
