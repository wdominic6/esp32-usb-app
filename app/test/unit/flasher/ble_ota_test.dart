import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketmcu/core/models/board_type.dart';
import 'package:pocketmcu/core/transport/ble_uuids.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/ble_ota_flasher.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/esp_flasher.dart';

/// Simulador del servicio GATT OTA del ESP32 para pruebas de extremo a extremo.
/// Fragmenta notificaciones `OTA_CTRL` en bloques de `max(mtu - 3, 20)` bytes
/// para emular `bleNotifyText` del firmware real.
class FakeEsp32BleOtaLink implements BleOtaLink {
  FakeEsp32BleOtaLink({
    this.mtu = 185,
    this.window = 4096,
    this.forceMd5Error = false,
    this.closeAfterDone = false,
    this.dropBeforeDoneAfterEnd = false,
    this.appendNewline = false,
  });

  @override
  final int mtu;
  final int window;
  final bool forceMd5Error;
  final bool closeAfterDone;
  final bool dropBeforeDoneAfterEnd;
  final bool appendNewline;

  final _ctrlController = StreamController<Uint8List>.broadcast();
  final BytesBuilder _received = BytesBuilder();
  String? expectedMd5;
  int? expectedSize;
  int _nextAck = 0;
  bool aborted = false;
  bool closed = false;
  int maxChunkSeen = 0;
  int ctrlPacketsSent = 0;

  Uint8List get receivedImage => _received.toBytes();

  @override
  Stream<Uint8List> get ctrlNotifications => _ctrlController.stream;

  void _notify(Map<String, Object> msg) {
    final text = '${jsonEncode(msg)}${appendNewline ? '\n' : ''}';
    final bytes = Uint8List.fromList(utf8.encode(text));
    final chunkSize = max(mtu - 3, 20);
    Future.microtask(() {
      for (var offset = 0; offset < bytes.length; offset += chunkSize) {
        if (_ctrlController.isClosed) break;
        final end = min(offset + chunkSize, bytes.length);
        ctrlPacketsSent++;
        _ctrlController.add(Uint8List.sublistView(bytes, offset, end));
      }
    });
  }

  @override
  Future<void> writeCtrl(Uint8List data) async {
    final doc = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
    switch (doc['ota']) {
      case 'begin':
        expectedSize = (doc['size'] as num).toInt();
        expectedMd5 = doc['md5'] as String?;
        _received.clear();
        _nextAck = window;
        _notify({'ota': 'ready', 'window': window});
      case 'end':
        if (dropBeforeDoneAfterEnd) {
          Future.microtask(close);
          return;
        }
        final actualMd5 =
            md5.convert(_received.toBytes()).toString().toLowerCase();
        if (forceMd5Error || actualMd5 != expectedMd5) {
          _notify({'ota': 'err', 'msg': 'md5_mismatch'});
        } else {
          _notify({'ota': 'done'});
          if (closeAfterDone) {
            Future.microtask(close);
          }
        }
      case 'abort':
        aborted = true;
        _notify({'ota': 'aborted'});
    }
  }

  @override
  Future<void> writeData(Uint8List data) async {
    if (data.length > maxChunkSeen) maxChunkSeen = data.length;
    _received.add(data);
    final total = _received.length;
    if (total >= _nextAck || (expectedSize != null && total == expectedSize)) {
      while (_nextAck <= total) {
        _nextAck += window;
      }
      _notify({'ota': 'ack', 'written': total});
    }
  }

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _ctrlController.close();
  }
}

