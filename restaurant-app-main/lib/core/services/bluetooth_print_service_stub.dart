import 'bluetooth_print_models.dart';

class BluetoothPrintService {
  BluetoothPrintService._();

  static bool get isSupportedPlatform => false;

  static Future<bool> isBluetoothEnabled() async => false;

  static Future<bool> isConnected() async => false;

  static Future<bool> ensurePermissions() async => false;

  static Future<List<BtPrinterDevice>> getPairedDevices() async => const [];

  static Future<BtPrintResult> connect(BtPrinterDevice device) async =>
      const BtPrintResult(
        ok: false,
        notSupported: true,
        message: 'Bluetooth thermal printing is available on the Android / Desktop app.',
      );

  static Future<void> disconnect() async {}

  static Future<BtPrintResult> printRawSlip({
    required String rawText,
    String? upiString,
    String? title,
    int? paperWidthMm,
  }) async =>
      const BtPrintResult(
        ok: false,
        notSupported: true,
        message: 'Use browser print on Web, or install the Android APK for Bluetooth printing.',
      );

  static Future<BtPrintResult> printTestSlip({
    String restaurantName = 'Mehmaan OS',
    int? paperWidthMm,
  }) async =>
      const BtPrintResult(
        ok: false,
        notSupported: true,
        message: 'Install the Android APK to test Bluetooth thermal printers.',
      );
}
