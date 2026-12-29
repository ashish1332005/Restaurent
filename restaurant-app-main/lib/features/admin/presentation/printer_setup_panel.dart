import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/services/bluetooth_print_service.dart';
import '../../../core/storage/local_storage.dart';

class PrinterSetupPanel extends StatefulWidget {
  const PrinterSetupPanel({super.key, this.restaurantName = 'Mehmaan OS'});

  final String restaurantName;

  @override
  State<PrinterSetupPanel> createState() => _PrinterSetupPanelState();
}

class _PrinterSetupPanelState extends State<PrinterSetupPanel> {
  bool _loading = false;
  bool _scanning = false;
  bool _printing = false;
  bool _connected = false;
  bool _btEnabled = false;
  String _savedMac = '';
  String _savedName = '';
  int _paperWidth = 58;
  bool _autoPrintKot = true;
  bool _autoPrintBill = true;
  bool _printUpiQr = true;
  String? _statusNote;
  List<BtPrinterDevice> _devices = const [];

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    final cfg = LocalStorage.getPrinterConfig();
    if (mounted) {
      setState(() {
        _savedMac = '${cfg['mac'] ?? ''}';
        _savedName = '${cfg['name'] ?? ''}';
        _paperWidth = (cfg['paperWidth'] as num?)?.toInt() ?? 58;
        _autoPrintKot = cfg['autoPrintKot'] != false;
        _autoPrintBill = cfg['autoPrintBill'] != false;
        _printUpiQr = cfg['printUpiQr'] != false;
      });
    }
    if (!BluetoothPrintService.isSupportedPlatform) return;
    setState(() => _loading = true);
    final enabled = await BluetoothPrintService.isBluetoothEnabled();
    final connected = await BluetoothPrintService.isConnected();
    if (mounted) {
      setState(() {
        _btEnabled = enabled;
        _connected = connected;
        _loading = false;
      });
    }
  }

  Future<void> _scanDevices() async {
    if (!BluetoothPrintService.isSupportedPlatform) return;
    setState(() {
      _scanning = true;
      _statusNote = null;
    });
    final granted = await BluetoothPrintService.ensurePermissions();
    if (!granted) {
      if (mounted) {
        setState(() {
          _scanning = false;
          _statusNote =
              'Bluetooth / Nearby Devices permission is required to list printers.';
        });
      }
      return;
    }
    final enabled = await BluetoothPrintService.isBluetoothEnabled();
    if (!enabled) {
      if (mounted) {
        setState(() {
          _btEnabled = false;
          _scanning = false;
          _statusNote = 'Please turn ON Bluetooth in your phone settings.';
        });
      }
      return;
    }
    final list = await BluetoothPrintService.getPairedDevices();
    final connected = await BluetoothPrintService.isConnected();
    if (mounted) {
      setState(() {
        _btEnabled = true;
        _connected = connected;
        _devices = list;
        _scanning = false;
        _statusNote = list.isEmpty
            ? 'No paired printers found. Pair your 58mm/80mm printer in Phone Bluetooth Settings first, then tap Scan.'
            : null;
      });
    }
  }

  Future<void> _connect(BtPrinterDevice device) async {
    setState(() {
      _loading = true;
      _statusNote = null;
    });
    final res = await BluetoothPrintService.connect(device);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _connected = res.ok;
      if (res.ok) {
        _savedMac = device.mac;
        _savedName = device.name;
      }
      _statusNote = res.message;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.ok ? const Color(0xFF059669) : const Color(0xFFD92D20),
      ),
    );
  }

  Future<void> _disconnect() async {
    await BluetoothPrintService.disconnect();
    if (!mounted) return;
    setState(() {
      _connected = false;
      _statusNote = 'Printer disconnected.';
    });
  }

  Future<void> _forgetSaved() async {
    await BluetoothPrintService.disconnect();
    await LocalStorage.clearPrinterDevice();
    if (!mounted) return;
    setState(() {
      _connected = false;
      _savedMac = '';
      _savedName = '';
      _statusNote = 'Saved printer removed.';
    });
  }

  Future<void> _testPrint() async {
    setState(() => _printing = true);
    final res = await BluetoothPrintService.printTestSlip(
      restaurantName: widget.restaurantName.trim().isEmpty
          ? 'Mehmaan OS'
          : widget.restaurantName.trim(),
      paperWidthMm: _paperWidth,
    );
    if (!mounted) return;
    setState(() {
      _printing = false;
      _statusNote = res.message;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.ok ? const Color(0xFF059669) : const Color(0xFFD92D20),
      ),
    );
  }

  Future<void> _updatePref(Map<String, dynamic> patch) async {
    await LocalStorage.savePrinterConfig(patch);
  }

  @override
  Widget build(BuildContext context) {
    final supported = BluetoothPrintService.isSupportedPlatform;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _connected
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.print_rounded,
                  color: _connected
                      ? const Color(0xFF059669)
                      : const Color(0xFF475569),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Thermal Printer Setup',
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _connected
                                ? const Color(0xFF059669)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            !supported
                                ? 'Web Mode (Browser Print Active)'
                                : _connected
                                    ? 'Connected · ${_savedName.isEmpty ? _savedMac : _savedName} (${_paperWidth}mm)'
                                    : _savedMac.isNotEmpty
                                        ? 'Saved: $_savedName (Not connected)'
                                        : (_btEnabled
                                            ? 'Ready to pair'
                                            : 'Not connected'),
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              color: _connected
                                  ? const Color(0xFF059669)
                                  : const Color(0xFF64748B),
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (_savedMac.isNotEmpty && supported)
                TextButton(
                  onPressed: _forgetSaved,
                  child: const Text(
                    'Forget',
                    style: TextStyle(color: Color(0xFFD92D20)),
                  ),
                ),
            ],
          ),
          if (!supported) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                'Direct Bluetooth ESC/POS thermal printing (58mm / 80mm) works in the Android APK and Desktop app. On Web, bills and KOTs open the browser print dialog automatically.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF475569),
                  height: 1.45,
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          Text(
            'Paper Size',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _paperChip(58, '58mm (Compact)'),
              const SizedBox(width: 10),
              _paperChip(80, '80mm (Standard)'),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: Color(0xFFE5E7EB)),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Auto-Print KOT',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Send kitchen slip when an order is placed',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            value: _autoPrintKot,
            activeTrackColor: const Color(0xFFD92D20),
            onChanged: (v) {
              setState(() => _autoPrintKot = v);
              _updatePref({'autoPrintKot': v});
            },
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Auto-Print Paid Bill',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Print GST customer receipt after payment',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            value: _autoPrintBill,
            activeTrackColor: const Color(0xFFD92D20),
            onChanged: (v) {
              setState(() => _autoPrintBill = v);
              _updatePref({'autoPrintBill': v});
            },
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Show UPI QR on Bill',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Print scannable UPI QR code at bottom of bill',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            value: _printUpiQr,
            activeTrackColor: const Color(0xFFD92D20),
            onChanged: (v) {
              setState(() => _printUpiQr = v);
              _updatePref({'printUpiQr': v});
            },
          ),
          if (supported) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFD92D20),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                    ),
                    onPressed: _scanning ? null : _scanDevices,
                    icon: _scanning
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.bluetooth_searching_rounded, size: 18),
                    label: Text(
                      _scanning ? 'Scanning...' : 'Scan Bluetooth Printers',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF0F172A),
                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                    ),
                    onPressed: (_printing || _loading) ? null : _testPrint,
                    icon: _printing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.receipt_long_rounded, size: 18),
                    label: Text(
                      _printing ? 'Printing...' : 'Print Test Slip',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                if (_connected)
                  SizedBox(
                    height: 48,
                    child: TextButton.icon(
                      onPressed: _disconnect,
                      icon: const Icon(Icons.link_off_rounded, size: 18),
                      label: const Text('Disconnect'),
                    ),
                  ),
              ],
            ),
            if (_statusNote != null && _statusNote!.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Text(
                  _statusNote!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
            ],
            if (_devices.isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                'Paired Bluetooth Devices',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              for (final device in _devices) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: (device.mac == _savedMac && _connected)
                          ? const Color(0xFF059669)
                          : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.print_outlined,
                        size: 20,
                        color: Color(0xFF475569),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              device.name,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            Text(
                              device.mac,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (device.mac == _savedMac && _connected)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFECFDF5),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Connected',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF059669),
                            ),
                          ),
                        )
                      else
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(92, 40),
                          ),
                          onPressed: _loading ? null : () => _connect(device),
                          child: const Text('Connect'),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }

  Widget _paperChip(int widthMm, String label) {
    final selected = _paperWidth == widthMm;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : const Color(0xFF1E293B),
        ),
      ),
      selected: selected,
      selectedColor: const Color(0xFFD92D20),
      backgroundColor: const Color(0xFFF1F5F9),
      showCheckmark: false,
      side: BorderSide.none,
      onSelected: (_) {
        setState(() => _paperWidth = widthMm);
        _updatePref({'paperWidth': widthMm});
      },
    );
  }
}
