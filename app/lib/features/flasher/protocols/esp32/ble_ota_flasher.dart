import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../../core/transport/ble_ota_link.dart';
import '../flash_progress.dart';

export '../../../../core/transport/ble_ota_link.dart';

/// Incrementally extracts complete JSON objects from fragmented BLE `OTA_CTRL`
/// notifications (handles `MTU = 23` splits, optional `\n` delimiters, back-to-back
/// messages, and UTF-8 characters split across packet boundaries).
class OtaCtrlJsonDecoder {
  OtaCtrlJsonDecoder({this.maxBufferBytes = 4096});

  final int maxBufferBytes;
  final List<int> _buffer = [];

  List<Map<String, dynamic>> add(Uint8List chunk) {
    if (chunk.isNotEmpty) {
      _buffer.addAll(chunk);
    }

    final results = <Map<String, dynamic>>[];
    while (_buffer.isNotEmpty) {
      final firstBrace = _buffer.indexOf(0x7B); // '{'
      if (firstBrace == -1) {
        _buffer.clear();
        break;
      }
      if (firstBrace > 0) {
        _buffer.removeRange(0, firstBrace);
      }

      var depth = 0;
      var inString = false;
      var escaped = false;
      int? endIndex;

      for (var i = 0; i < _buffer.length; i++) {
        final b = _buffer[i];
        if (inString) {
          if (escaped) {
            escaped = false;
          } else if (b == 0x5C) {
            // '\\'
            escaped = true;
          } else if (b == 0x22) {
            // '"'
            inString = false;
          }
          continue;
        }

        if (b == 0x22) {
          inString = true;
        } else if (b == 0x7B) {
          // '{'
          depth++;
        } else if (b == 0x7D) {
          // '}'
          depth--;
          if (depth == 0) {
            endIndex = i;
            break;
          }
        }
      }

      if (endIndex == null) {
        if (_buffer.length > maxBufferBytes) {
          _buffer.clear();
        }
        break;
      }

      final slice = Uint8List.fromList(_buffer.sublist(0, endIndex + 1));
      _buffer.removeRange(0, endIndex + 1);

      try {
        final text = utf8.decode(slice, allowMalformed: true);
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) {
          results.add(decoded);
        }
      } on FormatException {
        // Ignore malformed JSON objects and continue scanning remaining bytes.
      }
    }

