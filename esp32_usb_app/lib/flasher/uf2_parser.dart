import 'dart:typed_data';

class Uf2Exception implements Exception {
  Uf2Exception(this.message);
  final String message;

  @override
  String toString() => message;
}

class Uf2Info {
  const Uf2Info({
    required this.blockCount,
    required this.payloadBytes,
    required this.familyIds,
    required this.targetLabel,
    required this.isRaspberryPiPico,
  });

  final int blockCount;
  final int payloadBytes;
  final Set<int> familyIds;
  final String targetLabel;
  final bool isRaspberryPiPico;
}

/// Valida imágenes Microsoft UF2 usadas por Raspberry Pi Pico (RP2040) y
/// Raspberry Pi Pico 2 (RP2350).
class Uf2Parser {
  static const int blockSize = 512;
  static const int magicStart0 = 0x0A324655; // "UF2\n"
  static const int magicStart1 = 0x9E5D5157;
  static const int magicEnd = 0x0AB16F30;
  static const int flagFamilyIdPresent = 0x00002000;

  static const int familyRp2040 = 0xE48BFF56;
  static const int familyRp2350Absolute = 0xE48BFF57;
  static const int familyRp2350Data = 0xE48BFF58;
  static const int familyRp2350ArmS = 0xE48BFF59;
  static const int familyRp2350RiscV = 0xE48BFF5A;

  static const Map<int, String> knownFamilies = {
    familyRp2040: 'RP2040 (Pico / Pico W)',
    familyRp2350Absolute: 'RP2350 Absolute (Pico 2)',
    familyRp2350Data: 'RP2350 Data (Pico 2)',
    familyRp2350ArmS: 'RP2350 ARM (Pico 2 / 2 W)',
    familyRp2350RiscV: 'RP2350 RISC-V (Pico 2 / 2 W)',
  };

  static Uf2Info inspect(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length % blockSize != 0) {
      throw Uf2Exception(
        'No es un archivo UF2 válido (su tamaño debe ser múltiplo de 512 bytes; '
        'tiene ${bytes.length} bytes).',
      );
    }

    final totalBlocks = bytes.length ~/ blockSize;
    final families = <int>{};
    var payloadBytes = 0;

    for (var i = 0; i < totalBlocks; i++) {
      final offset = i * blockSize;
      final bd = ByteData.sublistView(bytes, offset, offset + blockSize);
      final m0 = bd.getUint32(0, Endian.little);
      final m1 = bd.getUint32(4, Endian.little);
      final flags = bd.getUint32(8, Endian.little);
      final size = bd.getUint32(16, Endian.little);
      final familyId = bd.getUint32(28, Endian.little);
      final mEnd = bd.getUint32(508, Endian.little);

      if (m0 != magicStart0 || m1 != magicStart1 || mEnd != magicEnd) {
        throw Uf2Exception(
          'Bloque UF2 #$i corrupto o el archivo no es un firmware .uf2 válido.',
        );
      }
      if (size > 476) {
        throw Uf2Exception('Bloque UF2 #$i tiene tamaño de carga inválido ($size).');
      }
      payloadBytes += size;
      if ((flags & flagFamilyIdPresent) != 0 && familyId != 0) {
        families.add(familyId);
      }
    }

    final matched = families
        .where(knownFamilies.containsKey)
        .map((id) => knownFamilies[id]!)
        .toList();

    final isPico = matched.isNotEmpty;
    final label = isPico
        ? matched.join(' + ')
        : (families.isEmpty
            ? 'UF2 genérico (sin Family ID)'
            : 'Familia desconocida (${families.map((e) => '0x${e.toRadixString(16)}').join(', ')})');

    return Uf2Info(
      blockCount: totalBlocks,
      payloadBytes: payloadBytes,
      familyIds: families,
      targetLabel: label,
      isRaspberryPiPico: isPico,
    );
  }
}
