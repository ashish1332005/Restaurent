import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/hospitality_theme.dart';

class DesktopNavSection {
  const DesktopNavSection({required this.title, required this.pages});
  final String title;
  final List<int> pages;
}

class DesktopAdminSidebar extends StatelessWidget {
  const DesktopAdminSidebar({
    super.key,
    required this.items,
    required this.allowedPages,
    required this.selected,
    required this.collapsed,
    required this.userName,
    required this.userRole,
    required this.onSelect,
    required this.onToggleCollapse,
    required this.onSignOut,
    this.restaurantName,
    this.restaurantLogoUrl,
  });

  final List<(IconData, String)> items;
  final List<int> allowedPages;
  final int selected;
  final bool collapsed;
  final String userName;
  final String userRole;
  final ValueChanged<int> onSelect;
  final VoidCallback onToggleCollapse;
  final VoidCallback onSignOut;
  final String? restaurantName;
  final String? restaurantLogoUrl;

  static const _sections = <DesktopNavSection>[
    DesktopNavSection(title: 'DAILY', pages: [0, 5, 3, 1, 4, 6]),
    DesktopNavSection(title: 'MANAGE', pages: [2, 7, 8, 9]),
    DesktopNavSection(title: 'BUSINESS', pages: [10, 11]),
  ];

