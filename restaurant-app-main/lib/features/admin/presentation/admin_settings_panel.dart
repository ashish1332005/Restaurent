import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/network/restaurant_api.dart';
import '../../../core/services/report_download_service.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/services/location_service.dart';
import 'printer_setup_panel.dart';

class AdminSettingsPanel extends StatefulWidget {
  const AdminSettingsPanel({super.key, required this.branchId});
  final String? branchId;
  @override
  State<AdminSettingsPanel> createState() => _AdminSettingsPanelState();
}

class _AdminSettingsPanelState extends State<AdminSettingsPanel> {
  final formKey = GlobalKey<FormState>();
  bool loading = true, saving = false;
  Map<String, dynamic> restaurant = {}, branch = {};
  PlatformFile? logoFile;
  Uint8List? logoBytes;
  String logoUrl = '';
  PlatformFile? upiQrFile;
  Uint8List? upiQrBytes;
  String upiQrImageUrl = '';
  String headerStyle = 'dark';
  String menuLayout = 'list';
  bool showLogo = true;
  bool showImages = true;
  int _settingsTab = 0;
  late final String role;
  final name = TextEditingController(),
      header = TextEditingController(),
      radius = TextEditingController(),
      latitude = TextEditingController(),
      longitude = TextEditingController(),
      currency = TextEditingController(),
      tax = TextEditingController(),
      primary = TextEditingController(),
      secondary = TextEditingController(),
      accent = TextEditingController(),
      branchName = TextEditingController(),
      address = TextEditingController(),
      city = TextEditingController(),
      state = TextEditingController(),
      zipcode = TextEditingController(),
      country = TextEditingController(),
      phone = TextEditingController(),
      email = TextEditingController(),
      timezone = TextEditingController(),
      upiId = TextEditingController(),
      upiPayeeName = TextEditingController(),
      gstNumber = TextEditingController(),
      fssaiNumber = TextEditingController(),
      invoiceHeader = TextEditingController(),
      invoiceFooter = TextEditingController();
  bool get canEditRestaurant =>
      ['Admin', 'Restaurant Admin', 'Super Admin'].contains(role);
  @override
  void initState() {
    super.initState();
    role = LocalStorage.getRole() ?? '';
    _load();
  }

