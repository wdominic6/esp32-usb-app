import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketmcu/core/transport/serial_transport.dart';
import 'package:pocketmcu/features/flasher/protocols/arduino/intel_hex.dart';
import 'package:pocketmcu/features/flasher/protocols/arduino/stk500_flasher.dart';
import 'package:pocketmcu/features/flasher/protocols/flash_progress.dart';

/// Simulador del bootloader Optiboot / STK500v1 (ATmega328P) para pruebas
/// completas sin hardware físico.
class FakeOptibootTransport implements SerialTransport {
  FakeOptibootTransport({
    this.respondToSync = true,
    this.corruptReadByte = false,
  });

  final bool respondToSync;
  final bool corruptReadByte;

  final _rxController = StreamController<Uint8List>.broadcast();
  final List<int> _rxBuf = [];
  final Uint8List flashMemory = Uint8List(32768)..fillRange(0, 32768, 0xFF);
  int currentWordAddress = 0;
  int currentBaud = 115200;
  bool inProgMode = false;
  bool leftProgMode = false;

  @override
  Stream<Uint8List> get input => _rxController.stream;

  @override
  Future<void> setBaudRate(int baud) async => currentBaud = baud;

  @override
  Future<void> setDTR(bool value) async {}

  @override
  Future<void> setRTS(bool value) async {}

  @override
  Future<void> write(Uint8List data) async {
    _rxBuf.addAll(data);
    _process();
  }

  void _reply(List<int> bytes) {
    final pkt = Uint8List.fromList(bytes);
    Future.microtask(() {
      const step = 5;
      for (var i = 0; i < pkt.length; i += step) {
        final end = (i + step < pkt.length) ? i + step : pkt.length;
        _rxController.add(Uint8List.sublistView(pkt, i, end));
      }
    });
  }

  void _process() {
    while (_rxBuf.isNotEmpty) {
      final cmd = _rxBuf[0];
      switch (cmd) {
        case Stk500Cmd.getSync:
          if (_rxBuf.length < 2) return;
          expect(_rxBuf[1], Stk500Cmd.syncCrcEop);
          _rxBuf.removeRange(0, 2);
          if (respondToSync) {
            _reply([Stk500Cmd.respInSync, Stk500Cmd.respOk]);
          }
        case Stk500Cmd.readSign:
          if (_rxBuf.length < 2) return;
          expect(_rxBuf[1], Stk500Cmd.syncCrcEop);
          _rxBuf.removeRange(0, 2);
          _reply([Stk500Cmd.respInSync, 0x1E, 0x95, 0x0F, Stk500Cmd.respOk]);
        case Stk500Cmd.enterProgmode:
          if (_rxBuf.length < 2) return;
          expect(_rxBuf[1], Stk500Cmd.syncCrcEop);
          _rxBuf.removeRange(0, 2);
          inProgMode = true;
          _reply([Stk500Cmd.respInSync, Stk500Cmd.respOk]);
        case Stk500Cmd.leaveProgmode:
          if (_rxBuf.length < 2) return;
          expect(_rxBuf[1], Stk500Cmd.syncCrcEop);
          _rxBuf.removeRange(0, 2);
          inProgMode = false;
          leftProgMode = true;
          _reply([Stk500Cmd.respInSync, Stk500Cmd.respOk]);
        case Stk500Cmd.loadAddress:
          if (_rxBuf.length < 4) return;
          expect(_rxBuf[3], Stk500Cmd.syncCrcEop);
          currentWordAddress = _rxBuf[1] | (_rxBuf[2] << 8);
          _rxBuf.removeRange(0, 4);
          _reply([Stk500Cmd.respInSync, Stk500Cmd.respOk]);
        case Stk500Cmd.progPage:
          if (_rxBuf.length < 4) return;
          final len = (_rxBuf[1] << 8) | _rxBuf[2];
          if (_rxBuf.length < 5 + len) return;
          expect(_rxBuf[3], Stk500Cmd.flashMemType);
          expect(_rxBuf[4 + len], Stk500Cmd.syncCrcEop);
          final byteAddr = currentWordAddress * 2;
          for (var i = 0; i < len; i++) {
            flashMemory[byteAddr + i] = _rxBuf[4 + i];
          }
          _rxBuf.removeRange(0, 5 + len);
          _reply([Stk500Cmd.respInSync, Stk500Cmd.respOk]);
        case Stk500Cmd.readPage:
          if (_rxBuf.length < 5) return;
          final len = (_rxBuf[1] << 8) | _rxBuf[2];
          expect(_rxBuf[3], Stk500Cmd.flashMemType);
          expect(_rxBuf[4], Stk500Cmd.syncCrcEop);
          _rxBuf.removeRange(0, 5);
          final byteAddr = currentWordAddress * 2;
          final chunk = List<int>.generate(
            len,
            (i) => flashMemory[byteAddr + i],
          );
          if (corruptReadByte && chunk.isNotEmpty) {
            chunk[0] ^= 0xFF;
          }
          _reply([Stk500Cmd.respInSync, ...chunk, Stk500Cmd.respOk]);
        default:
          fail('Comando STK500 inesperado: 0x${cmd.toRadixString(16)}');
      }
    }
  }