    return results;
  }

  void reset() => _buffer.clear();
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
  BleOtaFlasher(this.link, {this.isEn = false});

  final BleOtaLink link;
  final bool isEn;

  String _t(String es, String en) => isEn ? en : es;

  Future<void> flash({
    required Uint8List image,
    void Function(FlashProgress progress)? onProgress,
    Duration responseTimeout = const Duration(seconds: 15),
  }) async {
    if (image.isEmpty) {
      throw BleOtaException(
        _t(
          'El archivo de firmware (.bin) está vacío.',
          'The firmware file (.bin) is empty.',
        ),
      );
    }

    void emit(double fraction, String stage, [String? log]) {
      onProgress?.call(
        FlashProgress(fraction: fraction, stage: stage, logLine: log),
      );
    }

    final decoder = OtaCtrlJsonDecoder();
    final events = StreamController<_OtaEvent>();
    var streamClosed = false;
    final sub = link.ctrlNotifications.listen(
      (bytes) {
        for (final decoded in decoder.add(bytes)) {
          if (decoded['ota'] is String) {
            events.add(
              _OtaEvent(
                op: decoded['ota'] as String,
                window: (decoded['window'] as num?)?.toInt(),
                written: (decoded['written'] as num?)?.toInt(),
                msg: decoded['msg']?.toString(),
              ),
            );
          }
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
          throw BleOtaException(
            _t(
              'Se perdió la conexión BLE durante la OTA.',
              'BLE connection lost during OTA.',
            ),
          );
        }
        return iterator.current;
      } on TimeoutException {
        throw BleOtaException(
          _t(
            'Tiempo agotado esperando confirmación OTA del ESP32.',
            'Timed out waiting for OTA acknowledgment from ESP32.',
          ),
        );
      }
    }

    try {
      emit(
        0.02,
        _t('Calculando MD5…', 'Calculating MD5…'),
        _t(
          'Calculando MD5 de ${image.length} bytes…',
          'Calculating MD5 for ${image.length} bytes…',
        ),
      );
      final expectedMd5 = md5.convert(image).toString().toLowerCase();

      emit(
        0.05,
        _t('Iniciando sesión OTA…', 'Starting OTA session…'),
        _t(
          'Enviando solicitud begin (MD5: $expectedMd5)…',
          'Sending begin request (MD5: $expectedMd5)…',
        ),
      );
      final beginJson = jsonEncode({
        'ota': 'begin',
        'size': image.length,
        'md5': expectedMd5,
      });
      await link.writeCtrl(Uint8List.fromList(utf8.encode(beginJson)));
      began = true;

      final ready = await nextEvent();
      if (ready == null) {
        throw BleOtaException(
          _t(
            'El ESP32 cerró la conexión antes de iniciar OTA.',
            'ESP32 closed the connection before starting OTA.',
          ),
        );
      }
      if (ready.op == 'err') {
        throw BleOtaException(
          _t(
            'El ESP32 rechazó la OTA: ${ready.msg ?? "error"}',
            'ESP32 rejected OTA: ${ready.msg ?? "error"}',
          ),
        );
      }
      if (ready.op != 'ready') {
        throw BleOtaException(
          _t(
            'Respuesta OTA inesperada: ${ready.op}',
            'Unexpected OTA response: ${ready.op}',
          ),
        );
      }

      final window = (ready.window != null && ready.window! > 0)
          ? ready.window!
          : 4096;
      final chunkSize = min(max(link.mtu - 3, 20), 240);
      emit(
        0.08,
        _t('Enviando firmware por BLE…', 'Sending firmware via BLE…'),
        _t(
          'Listo. Ventana ACK: $window B, bloque BLE: $chunkSize B (MTU ${link.mtu}).',
          'Ready. ACK window: $window B, BLE chunk: $chunkSize B (MTU ${link.mtu}).',
        ),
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
              ? _t(
                  'Confirmando ${(sent / 1024).toStringAsFixed(1)} / ${(image.length / 1024).toStringAsFixed(1)} KB…',
                  'Confirming ${(sent / 1024).toStringAsFixed(1)} / ${(image.length / 1024).toStringAsFixed(1)} KB…',
                )
              : null;
          if (logLine != null) lastLogAt = sent;
          emit(
            pct,
            _t(
              'Enviando ${(100 * sent / image.length).round()}%…',
              'Sending ${(100 * sent / image.length).round()}%…',
            ),
            logLine,
          );

          while (true) {
            final evt = await nextEvent();
            if (evt == null) {
              throw BleOtaException(
                _t(
                  'Conexión BLE perdida durante transferencia.',
                  'BLE connection lost during transfer.',
                ),
              );
            }
            if (evt.op == 'err') {
              throw BleOtaException(
                _t(
                  'Error OTA en ESP32: ${evt.msg ?? "desconocido"}',
                  'ESP32 OTA error: ${evt.msg ?? "unknown"}',
                ),
              );
            }
            if (evt.op == 'ack' && (evt.written ?? 0) >= nextAckAt) {
              break;
            }
          }
          nextAckAt = min(nextAckAt + window, image.length);
        } else {
          emit(
            pct,
            _t(
              'Enviando ${(100 * sent / image.length).round()}%…',
              'Sending ${(100 * sent / image.length).round()}%…',
            ),
          );
        }
      }

      emit(
        0.93,
        _t('Verificando MD5 en ESP32…', 'Verifying MD5 on ESP32…'),
        _t('Enviando comando end…', 'Sending end command…'),
      );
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
            _t(
              'OTA enviada (ESP32 reiniciando)',
              'OTA sent (ESP32 rebooting)',
            ),
            _t(
              'Conexión cerrada tras finalizar; verifica la nueva versión al reconectar.',
              'Connection closed after finishing; verify the new version after reconnecting.',
            ),
          );
          return;
        }
        if (evt.op == 'err') {
          throw BleOtaException(
            _t(
              'Verificación OTA falló: ${evt.msg ?? "MD5/espacio"}',
              'OTA verification failed: ${evt.msg ?? "MD5/space"}',
            ),
          );
        }
        if (evt.op == 'done') {
          finished = true;
          emit(
            1.0,
            _t('¡OTA completada!', 'OTA completed!'),
            _t(
              'MD5 verificado correctamente. El ESP32 está reiniciando…',
              'MD5 verified successfully. ESP32 is rebooting…',
            ),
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
