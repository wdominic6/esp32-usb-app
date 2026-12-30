import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketmcu/core/transport/serial_transport.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/esp_flasher.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/esp_rom_loader.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/slip.dart';

/// Simulador del bootloader ROM del ESP32 para probar el flasheador completo
/// sin hardware físico.
class FakeEsp32RomTransport implements SerialTransport {
  FakeEsp32RomTransport({
    this.respondToSync = true,
    this.corruptMd5 = false,
    this.failFirstBlockOnce = false,
  });

  final bool respondToSync;
  final bool corruptMd5;
  bool failFirstBlockOnce;

  final _rxController = StreamController<Uint8List>.broadcast();
  final _decoder = SlipDecoder();

  final List<String> trace = [];
  int currentBaud = 115200;
  int? flashOffset;
  int? expectedBlocks;
  final BytesBuilder _compressedBuf = BytesBuilder();
  Uint8List? flashedImage;

  @override
  Stream<Uint8List> get input => _rxController.stream;

  @override
  Future<void> setBaudRate(int baud) async {
    currentBaud = baud;
    trace.add('baud:$baud');
  }

  @override
  Future<void> setDTR(bool value) async => trace.add('dtr:$value');

  @override
  Future<void> setRTS(bool value) async => trace.add('rts:$value');

  @override
  Future<void> write(Uint8List data) async {
    for (final packet in _decoder.add(data)) {
      _handleCommand(packet);
    }
  }

  void _sendResponse(
    int op, {
    int value = 0,
    List<int> extraBody = const [],
    int status = 0,
    int error = 0,
  }) {
    // ROM del ESP32 devuelve 4 bytes de estado: [status, error, 0, 0].
    final body = Uint8List.fromList([...extraBody, status, error, 0, 0]);
    final frame = Uint8List(8 + body.length);
    final bd = ByteData.sublistView(frame);
    bd.setUint8(0, 0x01); // response
    bd.setUint8(1, op);
    bd.setUint16(2, body.length, Endian.little);
    bd.setUint32(4, value, Endian.little);
    frame.setRange(8, frame.length, body);

    final encoded = SlipCodec.encode(frame);
    // Entregar en fragmentos pequeños para simular USB real.
    Future.microtask(() {
      const step = 7;
      for (var i = 0; i < encoded.length; i += step) {
        final end = (i + step < encoded.length) ? i + step : encoded.length;
        _rxController.add(Uint8List.sublistView(encoded, i, end));
      }
    });
  }

  void _handleCommand(Uint8List raw) {
    final bd = ByteData.sublistView(raw);
    final dir = bd.getUint8(0);
    final op = bd.getUint8(1);
    final size = bd.getUint16(2, Endian.little);
    final csum = bd.getUint32(4, Endian.little);
    final payload = Uint8List.sublistView(raw, 8, 8 + size);
    expect(dir, 0x00);

    switch (op) {
      case EspCmd.sync:
        trace.add('cmd:SYNC');
        if (!respondToSync) return;
        // El ROM real responde con múltiples tramas de SYNC.
        for (var i = 0; i < 4; i++) {
          _sendResponse(EspCmd.sync, value: 0x20120707);
        }
      case EspCmd.readReg:
        final addr = ByteData.sublistView(payload).getUint32(0, Endian.little);
        trace.add('cmd:READ_REG:0x${addr.toRadixString(16)}');
        _sendResponse(
          EspCmd.readReg,
          value: addr == EspRomLoader.chipDetectMagicReg
              ? EspRomLoader.esp32MagicValue
              : 0,
        );
      case EspCmd.spiAttach:
        expect(payload.length, 8);
        trace.add('cmd:SPI_ATTACH');
        _sendResponse(EspCmd.spiAttach);
      case EspCmd.spiSetParams:
        expect(payload.length, 24);
        trace.add('cmd:SPI_SET_PARAMS');
        _sendResponse(EspCmd.spiSetParams);
      case EspCmd.changeBaudrate:
        final p = ByteData.sublistView(payload);
        final newBaud = p.getUint32(0, Endian.little);
        final oldBaud = p.getUint32(4, Endian.little);
        expect(oldBaud, 0); // ROM requiere 0
        trace.add('cmd:CHANGE_BAUD:$newBaud');
        _sendResponse(EspCmd.changeBaudrate);
      case EspCmd.flashDeflBegin:
        final p = ByteData.sublistView(payload);
        final writeSize = p.getUint32(0, Endian.little);
        final numBlocks = p.getUint32(4, Endian.little);
        final blockSize = p.getUint32(8, Endian.little);
        final offset = p.getUint32(12, Endian.little);
        expect(blockSize, EspRomLoader.romFlashWriteSize);
        expect(writeSize % blockSize, 0);
        flashOffset = offset;
        expectedBlocks = numBlocks;
        _compressedBuf.clear();
        trace.add('cmd:FLASH_DEFL_BEGIN:0x${offset.toRadixString(16)}:$numBlocks');
        _sendResponse(EspCmd.flashDeflBegin);
      case EspCmd.flashDeflData:
        final p = ByteData.sublistView(payload);
        final dataLen = p.getUint32(0, Endian.little);
        final seq = p.getUint32(4, Endian.little);
        final chunk = Uint8List.sublistView(payload, 16, 16 + dataLen);
        expect(EspRomLoader.checksum(chunk), csum);

        if (failFirstBlockOnce && seq == 0) {
          failFirstBlockOnce = false;
          _sendResponse(EspCmd.flashDeflData, status: 1, error: 0x07);
          return;
        }
        _compressedBuf.add(chunk);
        if (seq + 1 == expectedBlocks) {
          flashedImage =
              Uint8List.fromList(ZLibDecoder().convert(_compressedBuf.toBytes()));
        }
        _sendResponse(EspCmd.flashDeflData);
      case EspCmd.spiFlashMd5:
        final p = ByteData.sublistView(payload);
        final offset = p.getUint32(0, Endian.little);
        final len = p.getUint32(4, Endian.little);
        expect(offset, flashOffset);
        final img = flashedImage!;
        final digest = corruptMd5
            ? '00000000000000000000000000000000'
            : md5.convert(img.sublist(0, len)).toString();
        trace.add('cmd:SPI_FLASH_MD5');
        // El ROM devuelve 32 bytes ASCII hex antes de los 4 bytes de estado.
        _sendResponse(EspCmd.spiFlashMd5, extraBody: ascii.encode(digest));
      default:
        fail('Comando inesperado: 0x${op.toRadixString(16)}');
    }
  }

