class BtPrinterDevice {
  const BtPrinterDevice({required this.name, required this.mac});

  final String name;
  final String mac;
}

class BtPrintResult {
  const BtPrintResult({
    required this.ok,
    required this.message,
    this.notSupported = false,
  });

  final bool ok;
  final String message;
  final bool notSupported;
}