void main() {
  group('BleUuids & inferBoardFromBle', () {
    test('normalizes and matches short and 128-bit UUIDs case-insensitively', () {
      expect(BleUuids.matches('FFE0', BleUuids.hm10Service), isTrue);
      expect(BleUuids.matches('0xffe1', BleUuids.hm10Char), isTrue);
      expect(
        BleUuids.matches(
          '6E400001-B5A3-F393-E0A9-E50E24DCCA9E',
          BleUuids.nusService,
        ),
        isTrue,
      );
      expect(BleUuids.matches('ffe0', BleUuids.nusService), isFalse);
    });

    test('infers ESP32, Pico, and Arduino correctly', () {
      expect(
        inferBoardFromBle(
          name: 'CustomNode',
          hasOtaService: true,
          profile: BleUartProfile.nus,
        ),
        BoardType.esp32,
      );
      expect(
        inferBoardFromBle(
          name: 'PicoW-USB-BLE',
          hasOtaService: false,
          profile: BleUartProfile.nus,
        ),
        BoardType.pico,
      );
      expect(
        inferBoardFromBle(
          name: 'JDY-23',
          hasOtaService: false,
          profile: BleUartProfile.hm10,
        ),
        BoardType.arduino,
      );
    });
  });

  group('OtaCtrlJsonDecoder', () {
    test('reassembles JSON without newline split across 20-byte MTU=23 chunks', () {
      final decoder = OtaCtrlJsonDecoder();
      final bytes = utf8.encode('{"ota":"ready","window":4096}');
      expect(bytes.length, greaterThan(20));

      final first = decoder.add(Uint8List.fromList(bytes.sublist(0, 20)));
      expect(first, isEmpty);

      final second = decoder.add(Uint8List.fromList(bytes.sublist(20)));
      expect(second.length, 1);
      expect(second.first, {'ota': 'ready', 'window': 4096});
    });

    test('parses back-to-back JSON objects and newline-delimited messages', () {
      final decoder = OtaCtrlJsonDecoder();
      final raw = utf8.encode(
        '  \n{"ota":"ack","written":64}{"ota":"done"}\n',
      );
      final parsed = decoder.add(Uint8List.fromList(raw));
      expect(parsed, [
        {'ota': 'ack', 'written': 64},
        {'ota': 'done'},
      ]);
    });

    test('handles multibyte UTF-8 characters split across packet boundaries', () {
      final decoder = OtaCtrlJsonDecoder();
      final full = utf8.encode('{"ota":"err","msg":"falló ñ {}"}');
      // Split right inside the 2-byte sequence for 'ó' (0xC3 0xB3).
      final splitAt = full.indexOf(0xC3) + 1;
      expect(splitAt, greaterThan(0));

      final part1 = decoder.add(Uint8List.fromList(full.sublist(0, splitAt)));
      expect(part1, isEmpty);

      final part2 = decoder.add(Uint8List.fromList(full.sublist(splitAt)));
      expect(part2.length, 1);
      expect(part2.first['msg'], 'falló ñ {}');
    });
  });

  group('BleOtaFlasher (end-to-end against simulated ESP32 OTA)', () {
    test('flashes multi-window image honoring MTU and windowed ACK pacing',
        () async {
      final fake = FakeEsp32BleOtaLink(mtu: 185, window: 4096);
      final image = Uint8List.fromList(
        List<int>.generate(10500, (i) => (i * 53 + (i >> 2)) & 0xFF),
      );
      final progress = <FlashProgress>[];

      await BleOtaFlasher(fake).flash(image: image, onProgress: progress.add);

      expect(fake.receivedImage, image);
      expect(fake.maxChunkSeen, lessThanOrEqualTo(185 - 3));
      expect(fake.maxChunkSeen, lessThanOrEqualTo(240));
      expect(fake.expectedSize, image.length);
      expect(fake.aborted, isFalse);
      expect(fake.closed, isTrue);
      expect(progress.last.fraction, 1.0);
    });

    test('flashes multi-window image at MTU=23 with fragmented OTA_CTRL JSON',
        () async {
      final fake = FakeEsp32BleOtaLink(
        mtu: 23,
        window: 64,
        appendNewline: false,
      );
      final image = Uint8List.fromList(
        List<int>.generate(200, (i) => (i * 29 + 7) & 0xFF),
      );
      final progress = <FlashProgress>[];

      await BleOtaFlasher(fake, isEn: true).flash(
        image: image,
        onProgress: progress.add,
      );

      expect(fake.maxChunkSeen, 20);
      // ready (27B -> 2 pkts), 3 ACKs at 80/140/200 B (6 pkts), done (14B -> 1 pkt) = 9 pkts
      expect(fake.ctrlPacketsSent, greaterThanOrEqualTo(9));
      expect(fake.receivedImage, image);
      expect(progress.last.fraction, 1.0);
      expect(progress.last.stage, 'OTA completed!');
    });

    test('handles error notification and sends abort on MD5 mismatch', () async {
      final fake = FakeEsp32BleOtaLink(mtu: 247, window: 4096, forceMd5Error: true);
      final image = Uint8List.fromList(List<int>.filled(512, 0xAB));

      await expectLater(
        BleOtaFlasher(fake).flash(image: image),
        throwsA(
          isA<BleOtaException>().having(
            (e) => e.message,
            'message',
            contains('md5_mismatch'),
          ),
        ),
      );
      expect(fake.aborted, isTrue);
    });

    test('emits English errors when isEn is true', () async {
      final fake = FakeEsp32BleOtaLink(mtu: 23, window: 64, forceMd5Error: true);
      final image = Uint8List.fromList(List<int>.filled(128, 0xEF));

      await expectLater(
        BleOtaFlasher(fake, isEn: true).flash(image: image),
        throwsA(
          isA<BleOtaException>().having(
            (e) => e.message,
            'message',
            contains('OTA verification failed'),
          ),
        ),
      );
    });

    test('completes gracefully if ESP32 drops BLE immediately to reboot after end',
        () async {
      final fake = FakeEsp32BleOtaLink(
        mtu: 23,
        window: 4096,
        dropBeforeDoneAfterEnd: true,
      );
      final image = Uint8List.fromList(List<int>.filled(300, 0x3C));
      final progress = <FlashProgress>[];

      await BleOtaFlasher(fake).flash(image: image, onProgress: progress.add);
      expect(fake.maxChunkSeen, 20);
      expect(fake.receivedImage, image);
      expect(progress.last.fraction, 1.0);
    });
  });
}