  @override
  void didUpdateWidget(covariant AdminSettingsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchId != widget.branchId) _load();
  }

  @override
  void dispose() {
    for (final c in [
      name,
      header,
      radius,
      latitude,
      longitude,
      currency,
      tax,
      primary,
      secondary,
      accent,
      branchName,
      address,
      city,
      state,
      zipcode,
      country,
      phone,
      email,
      timezone,
      upiId,
      upiPayeeName,
      gstNumber,
      fssaiNumber,
      invoiceHeader,
      invoiceFooter,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.branchId == null) {
      if (mounted) setState(() => loading = false);
      return;
    }
    setState(() => loading = true);
    try {
      final restaurants = await RestaurantApi.getRestaurants();
      final profile = LocalStorage.getCustomerProfile() ?? const {};
      final restaurantId = '${profile['restaurantId'] ?? ''}';
      restaurant =
          restaurants.where((r) => '${r['_id']}' == restaurantId).isNotEmpty
          ? restaurants.firstWhere((r) => '${r['_id']}' == restaurantId)
          : (restaurants.isEmpty ? <String, dynamic>{} : restaurants.first);
      final branches = restaurant.isEmpty
          ? const <Map<String, dynamic>>[]
          : await RestaurantApi.getBranches('${restaurant['_id']}');
      branch =
          branches.where((b) => '${b['_id']}' == widget.branchId).isNotEmpty
          ? branches.firstWhere((b) => '${b['_id']}' == widget.branchId)
          : (branches.isEmpty ? <String, dynamic>{} : branches.first);
      _fill();
      if (mounted) setState(() => loading = false);
    } catch (e) {
      if (mounted) {
        setState(() => loading = false);
        _message(RestaurantApi.messageFor(e));
      }
    }
  }

  void _fill() {
    final branding = restaurant['menuBranding'] is Map
            ? restaurant['menuBranding'] as Map
            : const {},
        settings = restaurant['settings'] is Map
            ? restaurant['settings'] as Map
            : const {},
        geo = restaurant['geoLocation'] is Map
            ? restaurant['geoLocation'] as Map
            : const {},
        location = branch['location'] is Map
            ? branch['location'] as Map
            : const {},
        contact = branch['contact'] is Map
            ? branch['contact'] as Map
            : const {};
    name.text = '${restaurant['name'] ?? ''}';
    header.text = '${branding['menuHeaderText'] ?? ''}';
    primary.text = '${branding['primaryColor'] ?? '#EA580C'}';
    secondary.text = '${branding['secondaryColor'] ?? '#16A34A'}';
    accent.text = '${branding['accentColor'] ?? '#F59E0B'}';
    final hs = '${branding['headerStyle'] ?? 'dark'}';
    headerStyle = ['dark', 'brand', 'light'].contains(hs) ? hs : 'dark';
    final ml = '${branding['menuLayout'] ?? 'list'}';
    menuLayout = ['list', 'grid', 'compact'].contains(ml) ? ml : 'list';
    showLogo = branding['showLogo'] != false;
    showImages = branding['showImages'] != false;
    radius.text = '${restaurant['orderRadiusMeters'] ?? 100}';
    latitude.text = '${geo['latitude'] ?? ''}';
    longitude.text = '${geo['longitude'] ?? ''}';
    currency.text = '${settings['currency'] ?? 'INR'}';
    tax.text = '${settings['taxRate'] ?? 0}';
    branchName.text = '${branch['name'] ?? ''}';
    address.text = '${location['address'] ?? ''}';
    city.text = '${location['city'] ?? ''}';
    state.text = '${location['state'] ?? ''}';
    zipcode.text = '${location['zipcode'] ?? ''}';
    country.text = '${location['country'] ?? 'India'}';
    phone.text = '${contact['phone'] ?? ''}';
    email.text = '${contact['email'] ?? ''}';
    timezone.text = '${branch['timezone'] ?? 'Asia/Kolkata'}';
    upiId.text = '${branch['upiId'] ?? ''}';
    upiPayeeName.text = '${branch['upiPayeeName'] ?? ''}';
    gstNumber.text = '${branch['gstNumber'] ?? ''}';
    fssaiNumber.text = '${branch['fssaiNumber'] ?? ''}';
    invoiceHeader.text = '${branch['invoiceHeader'] ?? ''}';
    invoiceFooter.text = '${branch['invoiceFooter'] ?? ''}';
    final rawLogo = '${restaurant['logo'] ?? ''}'.trim();
    logoUrl = rawLogo == 'no-logo.png' ? '' : rawLogo;
    logoFile = null;
    logoBytes = null;
    upiQrImageUrl = '${branch['upiQrImageUrl'] ?? ''}';
    upiQrFile = null;
    upiQrBytes = null;
  }

  @override
  Widget build(BuildContext context) {
    const tabMeta = <(IconData, String)>[
      (Icons.storefront_outlined, 'General'),
      (Icons.palette_outlined, 'QR Menu'),
      (Icons.receipt_long_outlined, 'Billing & UPI'),
      (Icons.apps_outlined, 'More'),
      (Icons.print_outlined, 'Printer'),
    ];
    return Form(
      key: formKey,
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
                      'Settings',
                      style: GoogleFonts.inter(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Choose a tab below to update your restaurant, QR menu or billing.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              if (restaurant.isNotEmpty) ...[
                _tag('${restaurant['subscriptionPlan'] ?? 'Basic'}'),
                const SizedBox(width: 6),
              ],
              IconButton(
                tooltip: 'Refresh',
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Simple 4-tab switcher so Settings never feels lengthy
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (int i = 0; i < tabMeta.length; i++)
                  ChoiceChip(
                    avatar: Icon(
                      tabMeta[i].$1,
                      size: 16,
                      color: _settingsTab == i
                          ? Colors.white
                          : const Color(0xFF475569),
                    ),
                    label: Text(
                      tabMeta[i].$2,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _settingsTab == i
                            ? Colors.white
                            : const Color(0xFF1E293B),
                      ),
                    ),
                    selected: _settingsTab == i,
                    selectedColor: const Color(0xFFD92D20),
                    backgroundColor: Colors.transparent,
                    showCheckmark: false,
                    side: BorderSide.none,
                    onSelected: (_) => setState(() => _settingsTab = i),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(45),
                child: CircularProgressIndicator(),
              ),
            )
          else ...[
            if (_settingsTab == 0)
              LayoutBuilder(
                builder: (_, box) {
                  final wide = box.maxWidth >= 900;
                  final rCard = _restaurantCard();
                  final bCard = _branchCard();
                  return wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: rCard),
                            const SizedBox(width: 14),
                            Expanded(child: bCard),
                          ],
                        )
                      : Column(
                          children: [
                            rCard,
                            const SizedBox(height: 14),
                            bCard,
                          ],
                        );
                },
              )
            else if (_settingsTab == 1)
              _card('Customer QR Menu Appearance', [
                TextFormField(
                  controller: header,
                  enabled: canEditRestaurant,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'QR Menu Tagline',
                    hintText: 'e.g. Fresh food, made for your table',
                  ),
                ),
                const SizedBox(height: 14),
                _qrMenuCustomizer(),
              ])
            else if (_settingsTab == 2)
              LayoutBuilder(
                builder: (_, box) {
                  final wide = box.maxWidth >= 900;
                  final pCard = _paymentCard();
                  final gCard = _gstBillCard();
                  return wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: pCard),
                            const SizedBox(width: 14),
                            Expanded(child: gCard),
                          ],
                        )
                      : Column(
                          children: [
                            pCard,
                            const SizedBox(height: 14),
                            gCard,
                          ],
                        );
                },
              )
            else if (_settingsTab == 3)
              _moreActionsCard()
            else
              PrinterSetupPanel(restaurantName: name.text),
            if (_settingsTab != 3 && _settingsTab != 4) ...[
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFD92D20),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                  ),
                  onPressed: saving ? null : _save,
                  icon: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text(
                    'Save Changes',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
  Future<void> _pickUpiQr() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (file == null) return;
      final length = await file.length();
      if (length > 3 * 1024 * 1024) {
        _message('Choose an image smaller than 3 MB.');
        return;
      }
      final bytes = await file.readAsBytes();
      setState(() {
        upiQrFile = file;
        upiQrBytes = bytes;
      });
    } catch (e) {
      _message('Error selecting QR image: $e');
    }
  }

  Widget _paymentCard() => _card('PhonePe / UPI Direct Payment (0% Fee)', [
    Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: const Text(
        'Add your PhonePe / GPay / Paytm UPI ID and/or upload your PhonePe QR code photo. Customers will see it on their digital bill and pay directly to your bank account with 0% commission.',
        style: TextStyle(fontSize: 12.5, color: Color(0xFF475569), height: 1.4),
      ),
    ),
    const SizedBox(height: 14),
    TextFormField(
      controller: upiId,
      decoration: const InputDecoration(
        labelText: 'Merchant UPI ID (PhonePe / GPay / Paytm)',
        hintText: 'e.g. myrestaurant@ybl or 9876543210@ibl',
        prefixIcon: Icon(Icons.account_balance_wallet_outlined),
      ),
    ),
    const SizedBox(height: 10),
    TextFormField(
      controller: upiPayeeName,
      decoration: const InputDecoration(
        labelText: 'Account / Merchant Name (Shown in UPI App)',
        hintText: 'e.g. Royal Bites Restaurant',
        prefixIcon: Icon(Icons.storefront_outlined),
      ),
    ),
    const SizedBox(height: 14),
    Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 96,
          height: 96,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: upiQrBytes != null
              ? Image.memory(upiQrBytes!, fit: BoxFit.cover)
              : upiQrImageUrl.isNotEmpty
              ? Image.network(
                  RestaurantApi.mediaUrl(upiQrImageUrl),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.qr_code_2_rounded,
                    size: 40,
                    color: Color(0xFF94A3B8),
                  ),
                )
              : const Icon(
                  Icons.qr_code_2_rounded,
                  size: 40,
                  color: Color(0xFF94A3B8),
                ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'PhonePe / UPI Standee QR Image (Optional)',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              const SizedBox(height: 4),
              const Text(
                'Upload your PhonePe/Paytm QR screenshot or photo so customers can scan & pay directly.',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _pickUpiQr,
                    icon: const Icon(Icons.upload_file_rounded, size: 17),
                    label: Text(
                      upiQrBytes != null || upiQrImageUrl.isNotEmpty
                          ? 'Change PhonePe QR'
                          : 'Upload PhonePe QR',
                    ),
                  ),
                  if (upiQrBytes != null || upiQrImageUrl.isNotEmpty)
                    OutlinedButton(
                      onPressed: () => setState(() {
                        upiQrFile = null;
                        upiQrBytes = null;
                        upiQrImageUrl = '';
                      }),
                      child: const Text('Remove'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  ]);

  Widget _restaurantCard() => _card('Restaurant Profile', [
    TextFormField(
      controller: name,
      enabled: canEditRestaurant,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(labelText: 'Restaurant name'),
    ),
    const SizedBox(height: 12),
    Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8F1),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: logoBytes != null
                ? Image.memory(
                    logoBytes!,
                    width: 68,
                    height: 68,
                    fit: BoxFit.cover,
                  )
                : logoUrl.isNotEmpty && logoUrl != 'no-logo.png'
                ? Image.network(
                    RestaurantApi.mediaUrl(logoUrl),
                    width: 68,
                    height: 68,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox(
                      width: 68,
                      height: 68,
                      child: Icon(Icons.storefront_rounded),
                    ),
                  )
                : const SizedBox(
                    width: 68,
                    height: 68,
                    child: Icon(Icons.storefront_rounded, size: 34),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Restaurant logo',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  logoFile?.name ?? 'JPEG, PNG or WebP • max 3 MB',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: !canEditRestaurant
                ? null
                : () async {
                    final file = await FilePicker.pickFile(
                      type: FileType.custom,
                      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
                    );
                    if (file == null) return;
                    final length = await file.length();
                    if (length > 3 * 1024 * 1024) {
                      _message('Choose an image smaller than 3 MB.');
                      return;
                    }
                    final bytes = await file.readAsBytes();
                    setState(() {
                      logoFile = file;
                      logoBytes = bytes;
                    });
                  },
            child: Text(logoUrl.isEmpty ? 'Choose' : 'Replace'),
          ),
        ],
      ),
    ),
    const SizedBox(height: 10),
    Row(
      children: [
        Expanded(
          child: TextFormField(
            controller: currency,
            enabled: canEditRestaurant,
            decoration: const InputDecoration(labelText: 'Currency'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextFormField(
            controller: tax,
            enabled: canEditRestaurant,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Default tax %'),
          ),
        ),
      ],
    ),
    const SizedBox(height: 10),
    TextFormField(
      controller: radius,
      enabled: canEditRestaurant,
      keyboardType: TextInputType.number,
      decoration: const InputDecoration(
        labelText: 'Allowed ordering radius (metres)',
        helperText: 'Leave latitude/longitude empty to allow ordering without GPS restrictions.',
      ),
    ),
    const SizedBox(height: 10),
    Row(
      children: [
        Expanded(
          child: TextFormField(
            controller: latitude,
            enabled: canEditRestaurant,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Latitude (GPS)',
              hintText: 'e.g. 25.182540',
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextFormField(
            controller: longitude,
            enabled: canEditRestaurant,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Longitude (GPS)',
              hintText: 'e.g. 75.834190',
            ),
          ),
        ),
      ],
    ),
    const SizedBox(height: 10),
    Row(
      children: [
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: canEditRestaurant ? _captureCurrentLocation : null,
            icon: const Icon(Icons.my_location_rounded, size: 18),
            label: const Text('Capture Current GPS Location'),
          ),
        ),
        if (latitude.text.trim().isNotEmpty && longitude.text.trim().isNotEmpty) ...[
          const SizedBox(width: 8),
          IconButton.filledTonal(
            tooltip: 'Verify pin on Google Maps',
            onPressed: () {
              final url = Uri.parse(
                'https://www.google.com/maps/search/?api=1&query=${latitude.text.trim()},${longitude.text.trim()}',
              );
              launchUrl(url, mode: LaunchMode.externalApplication);
            },
            icon: const Icon(Icons.map_outlined, size: 20),
          ),
        ],
      ],
    ),
  ]);
  Widget _branchCard() => _card('Branch Details', [
    TextFormField(
      controller: branchName,
      decoration: const InputDecoration(labelText: 'Branch name'),
    ),
    const SizedBox(height: 10),
    TextFormField(
      controller: address,
      decoration: const InputDecoration(labelText: 'Address'),
    ),
    const SizedBox(height: 10),
    Row(
      children: [
        Expanded(
          child: TextFormField(
            controller: city,
            decoration: const InputDecoration(labelText: 'City'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextFormField(
            controller: state,
            decoration: const InputDecoration(labelText: 'State'),
          ),
        ),
      ],
    ),
    const SizedBox(height: 10),
    Row(
      children: [
        Expanded(
          child: TextFormField(
            controller: zipcode,
            decoration: const InputDecoration(labelText: 'PIN code'),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: TextFormField(
            controller: country,
            decoration: const InputDecoration(labelText: 'Country'),
          ),
        ),
      ],
    ),
    const SizedBox(height: 10),
    TextFormField(
      controller: phone,
      keyboardType: TextInputType.phone,
      decoration: const InputDecoration(labelText: 'Branch phone'),
    ),
    const SizedBox(height: 10),
    TextFormField(
      controller: email,
      keyboardType: TextInputType.emailAddress,
      decoration: const InputDecoration(labelText: 'Branch email'),
    ),
    const SizedBox(height: 10),
    TextFormField(
      controller: timezone,
      decoration: const InputDecoration(
        labelText: 'Timezone',
        helperText: 'Example: Asia/Kolkata',
      ),
    ),
  ]);

  Widget _gstBillCard() => _card('GST Bill & Receipt Details', [
    TextFormField(
      controller: gstNumber,
      decoration: const InputDecoration(
        labelText: 'GSTIN (printed on GST bills)',
      ),
    ),
    const SizedBox(height: 10),
    TextFormField(
      controller: fssaiNumber,
      decoration: const InputDecoration(
        labelText: 'FSSAI License No.',
      ),
    ),
    const SizedBox(height: 10),
    TextFormField(
      controller: invoiceHeader,
      decoration: const InputDecoration(
        labelText: 'Bill Header Note (optional)',
        hintText: 'e.g. Pure Veg Family Restaurant',
      ),
    ),
    const SizedBox(height: 10),
    TextFormField(
      controller: invoiceFooter,
      decoration: const InputDecoration(
        labelText: 'Bill Footer Message',
        hintText: 'e.g. Thank you for dining with us! Visit again.',
      ),
    ),
  ]);

  Widget _moreActionsCard() {
    final actions = <(IconData, String, String, Color, VoidCallback)>[
      (
        Icons.bolt_rounded,
        'Plans & Billing',
        'View or upgrade your Mehmaan OS plan (${restaurant['subscriptionPlan'] ?? 'Basic'}).',
        const Color(0xFFD92D20),
        () => context.push('/subscription'),
      ),
      if (canEditRestaurant) ...[
        (
          Icons.local_offer_outlined,
          'Coupons & Offers',
          'Create % or flat ₹ discount codes for customers.',
          const Color(0xFF059669),
          _openCouponsDialog,
        ),
        (
          Icons.add_business_outlined,
          'Add New Branch / Outlet',
          'Open another outlet under the same restaurant account.',
          const Color(0xFF2563EB),
          _addBranchDialog,
        ),
        (
          Icons.cloud_download_outlined,
          'Download Full Backup (JSON)',
          'Save menu, tables, staff, inventory & orders locally.',
          const Color(0xFF7C3AED),
          _downloadFullBackup,
        ),
      ],
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: actions.map((a) {
        return SizedBox(
          width: 300,
          child: InkWell(
            onTap: a.$5,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: _box(),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: a.$4.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(a.$1, color: a.$4, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.$2,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          a.$3,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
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
      }).toList(),
    );
  }
  Color _hexColor(String raw, Color fallback) {
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length != 6) return fallback;
    final val = int.tryParse('FF$cleaned', radix: 16);
    return val == null ? fallback : Color(val);
  }

  Widget _qrMenuCustomizer() {
    final pColor = _hexColor(primary.text, const Color(0xFFEA580C));
    final sColor = _hexColor(secondary.text, const Color(0xFF16A34A));
    final aColor = _hexColor(accent.text, const Color(0xFFF59E0B));

    const presets = [
      ('Royal Spice', '#EA580C', '#16A34A', '#F59E0B', 'dark'),
      ('Petpooja Red', '#D92D20', '#16A34A', '#F59E0B', 'brand'),
      ('Emerald Cafe', '#059669', '#0D9488', '#F59E0B', 'brand'),
      ('Midnight Gold', '#B45309', '#16A34A', '#D97706', 'dark'),
      ('Ocean Bistro', '#2563EB', '#16A34A', '#38BDF8', 'light'),
      ('Rose Lounge', '#BE123C', '#16A34A', '#F43F5E', 'dark'),
    ];

    final headerBg = headerStyle == 'brand'
        ? pColor
        : headerStyle == 'light'
        ? Colors.white
        : const Color(0xFF18181B);
    final headerFg = headerStyle == 'light'
        ? const Color(0xFF0F172A)
        : Colors.white;
    final headerSub = headerStyle == 'light'
        ? const Color(0xFF64748B)
        : Colors.white.withValues(alpha: 0.78);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.palette_outlined, size: 18, color: pColor),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'QR Menu Theme & UI Customizer',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ),
              Text(
                'Live on Customer QR',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: sColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            '1-Click Color Themes',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF475569),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: presets.map((preset) {
              final swatch = _hexColor(preset.$2, pColor);
              final selected =
                  primary.text.trim().toUpperCase() == preset.$2.toUpperCase();
              return InkWell(
                onTap: !canEditRestaurant
                    ? null
                    : () => setState(() {
                        primary.text = preset.$2;
                        secondary.text = preset.$3;
                        accent.text = preset.$4;
                        headerStyle = preset.$5;
                      }),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? swatch.withValues(alpha: 0.14)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: selected ? swatch : const Color(0xFFCBD5E1),
                      width: selected ? 1.5 : 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: swatch,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        preset.$1,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: primary,
                  enabled: canEditRestaurant,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Primary',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(12),
                      child: CircleAvatar(radius: 6, backgroundColor: pColor),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: secondary,
                  enabled: canEditRestaurant,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Secondary',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(12),
                      child: CircleAvatar(radius: 6, backgroundColor: sColor),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextFormField(
                  controller: accent,
                  enabled: canEditRestaurant,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Accent',
                    prefixIcon: Padding(
                      padding: const EdgeInsets.all(12),
                      child: CircleAvatar(radius: 6, backgroundColor: aColor),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Header Style',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final opt in [
                        ('dark', 'Dark Luxury'),
                        ('brand', 'Brand Color'),
                        ('light', 'Clean Light'),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                          selected: headerStyle == opt.$1,
                          onSelected: !canEditRestaurant
                              ? null
                              : (_) => setState(() => headerStyle = opt.$1),
                        ),
                    ],
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Menu Layout',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final opt in [
                        ('list', 'List Cards'),
                        ('grid', '2-Col Grid'),
                        ('compact', 'Compact'),
                      ])
                        ChoiceChip(
                          label: Text(opt.$2, style: const TextStyle(fontSize: 12)),
                          selected: menuLayout == opt.$1,
                          onSelected: !canEditRestaurant
                              ? null
                              : (_) => setState(() => menuLayout = opt.$1),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              FilterChip(
                label: const Text('Show Logo in Header', style: TextStyle(fontSize: 12)),
                selected: showLogo,
                onSelected: !canEditRestaurant
                    ? null
                    : (v) => setState(() => showLogo = v),
              ),
              FilterChip(
                label: const Text('Show Dish Photos', style: TextStyle(fontSize: 12)),
                selected: showImages,
                onSelected: !canEditRestaurant
                    ? null
                    : (v) => setState(() => showImages = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFFDFBF7),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: headerBg,
                    border: headerStyle == 'light'
                        ? const Border(
                            bottom: BorderSide(color: Color(0xFFE2E8F0)),
                          )
                        : null,
                  ),
                  child: Row(
                    children: [
                      if (showLogo) ...[
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: logoBytes != null
                              ? Image.memory(logoBytes!, fit: BoxFit.cover)
                              : logoUrl.isNotEmpty && logoUrl != 'no-logo.png'
                              ? Image.network(
                                  RestaurantApi.mediaUrl(logoUrl),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      Icon(Icons.storefront, size: 18, color: headerFg),
                                )
                              : Icon(Icons.storefront, size: 18, color: headerFg),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name.text.trim().isEmpty
                                  ? 'Your Restaurant'
                                  : name.text.trim(),
                              style: TextStyle(
                                color: headerFg,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              header.text.trim().isEmpty
                                  ? 'Fresh food, made for your table'
                                  : header.text.trim(),
                              style: TextStyle(color: headerSub, fontSize: 11),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: aColor.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          'Table 1',
                          style: TextStyle(
                            color: headerStyle == 'light' ? pColor : aColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Row(
                    children: [
                      for (final dish in [
                        ('Paneer Tikka', '₹280'),
                        if (menuLayout == 'grid') ('Dal Makhani', '₹240'),
                      ])
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFE5E7EB),
                              ),
                            ),
                            child: Row(
                              children: [
                                if (showImages && menuLayout != 'compact') ...[
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: pColor.withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Icon(
                                      Icons.restaurant_menu,
                                      size: 16,
                                      color: pColor,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        dish.$1,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      Text(
                                        dish.$2,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: pColor,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    '+ ADD',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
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
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(String title, List<Widget> children) => Container(
    padding: const EdgeInsets.all(18),
    decoration: _box(),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        ...children,
      ],
    ),
  );
  Future<void> _captureCurrentLocation() async {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            ),
            SizedBox(width: 12),
            Text('Detecting restaurant GPS location...'),
          ],
        ),
        duration: Duration(seconds: 4),
      ),
    );

    final position = await LocationService.getCurrentLocation();
    if (!mounted) return;

    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    if (position != null) {
      setState(() {
        latitude.text = position.latitude.toStringAsFixed(6);
        longitude.text = position.longitude.toStringAsFixed(6);
      });
      var savedToServer = false;
      if (canEditRestaurant && restaurant['_id'] != null) {
        try {
          await RestaurantApi.updateRestaurantSettings('${restaurant['_id']}', {
            'orderRadiusMeters': double.tryParse(radius.text) ?? 100,
            'geoLocation': {
              'latitude': position.latitude,
              'longitude': position.longitude,
            },
          });
          savedToServer = true;
          await _load();
        } catch (e) {
          if (mounted) {
            _message('GPS captured, save failed: ${RestaurantApi.messageFor(e)}');
          }
        }
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF16A34A),
          content: Text(
            savedToServer
                ? '📍 GPS Captured & Saved: ${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)}'
                : '📍 GPS Captured: ${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)} — tap Save settings.',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red.shade700,
          duration: const Duration(seconds: 6),
          content: const Text(
            'GPS location detect nahi ho paya. Kripya phone ki Location (GPS) on karein aur permission allow karein.',
          ),
          action: SnackBarAction(
            label: 'Settings',
            textColor: Colors.amber,
            onPressed: () => LocationService.openLocationSettings(),
          ),
        ),
      );
    }
  }

  Future<void> _save() async {
    if (branch.isEmpty || restaurant.isEmpty) return;
    setState(() => saving = true);
    try {
      if (canEditRestaurant && logoFile != null) {
        logoUrl = await RestaurantApi.uploadImage(logoBytes!, logoFile!.name);
      }
      if (canEditRestaurant) {
        await RestaurantApi.updateRestaurantSettings('${restaurant['_id']}', {
          'logo': logoUrl,
          'name': name.text.trim(),
          'orderRadiusMeters': double.tryParse(radius.text),
          'geoLocation': {
            'latitude': double.tryParse(latitude.text),
            'longitude': double.tryParse(longitude.text),
          },
          'settings': {
            'currency': currency.text.trim(),
            'taxRate': double.tryParse(tax.text),
          },
          'menuBranding': {
            'primaryColor': primary.text.trim(),
            'secondaryColor': secondary.text.trim(),
            'accentColor': accent.text.trim(),
            'menuHeaderText': header.text.trim(),
            'headerStyle': headerStyle,
            'menuLayout': menuLayout,
            'showLogo': showLogo,
            'showImages': showImages,
          },
        });
      }
      if (upiQrFile != null && upiQrBytes != null) {
        upiQrImageUrl = await RestaurantApi.uploadImage(
          upiQrBytes!,
          upiQrFile!.name,
        );
      }
      await RestaurantApi.updateBranchSettings('${branch['_id']}', {
        'name': branchName.text.trim(),
        'location': {
          'address': address.text.trim(),
          'city': city.text.trim(),
          'state': state.text.trim(),
          'zipcode': zipcode.text.trim(),
          'country': country.text.trim(),
        },
        'contact': {'phone': phone.text.trim(), 'email': email.text.trim()},
        'timezone': timezone.text.trim(),
        'upiId': upiId.text.trim(),
        'upiPayeeName': upiPayeeName.text.trim(),
        'upiQrImageUrl': upiQrImageUrl.trim(),
        'gstNumber': gstNumber.text.trim(),
        'fssaiNumber': fssaiNumber.text.trim(),
        'invoiceHeader': invoiceHeader.text.trim(),
        'invoiceFooter': invoiceFooter.text.trim(),
      });
      await _load();
      if (mounted) _message('Settings saved.');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _openCouponsDialog() async {
    List<Map<String, dynamic>> coupons = [];
    bool loadingCoupons = true;
    final codeCtrl = TextEditingController();
    final valueCtrl = TextEditingController(text: '10');
    final minOrderCtrl = TextEditingController(text: '0');
    String discountType = 'percentage';

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlg) {
          if (loadingCoupons) {
            loadingCoupons = false;
            RestaurantApi.getAdminCoupons().then((rows) {
              if (ctx.mounted) setDlg(() => coupons = rows);
            }).catchError((_) {});
          }
          return AlertDialog(
            title: const Text('Coupons & Promo Offers'),
            content: SizedBox(
              width: 540,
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
                          width: 140,
                          child: TextField(
                            controller: codeCtrl,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Code * (e.g. SAVE10)',
                              isDense: true,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 120,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: discountType,
                            decoration: const InputDecoration(
                              labelText: 'Type',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(value: 'percentage', child: Text('% Off')),
                              DropdownMenuItem(value: 'fixed', child: Text('Flat ₹')),
                            ],
                            onChanged: (v) =>
                                setDlg(() => discountType = v ?? 'percentage'),
                          ),
                        ),
                        SizedBox(
                          width: 90,
                          child: TextField(
                            controller: valueCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Value *',
                              isDense: true,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 100,
                          child: TextField(
                            controller: minOrderCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Min Bill ₹',
                              isDense: true,
                            ),
                          ),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFD92D20),
                          ),
                          onPressed: () async {
                            final c = codeCtrl.text.trim().toUpperCase();
                            final val = double.tryParse(valueCtrl.text) ?? 0;
                            if (c.length < 3 || val <= 0) return;
                            try {
                              await RestaurantApi.createCoupon({
                                'code': c,
                                'discountType': discountType,
                                'discountValue': val,
                                'minOrderAmount':
                                    double.tryParse(minOrderCtrl.text) ?? 0,
                                'isActive': true,
                              });
                              codeCtrl.clear();
                              final refreshed =
                                  await RestaurantApi.getAdminCoupons();
                              if (ctx.mounted) setDlg(() => coupons = refreshed);
                            } catch (e) {
                              if (mounted) _message(RestaurantApi.messageFor(e));
                            }
                          },
                          child: const Text('+ Create'),
                        ),
                      ],
                    ),
                    const Divider(height: 22),
                    if (coupons.isEmpty)
                      const Text(
                        'No coupons created yet.',
                        style: TextStyle(color: Color(0xFF6B7280)),
                      )
                    else
                      ...coupons.map(
                        (cp) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${cp['code']} · ${cp['discountType'] == 'percentage' ? '${cp['discountValue']}% OFF' : '₹${cp['discountValue']} OFF'}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            'Min Bill ₹${cp['minOrderAmount'] ?? 0} · ${cp['isActive'] != false ? 'Active' : 'Inactive'}',
                          ),
                          trailing: IconButton(
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              color: Color(0xFFD92D20),
                              size: 18,
                            ),
                            onPressed: () async {
                              await RestaurantApi.deleteCoupon('${cp['_id']}');
                              final refreshed =
                                  await RestaurantApi.getAdminCoupons();
                              if (ctx.mounted) setDlg(() => coupons = refreshed);
                            },
                          ),
                        ),
                      ),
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
    codeCtrl.dispose();
    valueCtrl.dispose();
    minOrderCtrl.dispose();
  }

  Future<void> _addBranchDialog() async {
    final restId = '${restaurant['_id'] ?? ''}';
    if (restId.isEmpty) return;
    final bNameCtrl = TextEditingController();
    final bAddrCtrl = TextEditingController();
    final bCityCtrl = TextEditingController();
    final bPhoneCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add New Branch / Outlet'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: bNameCtrl,
                decoration: const InputDecoration(labelText: 'Branch Name *'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: bAddrCtrl,
                decoration: const InputDecoration(labelText: 'Address'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: bCityCtrl,
                decoration: const InputDecoration(labelText: 'City'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: bPhoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Branch Phone'),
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
            child: const Text('Create Branch'),
          ),
        ],
      ),
    );
    final bn = bNameCtrl.text.trim();
    final ba = bAddrCtrl.text.trim();
    final bc = bCityCtrl.text.trim();
    final bp = bPhoneCtrl.text.trim();
    bNameCtrl.dispose();
    bAddrCtrl.dispose();
    bCityCtrl.dispose();
    bPhoneCtrl.dispose();
    if (ok != true || bn.length < 2) return;
    try {
      await RestaurantApi.createBranch(restId, {
        'name': bn,
        'location': {'address': ba, 'city': bc, 'country': 'India'},
        'contact': {'phone': bp},
      });
      await _load();
      if (mounted) {
        _message('Branch "$bn" created! Refresh page to switch to it.');
      }
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Future<void> _downloadFullBackup() async {
    if (widget.branchId == null) return;
    try {
      final results = await Future.wait([
        RestaurantApi.getMenuItems(branchId: widget.branchId).catchError((_) => <Map<String, dynamic>>[]),
        RestaurantApi.getTables(branchId: widget.branchId).catchError((_) => <Map<String, dynamic>>[]),
        RestaurantApi.getInventory(branchId: widget.branchId).catchError((_) => <Map<String, dynamic>>[]),
        RestaurantApi.getSuppliers(branchId: widget.branchId).catchError((_) => <Map<String, dynamic>>[]),
      ]);
      final backup = {
        'exportedAt': DateTime.now().toIso8601String(),
        'restaurant': restaurant,
        'branch': branch,
        'menuItems': results[0],
        'tables': results[1],
        'inventory': results[2],
        'suppliers': results[3],
      };
      final stamp = DateTime.now().toIso8601String().split('T').first;
      await downloadReportCsv(
        const JsonEncoder.withIndent('  ').convert(backup),
        'mehmaan-backup-$stamp.json',
      );
      if (mounted) _message('Full restaurant backup downloaded!');
    } catch (e) {
      if (mounted) _message(RestaurantApi.messageFor(e));
    }
  }

  Widget _tag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF1D6),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: const TextStyle(
        color: Color(0xFFD92D20),
        fontWeight: FontWeight.w700,
      ),
    ),
  );
  BoxDecoration _box() => BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    border: Border.all(color: const Color(0xFFE5E7EB)),
  );
  void _message(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
  );
}
