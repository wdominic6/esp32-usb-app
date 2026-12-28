import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'esp_flasher.dart';

/// Enlace abstracto hacia el servicio GATT OTA del ESP32.
///
/// La app usa una implementación sobre `universal_ble`; los tests usan un
/// ESP32 BLE simulado para validar todo el protocolo sin hardware físico.
abstract class BleOtaLink {
  int get mtu;
  Stream<Uint8List> get ctrlNotifications;
  Future<void> writeCtrl(Uint8List data);
  Future<void> writeData(Uint8List data);
  Future<void> close();
}

class BleOtaException implements Exception {
  BleOtaException(this.message);
  final String message;

  @override
  String toString() => message;
}

class _OtaEvent {
  const _OtaEvent({
    required this.op,
    this.window,
    this.written,
    this.msg,
  });

  final String op;
  final int? window;
  final int? written;
  final String? msg;
}

/// Flasheador inalámbrico OTA por BLE para ESP32.
///
/// Protocolo JSON en `OTA_CTRL` + binario crudo en `OTA_DATA`:
/// 1. App envía `{"ota":"begin","size":N,"md5":"<32hex>"}` -> ESP32 responde `{"ota":"ready","window":4096}`.
/// 2. App envía bloques de hasta `min(max(mtu - 3, 20), 240)` bytes.
///    Cada `window` bytes (y al final), espera `{"ota":"ack","written":W}`.
/// 3. App envía `{"ota":"end"}` -> ESP32 verifica MD5, responde `{"ota":"done"}` y reinicia.
class BleOtaFlasher {
  BleOtaFlasher(this.link);

  final BleOtaLink link;

