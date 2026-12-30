import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketmcu/features/flasher/protocols/pico/uf2_parser.dart';

Uint8List _makeUf2Block({
  required int blockNo,
  required int totalBlocks,
  required int familyId,
  int payloadSize = 256,
}) {
  final block = Uint8List(512);
  final bd = ByteData.sublistView(block);
  bd.setUint32(0, Uf2Parser.magicStart0, Endian.little);
  bd.setUint32(4, Uf2Parser.magicStart1, Endian.little);
  bd.setUint32(8, Uf2Parser.flagFamilyIdPresent, Endian.little);
  bd.setUint32(12, 0x10000000 + blockNo * payloadSize, Endian.little);
  bd.setUint32(16, payloadSize, Endian.little);
  bd.setUint32(20, blockNo, Endian.little);
  bd.setUint32(24, totalBlocks, Endian.little);
  bd.setUint32(28, familyId, Endian.little);
  bd.setUint32(508, Uf2Parser.magicEnd, Endian.little);
  return block;
}

void main() {
  group('Uf2Parser', () {
    test('inspects valid RP2040 UF2 image', () {
      final bytes = Uint8List.fromList([
        ..._makeUf2Block(blockNo: 0, totalBlocks: 2, familyId: Uf2Parser.familyRp2040),
        ..._makeUf2Block(blockNo: 1, totalBlocks: 2, familyId: Uf2Parser.familyRp2040),
      ]);
      final info = Uf2Parser.inspect(bytes);
      expect(info.blockCount, 2);
      expect(info.payloadBytes, 512);
      expect(info.isRaspberryPiPico, isTrue);
      expect(info.targetLabel, contains('RP2040'));
    });

    test('inspects valid RP2350 (Pico 2) UF2 image', () {
      final bytes = _makeUf2Block(
        blockNo: 0,
        totalBlocks: 1,
        familyId: Uf2Parser.familyRp2350ArmS,
      );
      final info = Uf2Parser.inspect(bytes);
      expect(info.blockCount, 1);
      expect(info.isRaspberryPiPico, isTrue);
      expect(info.targetLabel, contains('RP2350'));
    });

    test('rejects non-512-aligned files and bad magic numbers', () {
      expect(
        () => Uf2Parser.inspect(Uint8List(100)),
        throwsA(isA<Uf2Exception>()),
      );
      final bad = Uint8List(512);
      expect(
        () => Uf2Parser.inspect(bad),
        throwsA(isA<Uf2Exception>()),
      );
    });

    test('localizes unknown family labels and errors with isEn', () {
      expect(
        () => Uf2Parser.inspect(Uint8List(100), isEn: true),
        throwsA(
          isA<Uf2Exception>().having(
            (e) => e.message,
            'message',
            contains('Not a valid UF2 file'),
          ),
        ),
      );

      final unknown = _makeUf2Block(
        blockNo: 0,
        totalBlocks: 1,
        familyId: 0x12345678,
      );
      final info = Uf2Parser.inspect(unknown, isEn: true);
      expect(info.isRaspberryPiPico, isFalse);
      expect(
        info.localizedTargetLabel(isEn: true),
        'Unknown family (0x12345678)',
      );
      expect(
        info.localizedTargetLabel(isEn: false),
        'Familia desconocida (0x12345678)',
      );
    });
  });
}
