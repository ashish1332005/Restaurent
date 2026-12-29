import 'dart:convert';
import 'dart:io' show Platform;

import 'package:permission_handler/permission_handler.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import '../storage/local_storage.dart';
import 'bluetooth_print_models.dart';

class BluetoothPrintService {
  BluetoothPrintService._();

  static bool get isSupportedPlatform =>
      Platform.isAndroid || Platform.isWindows || Platform.isIOS || Platform.isMacOS;

  static Future<bool> ensurePermissions() async {
    if (!Platform.isAndroid) return true;
    try {
      final statuses = await [
        Permission.bluetoothConnect,
        Permission.bluetoothScan,
      ].request();
      final connectOk =
          statuses[Permission.bluetoothConnect]?.isGranted ?? false;
      final scanOk = statuses[Permission.bluetoothScan]?.isGranted ?? false;
      if (connectOk && scanOk) return true;
      // Fallback check for older Android (<12) where plugin handles permission.
      return await PrintBluetoothThermal.isPermissionBluetoothGranted;
    } catch (_) {
      try {
        return await PrintBluetoothThermal.isPermissionBluetoothGranted;
      } catch (_) {
        return false;
      }
    }
  }

  static Future<bool> isBluetoothEnabled() async {
    if (!isSupportedPlatform) return false;
    try {
      return await PrintBluetoothThermal.bluetoothEnabled;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isConnected() async {
    if (!isSupportedPlatform) return false;
    try {
      return await PrintBluetoothThermal.connectionStatus;
    } catch (_) {
      return false;
    }
  }

  static Future<List<BtPrinterDevice>> getPairedDevices() async {
    if (!isSupportedPlatform) return const [];
    final granted = await ensurePermissions();
    if (!granted) return const [];
    try {
      final devices = await PrintBluetoothThermal.pairedBluetooths;
      return devices
          .map(
            (d) => BtPrinterDevice(
              name: d.name.trim().isEmpty ? 'Bluetooth Printer' : d.name.trim(),
              mac: d.macAdress.trim(),
            ),
          )
          .where((d) => d.mac.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<BtPrintResult> connect(BtPrinterDevice device) async {
    if (!isSupportedPlatform) {
      return const BtPrintResult(
        ok: false,
        notSupported: true,
        message: 'Bluetooth printing is not supported on this device.',
      );
    }
    final granted = await ensurePermissions();
    if (!granted) {
      return const BtPrintResult(
        ok: false,
        message: 'Please allow Nearby Devices / Bluetooth permission in Settings.',
      );
    }
    final enabled = await isBluetoothEnabled();
    if (!enabled) {
      return const BtPrintResult(
        ok: false,
        message: 'Please turn ON Bluetooth first.',
      );
    }
    try {
      final ok = await PrintBluetoothThermal.connect(
        macPrinterAddress: device.mac,
      );
      if (ok) {
        await LocalStorage.savePrinterConfig({
          'mac': device.mac,
          'name': device.name,
        });
        return BtPrintResult(
          ok: true,
          message: 'Connected to ${device.name}',
        );
      }
      return BtPrintResult(
        ok: false,
        message: 'Could not connect to ${device.name}. Make sure it is powered ON.',
      );
    } catch (e) {
      return BtPrintResult(
        ok: false,
        message: 'Connection error: $e',
      );
    }
  }

  static Future<void> disconnect() async {
    if (!isSupportedPlatform) return;
    try {
      await PrintBluetoothThermal.disconnect;
    } catch (_) {}
  }

  static Future<bool> _ensureConnected() async {
    if (await isConnected()) return true;
    final cfg = LocalStorage.getPrinterConfig();
    final savedMac = '${cfg['mac'] ?? ''}'.trim();
    if (savedMac.isEmpty) return false;
    final enabled = await isBluetoothEnabled();
    if (!enabled) return false;
    final granted = await ensurePermissions();
    if (!granted) return false;
    try {
      return await PrintBluetoothThermal.connect(macPrinterAddress: savedMac);
    } catch (_) {
      return false;
    }
  }

  static Future<BtPrintResult> printRawSlip({
    required String rawText,
    String? upiString,
    String? title,
    int? paperWidthMm,
  }) async {
    if (!isSupportedPlatform) {
      return const BtPrintResult(
        ok: false,
        notSupported: true,
        message: 'Bluetooth printing is not supported on this device.',
      );
    }
    final connected = await _ensureConnected();
    if (!connected) {
      return const BtPrintResult(
        ok: false,
        message: 'No Bluetooth printer connected. Pair & connect in Settings → Printer.',
      );
    }

    final cfg = LocalStorage.getPrinterConfig();
    final width = paperWidthMm ?? ((cfg['paperWidth'] as num?)?.toInt() ?? 58);
    final printQr = cfg['printUpiQr'] != false;

    final bytes = _buildEscPosBytes(
      rawText: rawText,
      upiString: printQr ? upiString : null,
      title: title,
      paperWidthMm: width,
    );

    try {
      final ok = await PrintBluetoothThermal.writeBytes(bytes);
      return BtPrintResult(
        ok: ok,
        message: ok
            ? 'Printed successfully!'
            : 'Print failed. Check paper roll and Bluetooth range.',
      );
    } catch (e) {
      return BtPrintResult(
        ok: false,
        message: 'Printer error: $e',
      );
    }
  }

  static Future<BtPrintResult> printTestSlip({
    String restaurantName = 'Mehmaan OS',
    int? paperWidthMm,
  }) async {
    final cfg = LocalStorage.getPrinterConfig();
    final width = paperWidthMm ?? ((cfg['paperWidth'] as num?)?.toInt() ?? 58);
    final cols = width >= 80 ? 42 : 32;
    final line = '-' * cols;
    final now = DateTime.now();
    final stamp =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final slip = [
      restaurantName,
      line,
      'PRINTER TEST SLIP (${width}mm)',
      'Date: $stamp',
      'Status: READY TO PRINT',
      line,
      '1 x Paneer Tikka       Rs.280',
      '2 x Butter Naan         Rs.90',
      line,
      'TOTAL                  Rs.370',
      line,
      'Thank you for using Mehmaan OS',
    ].join('\n');

    return printRawSlip(rawText: slip, paperWidthMm: width);
  }

  /// Minimal dependency-free ESC/POS byte builder for 58mm & 80mm thermal printers.
  static List<int> _buildEscPosBytes({
    required String rawText,
    String? upiString,
    String? title,
    required int paperWidthMm,
  }) {
    final bytes = <int>[];
    final cols = paperWidthMm >= 80 ? 42 : 32;

    // Initialize printer: ESC @
    bytes.addAll(const [0x1B, 0x40]);
    // Set line spacing default: ESC 2
    bytes.addAll(const [0x1B, 0x32]);
    // Select Font A (normal)
    bytes.addAll(const [0x1B, 0x4D, 0x00]);

    if (title != null && title.trim().isNotEmpty) {
      // Center + Bold + Double height
      bytes.addAll(const [0x1B, 0x61, 0x01]);
      bytes.addAll(const [0x1B, 0x45, 0x01]);
      bytes.addAll(const [0x1D, 0x21, 0x01]);
      bytes.addAll(_encodeAsciiLine(title.trim()));
      bytes.addAll(const [0x1D, 0x21, 0x00]);
      bytes.addAll(const [0x1B, 0x45, 0x00]);
    }

    // Left align body text
    bytes.addAll(const [0x1B, 0x61, 0x00]);
    final cleanText = _sanitizeForThermal(rawText);
    for (final rawLine in cleanText.split('\n')) {
      if (rawLine.length <= cols) {
        bytes.addAll(_encodeAsciiLine(rawLine));
      } else {
        // Soft-wrap long lines so columns stay tidy on 58mm paper
        for (int i = 0; i < rawLine.length; i += cols) {
          final end = (i + cols < rawLine.length) ? i + cols : rawLine.length;
          bytes.addAll(_encodeAsciiLine(rawLine.substring(i, end)));
        }
      }
    }

    // Optional native ESC/POS UPI QR code
    final qrData = (upiString ?? '').trim();
    if (qrData.isNotEmpty) {
      bytes.addAll(const [0x0A]);
      bytes.addAll(const [0x1B, 0x61, 0x01]); // Center
      bytes.addAll(_encodeAsciiLine('Scan to Pay via UPI'));
      bytes.addAll(_buildQrCodeBytes(qrData, moduleSize: paperWidthMm >= 80 ? 6 : 5));
      bytes.addAll(const [0x0A]);
    }

    // Feed 3 lines & partial cut: GS V 66 0
    bytes.addAll(const [0x0A, 0x0A, 0x0A]);
    bytes.addAll(const [0x1D, 0x56, 0x42, 0x00]);
    return bytes;
  }

  static List<int> _buildQrCodeBytes(String data, {int moduleSize = 5}) {
    final encoded = utf8.encode(data);
    final length = encoded.length + 3;
    final pL = length & 0xFF;
    final pH = (length >> 8) & 0xFF;
    return <int>[
      // Model 2
      0x1D, 0x28, 0x6B, 0x04, 0x00, 0x31, 0x41, 0x32, 0x00,
      // Module size (1..16)
      0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, moduleSize.clamp(3, 8),
      // Error correction M (49)
      0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31,
      // Store data in symbol storage area
      0x1D, 0x28, 0x6B, pL, pH, 0x31, 0x50, 0x30,
      ...encoded,
      // Print the symbol data
      0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30,
    ];
  }

  static String _sanitizeForThermal(String input) {
    return input
        .replaceAll('₹', 'Rs.')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll('•', '*')
        .replaceAll('×', 'x')
        .replaceAll('‘', "'")
        .replaceAll('’', "'")
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll('…', '...')
        .replaceAll('\r', '')
        // Strip remaining non-ASCII chars so ESC/POS printers never output garbage
        .replaceAll(RegExp(r'[^\x09\x0A\x20-\x7E]'), '');
  }

  static List<int> _encodeAsciiLine(String line) {
    return <int>[...latin1.encode(line), 0x0A];
  }
}
