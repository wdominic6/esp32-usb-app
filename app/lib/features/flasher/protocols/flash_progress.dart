/// Progress report emitted by ESP32, BLE OTA, and Arduino flashers.
class FlashProgress {
  const FlashProgress({
    required this.fraction,
    required this.stage,
    this.logLine,
  });

  /// 0.0 .. 1.0
  final double fraction;
  final String stage;
  final String? logLine;
}