  Future<void> flash({
    required Uint8List image,
    void Function(FlashProgress progress)? onProgress,
    Duration responseTimeout = const Duration(seconds: 15),
  }) async {
    if (image.isEmpty) {
      throw BleOtaException('El archivo de firmware (.bin) está vacío.');
    }

    void emit(double fraction, String stage, [String? log]) {
      onProgress?.call(
        FlashProgress(fraction: fraction, stage: stage, logLine: log),
      );
    }

    final events = StreamController<_OtaEvent>();
    var streamClosed = false;
    final sub = link.ctrlNotifications.listen(
      (bytes) {
        final text = utf8.decode(bytes, allowMalformed: true).trim();
        if (text.isEmpty) return;
        try {
          final decoded = jsonDecode(text);
          if (decoded is Map<String, dynamic> && decoded['ota'] is String) {
            events.add(
              _OtaEvent(
                op: decoded['ota'] as String,
                window: (decoded['window'] as num?)?.toInt(),
                written: (decoded['written'] as num?)?.toInt(),
                msg: decoded['msg']?.toString(),
              ),
            );
          }
        } on FormatException {
          // Ignorar notificaciones no JSON.
        }
      },
      onDone: () {
        streamClosed = true;
        if (!events.isClosed) events.close();
      },
      onError: (Object err) {
        if (!events.isClosed) events.addError(err);
      },
    );

    final iterator = StreamIterator<_OtaEvent>(events.stream);
    var began = false;
    var finished = false;

    Future<_OtaEvent?> nextEvent({bool allowClosed = false}) async {
      try {
        final hasNext = await iterator.moveNext().timeout(responseTimeout);
        if (!hasNext) {
          if (allowClosed) return null;
          throw BleOtaException('Se perdió la conexión BLE durante la OTA.');
        }
        return iterator.current;
      } on TimeoutException {
        throw BleOtaException(
          'Tiempo agotado esperando confirmación OTA del ESP32.',
        );
      }
    }

    try {
      emit(0.02, 'Calculando MD5…', 'Calculando MD5 de ${image.length} bytes…');
      final expectedMd5 = md5.convert(image).toString().toLowerCase();

      emit(0.05, 'Iniciando sesión OTA…', 'Enviando solicitud begin (MD5: $expectedMd5)…');
      final beginJson = jsonEncode({
        'ota': 'begin',
        'size': image.length,
        'md5': expectedMd5,
      });
      await link.writeCtrl(Uint8List.fromList(utf8.encode(beginJson)));
      began = true;

      final ready = await nextEvent();
      if (ready == null) {
        throw BleOtaException('El ESP32 cerró la conexión antes de iniciar OTA.');
      }
      if (ready.op == 'err') {
        throw BleOtaException('El ESP32 rechazó la OTA: ${ready.msg ?? "error"}');
      }
      if (ready.op != 'ready') {
        throw BleOtaException('Respuesta OTA inesperada: ${ready.op}');
      }

      final window = (ready.window != null && ready.window! > 0)
          ? ready.window!
          : 4096;
      final chunkSize = min(max(link.mtu - 3, 20), 240);
      emit(
        0.08,
        'Enviando firmware por BLE…',
        'Listo. Ventana ACK: $window B, bloque BLE: $chunkSize B (MTU ${link.mtu}).',
      );

      var sent = 0;
      var nextAckAt = min(window, image.length);
      var lastLogAt = 0;

      while (sent < image.length) {
        final end = min(sent + chunkSize, image.length);
        final chunk = Uint8List.sublistView(image, sent, end);
        await link.writeData(chunk);
        sent = end;

        final pct = 0.08 + 0.82 * (sent / image.length);
        if (sent >= nextAckAt || sent == image.length) {
          final logLine = (sent - lastLogAt >= 16384 || sent == image.length)
              ? 'Confirmando ${(sent / 1024).toStringAsFixed(1)} / ${(image.length / 1024).toStringAsFixed(1)} KB…'
              : null;
          if (logLine != null) lastLogAt = sent;
          emit(pct, 'Enviando ${(100 * sent / image.length).round()}%…', logLine);

          while (true) {
            final evt = await nextEvent();
            if (evt == null) {
              throw BleOtaException('Conexión BLE perdida durante transferencia.');
            }
            if (evt.op == 'err') {
              throw BleOtaException('Error OTA en ESP32: ${evt.msg ?? "desconocido"}');
            }
            if (evt.op == 'ack' && (evt.written ?? 0) >= nextAckAt) {
              break;
            }
          }
          nextAckAt = min(nextAckAt + window, image.length);
        } else {
          emit(pct, 'Enviando ${(100 * sent / image.length).round()}%…');
        }
      }

      emit(0.93, 'Verificando MD5 en ESP32…', 'Enviando comando end…');
      final endJson = jsonEncode({'ota': 'end'});
      await link.writeCtrl(Uint8List.fromList(utf8.encode(endJson)));

      // Tras `end`, el ESP32 verifica MD5, envía `done` y reinicia; si el enlace
      // se cierra limpiamente antes de entregar la notificación final tras enviar
      // todos los bytes, lo tratamos como reinicio probable con aviso.
      while (true) {
        final evt = await nextEvent(allowClosed: true);
        if (evt == null) {
          finished = true;
          emit(
            1.0,
            'OTA enviada (ESP32 reiniciando)',
            'Conexión cerrada tras finalizar; verifica la nueva versión al reconectar.',
          );
          return;
        }
        if (evt.op == 'err') {
          throw BleOtaException('Verificación OTA falló: ${evt.msg ?? "MD5/espacio"}');
        }
        if (evt.op == 'done') {
          finished = true;
          emit(
            1.0,
            '¡OTA completada!',
            'MD5 verificado correctamente. El ESP32 está reiniciando…',
          );
          return;
        }
      }
    } catch (_) {
      if (began && !finished && !streamClosed) {
        try {
          final abortJson = jsonEncode({'ota': 'abort'});
          await link.writeCtrl(Uint8List.fromList(utf8.encode(abortJson)));
        } catch (_) {}
      }
      rethrow;
    } finally {
      await iterator.cancel();
      await sub.cancel();
      if (!events.isClosed) await events.close();
      try {
        await link.close();
      } catch (_) {}
    }
  }
}
