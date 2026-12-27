import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../services/serial_transport.dart';
import 'esp_rom_loader.dart';

enum FlashMode {
  /// Solo el binario de la aplicación (`firmware.bin` en `0x10000`).
  appOnly('Solo app (0x10000)', 0x10000),

  /// Imagen completa combinada (`firmware_merged.bin` en `0x0`).
  fullImage('Imagen completa (0x0)', 0x0);

  const FlashMode(this.label, this.offset);
  final String label;
  final int offset;
}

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

/// Orquesta el flasheo completo de un `.bin` en un ESP32 clásico usando el
/// bootloader ROM (`--no-stub`).
class EspFlasher {
  EspFlasher(this.transport, {this.fastTimings = false});

  final SerialTransport transport;
  final bool fastTimings;

  Future<void> flash({
    required Uint8List image,
    required int offset,
    int targetBaud = 460800,
    bool verifyMd5 = true,
    void Function(FlashProgress progress)? onProgress,
  }) async {
    if (image.isEmpty) {
      throw EspLoaderException('El archivo de firmware está vacío.');
    }

    final loader = EspRomLoader(transport, fastTimings: fastTimings);
    void emit(double fraction, String stage, [String? log]) {
      onProgress?.call(
        FlashProgress(fraction: fraction, stage: stage, logLine: log),
      );
    }

    try {
      emit(0.02, 'Entrando al bootloader…',
          'Configurando puerto a 115200 baud y enviando secuencia DTR/RTS…');
      await transport.setBaudRate(115200);

      // Reintenta el auto-reset 2 veces antes de pedir el botón BOOT manual.
      var synced = false;
      for (var round = 1; round <= 2; round++) {
        await loader.enterBootloader();
        try {
          await loader.sync(attempts: 6);
          synced = true;
          break;
        } on EspLoaderException {
          emit(0.04, 'Reintentando sincronización ($round/2)…',
              'Sin respuesta a SYNC (intento $round/2).');
        }
      }
      if (!synced) {
        throw EspLoaderException(
          'El ESP32 no entró al bootloader. Mantén presionado el botón BOOT '
          'en la placa, pulsa Flashear y suéltalo cuando avance.',
        );
      }
      emit(0.08, 'Sincronizado con el ROM', 'SYNC OK.');

      final magic = await loader.readReg(EspRomLoader.chipDetectMagicReg);
      final magicHex = '0x${magic.toRadixString(16).padLeft(8, '0')}';
      if (magic == EspRomLoader.esp32MagicValue) {
        emit(0.10, 'ESP32 detectado', 'Chip confirmado: ESP32 ($magicHex).');
      } else {
        emit(
          0.10,
          'Chip detectado ($magicHex)',
          'Aviso: registro de chip $magicHex distinto al ESP32 clásico; continuando…',
        );
      }

      emit(0.12, 'Configurando flash SPI…', 'Enviando SPI_ATTACH y SPI_SET_PARAMS.');
      await loader.spiAttach();
      await loader.spiSetParams();

      if (targetBaud != 115200) {
        emit(0.15, 'Subiendo velocidad a $targetBaud baud…',
            'Cambiando baud rate a $targetBaud…');
        try {
          await loader.changeBaud(targetBaud);
          emit(0.17, 'Velocidad $targetBaud baud', 'Baud rate cambiado a $targetBaud.');
        } on EspLoaderException catch (e) {
          emit(
            0.17,
            'Usando 115200 baud',
            'No se pudo subir a $targetBaud (${e.message}); continuando a 115200.',
          );
          await transport.setBaudRate(115200);
        }
      }

      emit(0.20, 'Comprimiendo firmware…',
          'Comprimiendo ${image.length} bytes con zlib…');
      final compressed = Uint8List.fromList(ZLibEncoder(level: 6).convert(image));
      final ratio = (100 * compressed.length / image.length).toStringAsFixed(0);
      emit(
        0.22,
        'Borrando flash…',
        'Comprimido a ${compressed.length} bytes ($ratio%). '
            'Borrando región en 0x${offset.toRadixString(16)}…',
      );

      final numBlocks = await loader.flashDeflBegin(
        uncompressedSize: image.length,
        compressedSize: compressed.length,
        offset: offset,
      );
      emit(0.28, 'Escribiendo ($numBlocks bloques)…',
          'Borrado completo. Enviando $numBlocks bloques de 1 KB…');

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
          'Escribiendo ${seq + 1}/$numBlocks (${(100 * (seq + 1) / numBlocks).round()}%)',
          shouldLog ? 'Bloque ${seq + 1}/$numBlocks OK' : null,
        );
      }

      // Nota: en el ROM del ESP32 NO se envía FLASH_DEFL_END antes de MD5
      // porque FLASH_DEFL_END sale del bootloader ROM.
      if (verifyMd5) {
        emit(0.93, 'Verificando MD5…', 'Calculando MD5 en el ESP32…');
        final expected = md5.convert(image).toString().toLowerCase();
        final actual = await loader.flashMd5(offset, image.length);
        if (actual != expected) {
          throw EspLoaderException(
            'MD5 no coincide.\nEsperado: $expected\nEn flash: $actual',
          );
        }
        emit(0.97, 'MD5 verificado', 'MD5 correcto: $actual');
      }

      emit(0.99, 'Reiniciando ESP32…', 'Volviendo a 115200 baud y reiniciando placa…');
      await transport.setBaudRate(115200);
      await loader.hardReset();
      emit(1.0, '¡Flasheo completado!', 'ESP32 reiniciado y listo.');
    } finally {
      await loader.stopListening();
      try {
        await transport.setBaudRate(115200);
      } catch (_) {}
    }
  }
}