  Future<void> dispose() => _rxController.close();
}

void main() {
  group('SlipCodec & SlipDecoder', () {
    test('round-trips bytes containing 0xC0 and 0xDB across fragments', () {
      final original = Uint8List.fromList([0x01, 0xC0, 0x02, 0xDB, 0xDC, 0xDD, 0xC0]);
      final encoded = SlipCodec.encode(original);
      expect(encoded.first, SlipCodec.end);
      expect(encoded.last, SlipCodec.end);

      final decoder = SlipDecoder();
      final out = <Uint8List>[];
      // Prefijo con basura fuera de trama.
      out.addAll(decoder.add(Uint8List.fromList([0x11, 0x22])));
      for (final b in encoded) {
        out.addAll(decoder.add(Uint8List.fromList([b])));
      }
      expect(out.length, 1);
      expect(out.first, original);
    });
  });

  group('EspRomLoader.checksum', () {
    test('matches XOR with 0xEF seed', () {
      expect(EspRomLoader.checksum(Uint8List(0)), 0xEF);
      expect(EspRomLoader.checksum(Uint8List.fromList([0x01, 0x02])), 0xEF ^ 0x01 ^ 0x02);
    });
  });

  group('EspFlasher (end-to-end against simulated ESP32 ROM)', () {
    test('flashes compressed firmware, retries bad block, and verifies MD5', () async {
      final fake = FakeEsp32RomTransport(failFirstBlockOnce: true);
      addTearDown(fake.dispose);

      // Imagen de prueba de ~5 KB (varios bloques de 1 KB tras comprimir).
      final image = Uint8List.fromList(
        List<int>.generate(5432, (i) => (i * 37 + (i >> 3)) & 0xFF),
      );
      final stages = <FlashProgress>[];

      final flasher = EspFlasher(fake, fastTimings: true);
      await flasher.flash(
        image: image,
        offset: FlashMode.appOnly.offset,
        targetBaud: 460800,
        onProgress: stages.add,
      );

      expect(fake.flashOffset, 0x10000);
      expect(fake.flashedImage, image);
      expect(fake.currentBaud, 115200); // restaurado al finalizar
      expect(fake.trace, contains('cmd:SYNC'));
      expect(fake.trace, contains('cmd:READ_REG:0x40001000'));
      expect(fake.trace, contains('cmd:SPI_ATTACH'));
      expect(fake.trace, contains('cmd:CHANGE_BAUD:460800'));
      expect(fake.trace, contains('cmd:SPI_FLASH_MD5'));
      expect(stages.last.fraction, 1.0);
    });

    test('fails with helpful error if MD5 does not match', () async {
      final fake = FakeEsp32RomTransport(corruptMd5: true);
      addTearDown(fake.dispose);

      final image = Uint8List.fromList(List<int>.filled(256, 0xAA));
      final flasher = EspFlasher(fake, fastTimings: true);

      await expectLater(
        flasher.flash(image: image, offset: 0x10000),
        throwsA(
          isA<EspLoaderException>().having(
            (e) => e.message,
            'message',
            contains('MD5 no coincide'),
          ),
        ),
      );
    });

    test('fails with BOOT button guidance if ESP32 does not answer SYNC', () async {
      final fake = FakeEsp32RomTransport(respondToSync: false);
      addTearDown(fake.dispose);

      final image = Uint8List.fromList(List<int>.filled(64, 0x55));
      final flasher = EspFlasher(fake, fastTimings: true);

      await expectLater(
        flasher.flash(image: image, offset: 0x10000),
        throwsA(
          isA<EspLoaderException>().having(
            (e) => e.message,
            'message',
            contains('BOOT'),
          ),
        ),
      );
    });

    test('emits English stage and MD5 mismatch error when isEn is true',
        () async {
      final fakeOk = FakeEsp32RomTransport();
      addTearDown(fakeOk.dispose);
      final stages = <FlashProgress>[];
      final image = Uint8List.fromList(List<int>.filled(128, 0x33));

      await EspFlasher(fakeOk, fastTimings: true, isEn: true).flash(
        image: image,
        offset: 0x10000,
        onProgress: stages.add,
      );
      expect(stages.last.stage, 'Flashing complete!');

      final fakeBadMd5 = FakeEsp32RomTransport(corruptMd5: true);
      addTearDown(fakeBadMd5.dispose);
      await expectLater(
        EspFlasher(fakeBadMd5, fastTimings: true, isEn: true)
            .flash(image: image, offset: 0x10000),
        throwsA(
          isA<EspLoaderException>().having(
            (e) => e.message,
            'message',
            contains('MD5 mismatch'),
          ),
        ),
      );
    });
  });
}
