/// Shared flasher option enums kept in `core/models` so `core/l10n` never
/// depends on feature modules.
enum FlashMode {
  /// Solo el binario de la aplicación (`firmware.bin` en `0x10000`).
  appOnly('Solo app (0x10000)', 0x10000),

  /// Imagen completa combinada (`firmware_merged.bin` en `0x0`).
  fullImage('Imagen completa (0x0)', 0x0);

  const FlashMode(this.label, this.offset);
  final String label;
  final int offset;
}

enum ArduinoFlashProfile {
  unoOrNanoNew(
    'Uno / Nano nuevo (115200)',
    'Uno / New Nano (115200)',
    baud: 115200,
    pageSize: 128,
    maxFlashBytes: 32256,
  ),
  nanoOld(
    'Nano antiguo (57600)',
    'Old Nano (57600)',
    baud: 57600,
    pageSize: 128,
    maxFlashBytes: 30720,
  );

  const ArduinoFlashProfile(
    this.label,
    this.labelEn, {
    required this.baud,
    required this.pageSize,
    required this.maxFlashBytes,
  });

  final String label;
  final String labelEn;
  final int baud;
  final int pageSize;
  final int maxFlashBytes;

  String localizedLabel({required bool isEn}) => isEn ? labelEn : label;
}
