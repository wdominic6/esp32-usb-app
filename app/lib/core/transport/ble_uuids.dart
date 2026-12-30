import '../models/board_type.dart';

/// UUIDs estándar (en minúsculas de 128 bits) usados por los perfiles BLE
/// soportados por la app.
class BleUuids {
  // Nordic UART Service (NUS) — ESP32 y Raspberry Pi Pico W / Pico 2 W
  static const String nusService = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
  static const String nusRx = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
  static const String nusTx = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

  // HM-10 / JDY-23 / AT-09 — módulos BLE externos para Arduino Uno/Nano o Pico sin W
  static const String hm10Service = '0000ffe0-0000-1000-8000-00805f9b34fb';
  static const String hm10Char = '0000ffe1-0000-1000-8000-00805f9b34fb';
  static const String hm10WriteAlt = '0000ffe2-0000-1000-8000-00805f9b34fb';

  // Servicio OTA inalámbrico para ESP32 (junto a NUS)
  static const String espOtaService = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
  static const String espOtaCtrl = '4fafc202-1fb5-459e-8fcc-c5c9c331914b';
  static const String espOtaData = '4fafc203-1fb5-459e-8fcc-c5c9c331914b';

  /// Normaliza un UUID corto (16/32 bits) o largo (128 bits) a minúsculas de 128 bits.
  static String normalize(String uuid) {
    final clean = uuid.trim().toLowerCase().replaceFirst(RegExp(r'^0x'), '');
    if (clean.length == 4) return '0000$clean-0000-1000-8000-00805f9b34fb';
    if (clean.length == 8) return '$clean-0000-1000-8000-00805f9b34fb';
    return clean;
  }

  /// Compara dos UUIDs sin distinguir mayúsculas o formato corto/largo.
  static bool matches(String a, String b) => normalize(a) == normalize(b);
}

enum BleUartProfile {
  nus('Nordic UART (NUS)'),
  hm10('HM-10 / JDY-23');

  const BleUartProfile(this.label);
  final String label;
}

/// Determina la placa probable a partir de los servicios BLE y el nombre anunciado.
BoardType inferBoardFromBle({
  String? name,
  required bool hasOtaService,
  required BleUartProfile profile,
}) {
  if (hasOtaService) return BoardType.esp32;
  final lower = (name ?? '').toLowerCase();
  if (lower.contains('esp')) return BoardType.esp32;
  if (lower.contains('pico') ||
      lower.contains('rp2040') ||
      lower.contains('rp2350')) {
    return BoardType.pico;
  }
  if (profile == BleUartProfile.hm10 ||
      lower.contains('hm-10') ||
      lower.contains('hm10') ||
      lower.contains('jdy') ||
      lower.contains('bt05') ||
      lower.contains('at-09') ||
      lower.contains('arduino')) {
    return BoardType.arduino;
  }
  return BoardType.esp32;
}
