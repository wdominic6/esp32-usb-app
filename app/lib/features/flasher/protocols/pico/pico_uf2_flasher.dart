import 'package:flutter/services.dart';

class PicoBootselDevice {
  const PicoBootselDevice({
    required this.chipLabel,
    required this.vid,
    required this.pid,
    this.productName,
  });

  static const int rp2040BootselPid = 0x0003;
  static const int rp2350BootselPid = 0x000F;

  final String chipLabel;
  final int vid;
  final int pid;
  final String? productName;

  /// Returns a localized BOOTSEL chip description that reacts live to ES/EN.
  String localizedChipLabel({required bool isEn}) {
    return switch (pid) {
      rp2040BootselPid => isEn
          ? 'RP2040 (Pico / Pico W) — RPI-RP2 drive'
          : 'RP2040 (Pico / Pico W) — unidad RPI-RP2',
      rp2350BootselPid => isEn
          ? 'RP2350 (Pico 2 / 2 W) — RP2350 drive'
          : 'RP2350 (Pico 2 / 2 W) — unidad RP2350',
      _ => chipLabel,
    };
  }
}

class PicoUf2Result {
  const PicoUf2Result({
    required this.cancelled,
    required this.bytesWritten,
    required this.fileName,
    this.autoRebooted = false,
  });

  final bool cancelled;
  final int bytesWritten;
  final String fileName;

  /// True cuando la unidad USB se desmontó al cerrar porque la Pico reinició
  /// inmediatamente tras recibir el último bloque UF2.
  final bool autoRebooted;
}

/// Puente hacia `MainActivity.kt` para:
/// 1) Detectar una Raspberry Pi Pico / Pico 2 en modo BOOTSEL por USB (`0x2E8A`).
/// 2) Copiar un archivo `.uf2` a la unidad USB OTG `RPI-RP2` / `RP2350`
///    usando el selector de carpetas de Android (Storage Access Framework).
class PicoUf2Flasher {
  static const MethodChannel _channel =
      MethodChannel('com.wdominic.pocketmcu/uf2');

  static Future<PicoBootselDevice?> detectBootselDevice({
    bool isEn = false,
  }) async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>(
        'detectBootsel',
        <String, dynamic>{'isEn': isEn},
      );
      if (res == null) return null;
      return PicoBootselDevice(
        chipLabel: res['chipLabel'] as String? ?? 'Raspberry Pi Pico',
        vid: (res['vid'] as num).toInt(),
        pid: (res['pid'] as num).toInt(),
        productName: res['productName'] as String?,
      );
    } on MissingPluginException {
      return null;
    }
  }

  static Future<PicoUf2Result> writeUf2ToSelectedFolder({
    required String fileName,
    required Uint8List bytes,
    bool isEn = false,
  }) async {
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'writeUf2ToTree',
      <String, dynamic>{
        'fileName': fileName,
        'bytes': bytes,
        'isEn': isEn,
      },
    );
    if (res == null || res['cancelled'] == true) {
      return PicoUf2Result(
        cancelled: true,
        bytesWritten: 0,
        fileName: fileName,
      );
    }
    return PicoUf2Result(
      cancelled: false,
      bytesWritten: (res['bytesWritten'] as num?)?.toInt() ?? bytes.length,
      fileName: res['fileName'] as String? ?? fileName,
      autoRebooted: res['autoRebooted'] == true,
    );
  }
}
