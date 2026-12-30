import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketmcu/core/models/board_type.dart';
import 'package:pocketmcu/core/transport/ble_uuids.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/ble_ota_flasher.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/esp_flasher.dart';

/// Simulador del servicio GATT OTA del ESP32 para pruebas de extremo a extremo.
class FakeEsp32BleOtaLink implements BleOtaLink {
  FakeEsp32BleOtaLink({
    this.mtu = 185,
    this.window = 4096,
    this.forceMd5Error = false,
    this.closeAfterDone = false,
    this.dropBeforeDoneAfterEnd = false,
  });

  @override
  final int mtu;
  final int window;
  final bool forceMd5Error;
  final bool closeAfterDone;
  final bool dropBeforeDoneAfterEnd;

  final _ctrlController = StreamController<Uint8List>.broadcast();
  final BytesBuilder _received = BytesBuilder();
  String? expectedMd5;
  int? expectedSize;
  int _nextAck = 0;
  bool aborted = false;
  bool closed = false;
  int maxChunkSeen = 0;

  Uint8List get receivedImage => _received.toBytes();

  @override
  Stream<Uint8List> get ctrlNotifications => _ctrlController.stream;

  void _notify(Map<String, Object> msg) {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(msg)));
    Future.microtask(() {
      if (!_ctrlController.isClosed) _ctrlController.add(bytes);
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
