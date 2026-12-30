import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../../core/transport/serial_transport.dart';
import '../flash_progress.dart';
import 'esp_rom_loader.dart';

export '../flash_progress.dart';
export 'esp_chip.dart';

enum FlashMode {
  /// Solo el binario de la aplicación (`firmware.bin` en `0x10000`).
  appOnly('Solo app (0x10000)', 0x10000),

  /// Imagen completa combinada (`firmware_merged.bin` en `0x0`).
  fullImage('Imagen completa (0x0)', 0x0);

  const FlashMode(this.label, this.offset);
  final String label;
  final int offset;
}

/// Orquesta el flasheo completo de un `.bin` en la familia ESP32
/// (`ESP32`, `S2`, `S3`, `C3`, `C6`, `C2`, `H2`) usando el bootloader ROM
/// (`--no-stub`), tanto por puente UART como por USB-Serial/JTAG nativo.
class EspFlasher {
  EspFlasher(this.transport, {this.fastTimings = false, this.isEn = false});

  final SerialTransport transport;
  final bool fastTimings;
  final bool isEn;

  String _t(String es, String en) => isEn ? en : es;

  Future<void> flash({
    required Uint8List image,
    required int offset,
    int targetBaud = 460800,
    bool verifyMd5 = true,
    bool usbJtagSerial = false,
    void Function(FlashProgress progress)? onProgress,
  }) async {
    if (image.isEmpty) {
      throw EspLoaderException(
        _t('El archivo de firmware está vacío.', 'The firmware file is empty.'),
      );
    }

    final loader =
        EspRomLoader(transport, fastTimings: fastTimings, isEn: isEn);
    void emit(double fraction, String stage, [String? log]) {
      onProgress?.call(
        FlashProgress(fraction: fraction, stage: stage, logLine: log),
      );
    }

    try {
      emit(
        0.02,
        _t('Entrando al bootloader…', 'Entering bootloader…'),
        usbJtagSerial
            ? _t(
                'USB-Serial/JTAG nativo detectado; enviando secuencia de reset…',
                'Native USB-Serial/JTAG detected; sending reset sequence…',
              )
            : _t(
                'Configurando puerto a 115200 baud y enviando secuencia DTR/RTS…',
                'Setting port to 115200 baud and sending DTR/RTS sequence…',
              ),
      );
      if (!usbJtagSerial) {
        await transport.setBaudRate(115200);
      }

      // Reintenta el auto-reset 2 veces antes de pedir el botón BOOT manual.
      var synced = false;
      for (var round = 1; round <= 2; round++) {
        await loader.enterBootloader(usbJtagSerial: usbJtagSerial);
        try {
          await loader.sync(attempts: 6);
          synced = true;
          break;
        } on EspLoaderException {
          emit(
            0.04,
            _t(
              'Reintentando sincronización ($round/2)…',
              'Retrying sync ($round/2)…',
            ),
            _t(
              'Sin respuesta a SYNC (intento $round/2).',
              'No response to SYNC (attempt $round/2).',
            ),
          );
        }
      }
      if (!synced) {
        throw EspLoaderException(
          _t(
            'El ESP32 no entró al bootloader. Mantén presionado el botón BOOT '
            'en la placa, pulsa Flashear y suéltalo cuando avance.',
            'ESP32 did not enter bootloader mode. Hold down the BOOT button '
            'on the board, tap Flash, and release it once progress starts.',
          ),
        );
      }
      emit(
        0.08,
        _t('Sincronizado con el ROM', 'Synced with ROM'),
        'SYNC OK.',
      );

      final detection = await loader.detectChip();
      final chipName = detection.displayName;
      final idLabel = detection.identifierLabel;
      if (detection.chip != null) {
        emit(
          0.10,
          _t('$chipName detectado', '$chipName detected'),
          _t(
            'Chip confirmado: $chipName ($idLabel).',
            'Confirmed chip: $chipName ($idLabel).',
          ),
        );
      } else {
        emit(
          0.10,
          _t('Chip detectado ($idLabel)', 'Chip detected ($idLabel)'),
          _t(
            'Aviso: chip $idLabel no reconocido explícitamente; continuando…',
            'Notice: chip $idLabel not explicitly listed; continuing…',
          ),
        );
      }

      if (usbJtagSerial &&
          detection.chip != null &&
          detection.chip!.disableWatchdogsOnUsbJtag) {
        try {
          await loader.disableWatchdogs(detection.chip!);
          emit(
            0.11,
            _t('Watchdogs ajustados', 'Watchdogs configured'),
            _t(
              'RTC WDT desactivado y SWD en autofeed para $chipName (USB-Serial/JTAG).',
              'RTC WDT disabled and SWD autofeed enabled for $chipName (USB-Serial/JTAG).',
            ),
          );
        } on EspLoaderException catch (e) {
          emit(
            0.11,
            _t('Aviso en watchdogs', 'Watchdog warning'),
            _t(
              'No se pudieron ajustar los watchdogs (${e.message}); continuando…',
              'Could not configure watchdogs (${e.message}); continuing…',
            ),
          );
        }
      }

      emit(
        0.12,
        _t('Configurando flash SPI…', 'Configuring SPI flash…'),
        _t(
          'Enviando SPI_ATTACH y SPI_SET_PARAMS.',
          'Sending SPI_ATTACH and SPI_SET_PARAMS.',
        ),
      );
      await loader.spiAttach();
      await loader.spiSetParams();

      if (usbJtagSerial) {
        emit(
          0.17,
          _t('USB-Serial/JTAG nativo', 'Native USB-Serial/JTAG'),
          _t(
            'USB-Serial/JTAG nativo: omitiendo cambio de baudrate.',
            'Native USB-Serial/JTAG: skipping baud rate change.',
          ),
        );
      } else if (targetBaud != 115200) {
        emit(
          0.15,
          _t(
            'Subiendo velocidad a $targetBaud baud…',
            'Increasing baud rate to $targetBaud…',
          ),
          _t(
            'Cambiando baud rate a $targetBaud…',
            'Changing baud rate to $targetBaud…',
          ),
        );
        try {
          await loader.changeBaud(targetBaud);
          emit(
            0.17,
            _t('Velocidad $targetBaud baud', 'Speed $targetBaud baud'),
            _t(
              'Baud rate cambiado a $targetBaud.',
              'Baud rate changed to $targetBaud.',
            ),
          );
        } on EspLoaderException catch (e) {
          emit(
            0.17,
            _t('Usando 115200 baud', 'Using 115200 baud'),
            _t(
              'No se pudo subir a $targetBaud (${e.message}); continuando a 115200.',
              'Could not switch to $targetBaud (${e.message}); continuing at 115200.',
            ),
          );
          await transport.setBaudRate(115200);
        }
      }

      emit(
        0.20,
        _t('Comprimiendo firmware…', 'Compressing firmware…'),
        _t(
          'Comprimiendo ${image.length} bytes con zlib…',
          'Compressing ${image.length} bytes with zlib…',
        ),
      );
      final compressed = Uint8List.fromList(ZLibEncoder(level: 6).convert(image));
      final ratio = (100 * compressed.length / image.length).toStringAsFixed(0);
      emit(
        0.22,
        _t('Borrando flash…', 'Erasing flash…'),
        _t(
          'Comprimido a ${compressed.length} bytes ($ratio%). '
          'Borrando región en 0x${offset.toRadixString(16)}…',
          'Compressed to ${compressed.length} bytes ($ratio%). '
          'Erasing region at 0x${offset.toRadixString(16)}…',
        ),
      );

      final numBlocks = await loader.flashDeflBegin(
        uncompressedSize: image.length,
        compressedSize: compressed.length,
        offset: offset,
        includeEncryptArg: detection.flashDeflBeginHasEncryptArg,
      );
      emit(
        0.28,
        _t('Escribiendo ($numBlocks bloques)…', 'Writing ($numBlocks blocks)…'),
        _t(
          'Borrado completo. Enviando $numBlocks bloques de 1 KB…',
          'Erase complete. Sending $numBlocks 1 KB blocks…',
        ),
      );

      const blockSize = EspRomLoader.romFlashWriteSize;
      for (var seq = 0; seq < numBlocks; seq++) {
        final start = seq * blockSize;
        final end = min(start + blockSize, compressed.length);
        final chunk = Uint8List.sublistView(compressed, start, end);
        await loader.flashDeflBlock(chunk, seq);

        final pct = 0.28 + 0.62 * ((seq + 1) / numBlocks);
        final shouldLog = seq == 0 || (seq + 1) % 32 == 0 || seq + 1 == numBlocks;
        emit(
          pct,
          _t(
            'Escribiendo ${seq + 1}/$numBlocks (${(100 * (seq + 1) / numBlocks).round()}%)',
            'Writing ${seq + 1}/$numBlocks (${(100 * (seq + 1) / numBlocks).round()}%)',
          ),
          shouldLog
              ? _t(
                  'Bloque ${seq + 1}/$numBlocks OK',
                  'Block ${seq + 1}/$numBlocks OK',
                )
              : null,
        );
      }

      // Nota: en el ROM del ESP32 NO se envía FLASH_DEFL_END antes de MD5
      // porque FLASH_DEFL_END sale del bootloader ROM.
      if (verifyMd5) {
        emit(
          0.93,
          _t('Verificando MD5…', 'Verifying MD5…'),
          _t('Calculando MD5 en $chipName…', 'Computing MD5 on $chipName…'),
        );
        final expected = md5.convert(image).toString().toLowerCase();
        final actual = await loader.flashMd5(offset, image.length);
        if (actual != expected) {
          throw EspLoaderException(
            _t(
              'MD5 no coincide.\nEsperado: $expected\nEn flash: $actual',
              'MD5 mismatch.\nExpected: $expected\nIn flash: $actual',
            ),
          );
        }
        emit(
          0.97,
          _t('MD5 verificado', 'MD5 verified'),
          _t('MD5 correcto: $actual', 'MD5 match: $actual'),
        );
      }

      emit(
        0.99,
        _t('Reiniciando $chipName…', 'Rebooting $chipName…'),
        usbJtagSerial
            ? _t('Reiniciando placa por USB-Serial/JTAG…', 'Rebooting board via USB-Serial/JTAG…')
            : _t(
                'Volviendo a 115200 baud y reiniciando placa…',
                'Returning to 115200 baud and rebooting board…',
              ),
      );
      if (!usbJtagSerial) {
        await transport.setBaudRate(115200);
      }
      await loader.hardReset(usbJtagSerial: usbJtagSerial);
      emit(
        1.0,
        _t('¡Flasheo completado!', 'Flashing complete!'),
        _t('$chipName reiniciado y listo.', '$chipName rebooted and ready.'),
      );
    } finally {
      await loader.stopListening();
      if (!usbJtagSerial) {
        try {
          await transport.setBaudRate(115200);
        } catch (_) {}
      }
    }
  }
}
