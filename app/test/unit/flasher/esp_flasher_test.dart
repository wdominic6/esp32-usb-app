import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketmcu/core/transport/serial_transport.dart';
import 'package:pocketmcu/core/transport/usb_serial_service.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/esp_flasher.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/esp_rom_loader.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/slip.dart';
import 'package:usb_serial/usb_serial.dart';

/// Simulador del bootloader ROM de la familia ESP32 para probar el flasheador
/// completo sin hardware físico.
class FakeEsp32RomTransport implements SerialTransport {
  FakeEsp32RomTransport({
    this.chip = EspChipInfo.esp32,
    this.respondToSync = true,
    this.corruptMd5 = false,
    this.failFirstBlockOnce = false,
  });

  final EspChipInfo chip;
  final bool respondToSync;
  final bool corruptMd5;
  bool failFirstBlockOnce;

  final _rxController = StreamController<Uint8List>.broadcast();
  final _decoder = SlipDecoder();

  final List<String> trace = [];
  int currentBaud = 115200;
  int? flashOffset;
  int? expectedBlocks;
  int? flashDeflBeginPayloadLen;
  int? flashDeflBeginEncryptArg;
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
      case EspCmd.getSecurityInfo:
        trace.add('cmd:GET_SECURITY_INFO');
        if (chip == EspChipInfo.esp32) {
          // ESP32 clásico no soporta GET_SECURITY_INFO.
          _sendResponse(EspCmd.getSecurityInfo, status: 1, error: 0x05);
        } else if (chip == EspChipInfo.esp32s2) {
          // ESP32-S2 devuelve 12 bytes sin chip_id ni api_version.
          _sendResponse(EspCmd.getSecurityInfo, extraBody: List.filled(12, 0));
        } else {
          final body = Uint8List(20);
          ByteData.sublistView(body)
            ..setUint32(12, chip.imageChipId, Endian.little)
            ..setUint32(16, 1, Endian.little);
          _sendResponse(EspCmd.getSecurityInfo, extraBody: body);
        }
      case EspCmd.readReg:
        final addr = ByteData.sublistView(payload).getUint32(0, Endian.little);
        trace.add('cmd:READ_REG:0x${addr.toRadixString(16)}');
        var value = 0;
        if (addr == EspRomLoader.chipDetectMagicReg) {
          value = chip.magicValue ?? 0;
        } else if (addr == chip.rtcSwdConfReg) {
          value = 0x00000005;
        }
        _sendResponse(EspCmd.readReg, value: value);
      case EspCmd.writeReg:
        expect(payload.length, 16);
        final p = ByteData.sublistView(payload);
        final addr = p.getUint32(0, Endian.little);
        final val = p.getUint32(4, Endian.little);
        trace.add(
          'cmd:WRITE_REG:0x${addr.toRadixString(16)}=0x${val.toRadixString(16)}',
        );
        _sendResponse(EspCmd.writeReg);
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
        flashDeflBeginPayloadLen = payload.length;
        final expectedLen = chip.flashDeflBeginHasEncryptArg ? 20 : 16;
        expect(payload.length, expectedLen);
        final writeSize = p.getUint32(0, Endian.little);
        final numBlocks = p.getUint32(4, Endian.little);
        final blockSize = p.getUint32(8, Endian.little);
        final offset = p.getUint32(12, Endian.little);
        if (chip.flashDeflBeginHasEncryptArg) {
          flashDeflBeginEncryptArg = p.getUint32(16, Endian.little);
          expect(flashDeflBeginEncryptArg, 0);
        }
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