  Future<void> dispose() => _rxController.close();
}

void main() {
  group('IntelHexParser', () {
    test('parses valid Intel HEX records with checksum verification', () {
      const sampleHex =
          ':0400000001020304F2\n'
          ':04000800AABBCCDDE6\n'
          ':00000001FF\n';
      final img = IntelHexParser.parseString(sampleHex);
      expect(img.startAddress, 0);
      expect(img.dataBytesCount, 8);
      expect(img.bytes.length, 12);
      expect(img.bytes.sublist(0, 4), [0x01, 0x02, 0x03, 0x04]);
      expect(img.bytes.sublist(4, 8), [0xFF, 0xFF, 0xFF, 0xFF]);
      expect(img.bytes.sublist(8, 12), [0xAA, 0xBB, 0xCC, 0xDD]);
    });

    test('rejects bad checksum and missing EOF', () {
      expect(
        () => IntelHexParser.parseString(':040000000102030400\n:00000001FF\n'),
        throwsA(isA<IntelHexException>()),
      );
      expect(
        () => IntelHexParser.parseString(':0400000001020304F2\n'),
        throwsA(isA<IntelHexException>()),
      );
    });
  });

  group('Stk500Flasher (end-to-end against simulated Optiboot)', () {
    test('flashes and verifies compiled Arduino Uno .hex image', () async {
      final hexFile = File('../releases/firmware/arduino_uno_firmware.hex');
      final image = hexFile.existsSync()
          ? IntelHexParser.parseBytes(hexFile.readAsBytesSync()).bytes
          : Uint8List.fromList(List<int>.generate(600, (i) => (i * 19) & 0xFF));

      final fake = FakeOptibootTransport();
      addTearDown(fake.dispose);

      final flasher = Stk500Flasher(fake, fastTimings: true);
      var finalPct = 0.0;
      await flasher.flash(
        image: image,
        profile: ArduinoFlashProfile.unoOrNanoNew,
        verify: true,
        onProgress: (p) => finalPct = p.fraction,
      );

      expect(finalPct, 1.0);
      expect(fake.leftProgMode, isTrue);
      expect(fake.flashMemory.sublist(0, image.length), image);
    });

    test('detects verification mismatch', () async {
      final fake = FakeOptibootTransport(corruptReadByte: true);
      addTearDown(fake.dispose);

      final flasher = Stk500Flasher(fake, fastTimings: true);
      await expectLater(
        flasher.flash(
          image: Uint8List.fromList(List<int>.filled(200, 0x42)),
          profile: ArduinoFlashProfile.nanoOld,
          verify: true,
        ),
        throwsA(
          isA<Stk500Exception>().having(
            (e) => e.message,
            'message',
            contains('Verificación falló'),
          ),
        ),
      );
    });

    test('gives helpful guidance when bootloader does not respond', () async {
      final fake = FakeOptibootTransport(respondToSync: false);
      addTearDown(fake.dispose);

      final flasher = Stk500Flasher(fake, fastTimings: true);
      await expectLater(
        flasher.flash(
          image: Uint8List.fromList(List<int>.filled(64, 0x11)),
          profile: ArduinoFlashProfile.unoOrNanoNew,
        ),
        throwsA(
          isA<Stk500Exception>().having(
            (e) => e.message,
            'message',
            contains('57600'),
          ),
        ),
      );
    });

    test('emits English stage and verification/parse errors when isEn is true',
        () async {
      expect(
        () => IntelHexParser.parseString(
          ':040000000102030400\n:00000001FF\n',
          isEn: true,
        ),
        throwsA(
          isA<IntelHexException>().having(
            (e) => e.message,
            'message',
            contains('Invalid Intel HEX checksum'),
          ),
        ),
      );

      final fakeOk = FakeOptibootTransport();
      addTearDown(fakeOk.dispose);
      final stages = <FlashProgress>[];
      await Stk500Flasher(fakeOk, fastTimings: true, isEn: true).flash(
        image: Uint8List.fromList(List<int>.filled(128, 0x5A)),
        profile: ArduinoFlashProfile.unoOrNanoNew,
        onProgress: stages.add,
      );
      expect(stages.last.stage, 'Arduino flashed!');

      final fakeBad = FakeOptibootTransport(corruptReadByte: true);
      addTearDown(fakeBad.dispose);
      await expectLater(
        Stk500Flasher(fakeBad, fastTimings: true, isEn: true).flash(
          image: Uint8List.fromList(List<int>.filled(128, 0x42)),
          profile: ArduinoFlashProfile.nanoOld,
          verify: true,
        ),
        throwsA(
          isA<Stk500Exception>().having(
            (e) => e.message,
            'message',
            contains('Verification failed'),
          ),
        ),
      );
    });
  });
}
