import 'package:flutter/services.dart';

class PicoBootselDevice {
  const PicoBootselDevice({
    required this.chipLabel,
    required this.vid,
    required this.pid,
    this.productName,
  });

  final String chipLabel;
  final int vid;
  final int pid;
  final String? productName;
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
      MethodChannel('com.wdominic.esp32_usb_app/uf2');

  static Future<PicoBootselDevice?> detectBootselDevice() async {
    try {
      final res =
          await _channel.invokeMapMethod<String, dynamic>('detectBootsel');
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
  }) async {
    final res = await _channel.invokeMapMethod<String, dynamic>(
      'writeUf2ToTree',
      <String, dynamic>{
        'fileName': fileName,
        'bytes': bytes,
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