  @override
  Widget build(BuildContext context) {
    final allowedSet = allowedPages.toSet();
    final initial = userName.trim().isEmpty
        ? 'O'
        : userName.trim()[0].toUpperCase();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      width: collapsed ? 76 : 256,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          right: BorderSide(color: Color(0xFFE5E7EB), width: 1),
        ),
      ),
      child: Column(
        children: [
          // Petpooja-Style Red Brand Header
          Container(
            height: 60,
            color: const Color(0xFFD92D20),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: collapsed ? 12 : 16),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: (restaurantLogoUrl ?? '').trim().isNotEmpty
                        ? Image.network(
                            restaurantLogoUrl!.trim(),
                            width: 34,
                            height: 34,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Icon(
                              Icons.restaurant_rounded,
                              color: Color(0xFFD92D20),
                              size: 20,
                            ),
                          )
                        : const Icon(
                            Icons.restaurant_rounded,
                            color: Color(0xFFD92D20),
                            size: 20,
                          ),
                  ),
                  if (!collapsed) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (restaurantName ?? '').trim().isNotEmpty
                                ? restaurantName!.trim()
                                : 'Mehmaan POS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.dmSans(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          Text(
                            'Powered by Mehmaan OS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.dmSans(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Collapse sidebar',
                      onPressed: onToggleCollapse,
                      icon: const Icon(
                        Icons.menu_open_rounded,
                        color: Colors.white,
                        size: 19,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ],
              ),
            ),
          ),
          if (collapsed)
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: IconButton(
                tooltip: 'Expand sidebar',
                onPressed: onToggleCollapse,
                icon: const Icon(
                  Icons.keyboard_double_arrow_right_rounded,
                  color: Color(0xFF6B7280),
                  size: 18,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          // Grouped Nav Links
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
              children: [
                for (final section in _sections) ...[
                  if (section.pages.any(allowedSet.contains)) ...[
                    if (!collapsed)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                        child: Text(
                          section.title,
                          style: GoogleFonts.dmSans(
                            color: const Color(0xFF64748B),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                          ),
                        ),
                      )
                    else
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Divider(
                          height: 1,
                          indent: 12,
                          endIndent: 12,
                          color: Color(0xFFE5E7EB),
                        ),
                      ),
                    for (final page in section.pages)
                      if (allowedSet.contains(page))
                        _SidebarNavItem(
                          icon: items[page].$1,
                          label: items[page].$2,
                          active: selected == page,
                          collapsed: collapsed,
                          onTap: () => onSelect(page),
                        ),
                  ],
                ],
              ],
            ),
          ),
          // Profile Footer
          Container(
            padding: EdgeInsets.all(collapsed ? 10 : 12),
            decoration: const BoxDecoration(
              color: Color(0xFFF9FAFB),
              border: Border(
                top: BorderSide(color: Color(0xFFE5E7EB), width: 1),
              ),
            ),
            child: collapsed
                ? Tooltip(
                    message: 'Sign out ($userName)',
                    child: InkWell(
                      onTap: onSignOut,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.logout_rounded,
                          color: Color(0xFFD92D20),
                          size: 18,
                        ),
                      ),
                    ),
                  )
                : Row(
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: const Color(0xFFFEF2F2),
                        child: Text(
                          initial,
                          style: GoogleFonts.dmSans(
                            color: const Color(0xFFD92D20),
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              userName.isEmpty ? 'Owner' : userName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.dmSans(
                                color: const Color(0xFF111827),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              userRole.isEmpty ? 'Admin' : userRole,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.dmSans(
                                color: const Color(0xFF6B7280),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Sign out',
                        onPressed: onSignOut,
                        icon: const Icon(
                          Icons.logout_rounded,
                          color: Color(0xFF6B7280),
                          size: 18,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _SidebarNavItem extends StatefulWidget {
  const _SidebarNavItem({
    required this.icon,
    required this.label,
    required this.active,
    required this.collapsed,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  State<_SidebarNavItem> createState() => _SidebarNavItemState();
}

class _SidebarNavItemState extends State<_SidebarNavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.active
        ? const Color(0xFFFEF2F2)
        : _hovered
        ? const Color(0xFFF3F4F6)
        : Colors.transparent;
    final fg = widget.active
        ? const Color(0xFFD92D20)
        : _hovered
        ? const Color(0xFF111827)
        : const Color(0xFF4B5563);

    final child = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.only(bottom: 3),
          padding: EdgeInsets.symmetric(
            horizontal: widget.collapsed ? 0 : 12,
            vertical: 10,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(9),
            border: widget.active
                ? Border.all(
                    color: const Color(0xFFFECACA),
                    width: 1,
                  )
                : null,
          ),
          child: widget.collapsed
              ? Center(
                  child: Icon(
                    widget.icon,
                    size: 20,
                    color: fg,
                  ),
                )
              : Row(
                  children: [
                    Icon(
                      widget.icon,
                      size: 18,
                      color: fg,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.dmSans(
                          color: fg,
                          fontSize: 13.5,
                          fontWeight: widget.active
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (widget.active)
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(
                          color: Color(0xFFD92D20),
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );

    if (widget.collapsed) {
      return Tooltip(message: widget.label, child: child);
    }
    return child;
  }
}

class DesktopCommandTopBar extends StatelessWidget {
  const DesktopCommandTopBar({
    super.key,
    required this.pageTitle,
    required this.branches,
    required this.branchId,
    required this.branchesLoading,
    required this.canTakeOrder,
    required this.onSelectBranch,
    required this.onOpenSearch,
    required this.onTakeOrder,
    required this.onOpenPlans,
    required this.onRefresh,
    this.pendingOrdersCount = 0,
    this.onOpenOrders,
    this.onOpenTables,
  });

  final String pageTitle;
  final List<Map<String, dynamic>> branches;
  final String? branchId;
  final bool branchesLoading;
  final bool canTakeOrder;
  final ValueChanged<String?> onSelectBranch;
  final VoidCallback onOpenSearch;
  final VoidCallback onTakeOrder;
  final VoidCallback onOpenPlans;
  final VoidCallback onRefresh;
  final int pendingOrdersCount;
  final VoidCallback? onOpenOrders;
  final VoidCallback? onOpenTables;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1),
        ),
      ),
      child: Row(
        children: [
          // Breadcrumb & Live badge
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Workspace',
                style: GoogleFonts.dmSans(
                  color: const Color(0xFF64748B),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: Color(0xFF94A3B8),
                ),
              ),
              Text(
                pageTitle,
                style: GoogleFonts.dmSans(
                  color: const Color(0xFF0F172A),
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Live',
                      style: GoogleFonts.dmSans(
                        color: const Color(0xFF047857),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(width: 24),
          // Command Palette Trigger
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: InkWell(
                  onTap: onOpenSearch,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.search_rounded,
                          size: 17,
                          color: Color(0xFF64748B),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Quick jump to orders, menu, tables...',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.dmSans(
                              color: const Color(0xFF94A3B8),
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Text(
                            'Ctrl K',
                            style: GoogleFonts.dmSans(
                              color: const Color(0xFF64748B),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 16),
          // Right Controls
          if (branchesLoading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (branches.isNotEmpty)
            Container(
              height: 36,
              constraints: const BoxConstraints(maxWidth: 185),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: branchId,
                  isExpanded: true,
                  icon: const Icon(
                    Icons.unfold_more_rounded,
                    size: 16,
                    color: Color(0xFF64748B),
                  ),
                  style: GoogleFonts.dmSans(
                    color: const Color(0xFF0F172A),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  items: branches
                      .map(
                        (branch) => DropdownMenuItem(
                          value: '${branch['_id']}',
                          child: Row(
                            children: [
                              const Icon(
                                Icons.storefront_outlined,
                                size: 15,
                                color: Color(0xFF64748B),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${branch['name'] ?? 'Branch'}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: onSelectBranch,
                ),
              ),
            ),
          if (onOpenTables != null) ...[
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: onOpenTables,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF1F2937),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.table_restaurant_rounded, size: 16),
              label: Text(
                'Tables',
                style: GoogleFonts.dmSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          if (canTakeOrder) ...[
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: onTakeOrder,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD92D20),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.point_of_sale_rounded, size: 17),
              label: Text(
                'New Order',
                style: GoogleFonts.dmSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
          if (onOpenOrders != null) ...[
            const SizedBox(width: 6),
            IconButton(
              tooltip: pendingOrdersCount > 0
                  ? '$pendingOrdersCount pending order(s)'
                  : 'Live orders',
              onPressed: onOpenOrders,
              icon: Badge(
                isLabelVisible: pendingOrdersCount > 0,
                backgroundColor: const Color(0xFFD92D20),
                label: Text('$pendingOrdersCount'),
                child: Icon(
                  pendingOrdersCount > 0
                      ? Icons.notifications_active_rounded
                      : Icons.notifications_none_rounded,
                  color: pendingOrdersCount > 0
                      ? const Color(0xFFD92D20)
                      : const Color(0xFF475569),
                  size: 21,
                ),
              ),
            ),
          ],
          const SizedBox(width: 2),
          IconButton(
            tooltip: 'Plans & Billing',
            onPressed: onOpenPlans,
            icon: const Icon(
              Icons.workspace_premium_rounded,
              color: Color(0xFFD97706),
              size: 20,
            ),
          ),
          IconButton(
            tooltip: 'Refresh data',
            onPressed: onRefresh,
            icon: const Icon(
              Icons.refresh_rounded,
              color: Color(0xFF475569),
              size: 20,
            ),
          ),
        ],
      ),
    );
  }
}

class DesktopKpiCard extends StatefulWidget {
  const DesktopKpiCard({
    super.key,
    required this.icon,
    required this.accent,
    required this.label,
    required this.value,
    required this.badge,
    this.tint,
    this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String label;
  final String value;
  final String badge;
  final Color? tint;
  final VoidCallback? onTap;

  @override
  State<DesktopKpiCard> createState() => _DesktopKpiCardState();
}

class _DesktopKpiCardState extends State<DesktopKpiCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bgColor = widget.tint ?? widget.accent.withValues(alpha: 0.08);
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: _hovered
                  ? widget.accent.withValues(alpha: 0.45)
                  : const Color(0xFFE2E8F0),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A)
                    .withValues(alpha: _hovered ? 0.06 : 0.025),
                blurRadius: _hovered ? 16 : 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: widget.accent.withValues(alpha: 0.18),
                      ),
                    ),
                    child: Icon(widget.icon, color: widget.accent, size: 20),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: widget.accent.withValues(alpha: 0.20),
                      ),
                    ),
                    child: Text(
                      widget.badge,
                      style: GoogleFonts.dmSans(
                        color: widget.accent,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                widget.label,
                style: GoogleFonts.dmSans(
                  color: const Color(0xFF334155),
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.dmSans(
                  color: const Color(0xFF0F172A),
                  fontSize: 25,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> showDesktopCommandPalette({
  required BuildContext context,
  required List<(IconData, String)> items,
  required List<int> allowedPages,
  required ValueChanged<int> onSelectPage,
  required VoidCallback onRefresh,
  required VoidCallback onOpenPlans,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.38),
    builder: (_) => _CommandPaletteModal(
      items: items,
      allowedPages: allowedPages,
      onSelectPage: onSelectPage,
      onRefresh: onRefresh,
      onOpenPlans: onOpenPlans,
    ),
  );
}

class _CommandPaletteModal extends StatefulWidget {
  const _CommandPaletteModal({
    required this.items,
    required this.allowedPages,
    required this.onSelectPage,
    required this.onRefresh,
    required this.onOpenPlans,
  });

  final List<(IconData, String)> items;
  final List<int> allowedPages;
  final ValueChanged<int> onSelectPage;
  final VoidCallback onRefresh;
  final VoidCallback onOpenPlans;

  @override
  State<_CommandPaletteModal> createState() => _CommandPaletteModalState();
}

class _CommandPaletteModalState extends State<_CommandPaletteModal> {
  final _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filteredPages = widget.allowedPages.where((page) {
      if (q.isEmpty) return true;
      return widget.items[page].$2.toLowerCase().contains(q);
    }).toList();

    return Dialog(
      backgroundColor: Colors.white,
      elevation: 20,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 460),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(
                children: [
                  const Icon(
                    Icons.search_rounded,
                    color: Color(0xFF64748B),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      autofocus: true,
                      onChanged: (v) => setState(() => _query = v),
                      decoration: InputDecoration(
                        hintText: 'Jump to page or action...',
                        hintStyle: GoogleFonts.dmSans(
                          color: const Color(0xFF94A3B8),
                          fontSize: 14,
                        ),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: Color(0xFF64748B),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: Color(0xFFE2E8F0)),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(8),
                children: [
                  if (filteredPages.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
                      child: Text(
                        'PAGES',
                        style: GoogleFonts.dmSans(
                          color: const Color(0xFF94A3B8),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    for (final page in filteredPages)
                      ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        leading: Icon(
                          widget.items[page].$1,
                          size: 18,
                          color: HospitalityColors.ink,
                        ),
                        title: Text(
                          widget.items[page].$2,
                          style: GoogleFonts.dmSans(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: const Icon(
                          Icons.north_east_rounded,
                          size: 15,
                          color: Color(0xFF94A3B8),
                        ),
                        onTap: () {
                          Navigator.pop(context);
                          widget.onSelectPage(page);
                        },
                      ),
                  ],
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                    child: Text(
                      'QUICK ACTIONS',
                      style: GoogleFonts.dmSans(
                        color: const Color(0xFF94A3B8),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    leading: const Icon(
                      Icons.refresh_rounded,
                      size: 18,
                      color: Color(0xFF2563EB),
                    ),
                    title: Text(
                      'Refresh live orders & tables',
                      style: GoogleFonts.dmSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      widget.onRefresh();
                    },
                  ),
                  ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    leading: const Icon(
                      Icons.workspace_premium_rounded,
                      size: 18,
                      color: Color(0xFFD97706),
                    ),
                    title: Text(
                      'Open Plans & Subscription',
                      style: GoogleFonts.dmSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      widget.onOpenPlans();
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