  group('EspChipInfo & USB-Serial/JTAG helpers', () {
    test('maps known chip IDs and magic values', () {
      expect(EspChipInfo.fromChipId(5), EspChipInfo.esp32c3);
      expect(EspChipInfo.fromChipId(9), EspChipInfo.esp32s3);
      expect(EspChipInfo.fromChipId(13), EspChipInfo.esp32c6);
      expect(EspChipInfo.fromChipId(12), EspChipInfo.esp32c2);
      expect(EspChipInfo.fromChipId(16), EspChipInfo.esp32h2);
      expect(EspChipInfo.fromChipId(999), isNull);

      expect(EspChipInfo.fromMagicValue(0x00F01D83), EspChipInfo.esp32);
      expect(EspChipInfo.fromMagicValue(0x000007C6), EspChipInfo.esp32s2);
      expect(EspChipInfo.fromMagicValue(0xDEADBEEF), isNull);

      final jtagDevice = UsbDevice(
        '/dev/bus/usb/001/002',
        0x303A,
        0x1001,
        'ESP32-S3',
        'Espressif',
        1,
        '123',
        1,
      );
      final uartDevice = UsbDevice(
        '/dev/bus/usb/001/003',
        0x10C4,
        0xEA60,
        'CP2102',
        'SiLabs',
        2,
        '456',
        1,
      );
      expect(isEspNativeUsbJtag(jtagDevice), isTrue);
      expect(isEspNativeUsbJtag(uartDevice), isFalse);
      expect(isEspNativeUsbJtag(null), isFalse);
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
      expect(fake.flashDeflBeginPayloadLen, 16);
      expect(fake.flashedImage, image);
      expect(fake.currentBaud, 115200); // restaurado al finalizar
      expect(fake.trace, contains('cmd:SYNC'));
      expect(fake.trace, contains('cmd:GET_SECURITY_INFO'));
      expect(fake.trace, contains('cmd:READ_REG:0x40001000'));
      expect(fake.trace, contains('cmd:SPI_ATTACH'));
      expect(fake.trace, contains('cmd:CHANGE_BAUD:460800'));
      expect(fake.trace, contains('cmd:SPI_FLASH_MD5'));
      expect(stages.last.fraction, 1.0);
    });

    test(
        'detects ESP32-S3 via GET_SECURITY_INFO, disables watchdogs, skips baud change, and sends 20-byte FLASH_DEFL_BEGIN on USB-Serial/JTAG',
        () async {
      final fake = FakeEsp32RomTransport(chip: EspChipInfo.esp32s3);
      addTearDown(fake.dispose);

      final image = Uint8List.fromList(List<int>.generate(2048, (i) => i & 0xFF));
      final stages = <FlashProgress>[];

      await EspFlasher(fake, fastTimings: true, isEn: true).flash(
        image: image,
        offset: 0x0,
        targetBaud: 921600,
        usbJtagSerial: true,
        onProgress: stages.add,
      );

      expect(fake.flashedImage, image);
      expect(fake.flashDeflBeginPayloadLen, 20);
      expect(fake.flashDeflBeginEncryptArg, 0);
      expect(fake.trace, contains('cmd:GET_SECURITY_INFO'));
      expect(fake.trace, isNot(contains('cmd:CHANGE_BAUD:921600')));
      expect(fake.trace, isNot(contains('baud:115200')));
      // Watchdog disable sequence for ESP32-S3.
      expect(fake.trace, contains('cmd:WRITE_REG:0x600080b0=0x50d83aa1'));
      expect(fake.trace, contains('cmd:WRITE_REG:0x60008098=0x0'));
      expect(fake.trace, contains('cmd:WRITE_REG:0x600080b8=0x8f1d312a'));
      expect(fake.trace, contains('cmd:WRITE_REG:0x600080b4=0x80000005'));
      expect(stages.any((p) => p.stage.contains('ESP32-S3')), isTrue);
      // USBJTAGSerialReset starts with rts:false, dtr:false, dtr:true, rts:false, rts:true, dtr:false, rts:true, dtr:false, rts:false.
      expect(
        fake.trace.take(9).toList(),
        [
          'rts:false',
          'dtr:false',
          'dtr:true',
          'rts:false',
          'rts:true',
          'dtr:false',
          'rts:true',
          'dtr:false',
          'rts:false',
        ],
      );
    });

    test('detects ESP32-C3 via GET_SECURITY_INFO and disables C3 watchdogs',
        () async {
      final fake = FakeEsp32RomTransport(chip: EspChipInfo.esp32c3);
      addTearDown(fake.dispose);

      final image = Uint8List.fromList(List<int>.filled(512, 0x42));
      await EspFlasher(fake, fastTimings: true).flash(
        image: image,
        offset: 0x0,
        usbJtagSerial: true,
      );

      expect(fake.flashedImage, image);
      expect(fake.flashDeflBeginPayloadLen, 20);
      expect(fake.trace, contains('cmd:WRITE_REG:0x600080a8=0x50d83aa1'));
      expect(fake.trace, contains('cmd:WRITE_REG:0x60008090=0x0'));
      expect(fake.trace, contains('cmd:WRITE_REG:0x600080b0=0x8f1d312a'));
      expect(fake.trace, contains('cmd:WRITE_REG:0x600080ac=0x80000005'));
    });

    test(
        'detects ESP32-C6 via GET_SECURITY_INFO and uses 20-byte FLASH_DEFL_BEGIN without WDT writes',
        () async {
      final fake = FakeEsp32RomTransport(chip: EspChipInfo.esp32c6);
      addTearDown(fake.dispose);

      final image = Uint8List.fromList(List<int>.filled(512, 0x77));
      await EspFlasher(fake, fastTimings: true).flash(
        image: image,
        offset: 0x0,
        usbJtagSerial: true,
      );

      expect(fake.flashedImage, image);
      expect(fake.flashDeflBeginPayloadLen, 20);
      expect(fake.trace.where((e) => e.startsWith('cmd:WRITE_REG:')), isEmpty);
    });

    test(
        'detects ESP32-S2 via 12-byte GET_SECURITY_INFO fallback to READ_REG magic and uses 20-byte FLASH_DEFL_BEGIN',
        () async {
      final fake = FakeEsp32RomTransport(chip: EspChipInfo.esp32s2);
      addTearDown(fake.dispose);

      final image = Uint8List.fromList(List<int>.filled(256, 0x99));
      final stages = <FlashProgress>[];
      await EspFlasher(fake, fastTimings: true).flash(
        image: image,
        offset: 0x10000,
        onProgress: stages.add,
      );

      expect(fake.flashedImage, image);
      expect(fake.flashDeflBeginPayloadLen, 20);
      expect(fake.trace, contains('cmd:GET_SECURITY_INFO'));
      expect(fake.trace, contains('cmd:READ_REG:0x40001000'));
      expect(stages.any((p) => p.stage.contains('ESP32-S2')), isTrue);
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
