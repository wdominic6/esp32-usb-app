import 'dart:convert';
import 'dart:typed_data';

class IntelHexException implements Exception {
  IntelHexException(this.message);
  final String message;

  @override
  String toString() => message;
}

class IntelHexImage {
  const IntelHexImage({
    required this.bytes,
    required this.startAddress,
    required this.dataBytesCount,
  });

  /// Bytes continuos desde [startAddress], rellenando huecos con `0xFF`.
  final Uint8List bytes;
  final int startAddress;

  /// Cantidad real de bytes de datos presentes en el `.hex`.
  final int dataBytesCount;
}

/// Parser de archivos Intel HEX (`.hex`) generados por Arduino IDE / PlatformIO.
class IntelHexParser {
  static IntelHexImage parseBytes(Uint8List raw, {bool isEn = false}) {
    final text = utf8.decode(raw, allowMalformed: false);
    return parseString(text, isEn: isEn);
  }

  static IntelHexImage parseString(String text, {bool isEn = false}) {
    String t(String es, String en) => isEn ? en : es;

    final lines = const LineSplitter().convert(text);
    var upperAddress = 0;
    var seenEof = false;
    final segments = <int, Uint8List>{};
    var minAddr = -1;
    var maxEnd = 0;
    var dataBytesCount = 0;

    for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
      final line = lines[lineIndex].trim();
      if (line.isEmpty) continue;
      if (!line.startsWith(':')) {
        throw IntelHexException(
          t(
            'Línea ${lineIndex + 1} inválida: un archivo .hex debe empezar con ":".',
            'Invalid line ${lineIndex + 1}: a .hex file must start with ":".',
          ),
        );
      }

      final hex = line.substring(1);
      if (hex.length < 10 || hex.length.isOdd) {
        throw IntelHexException(
          t(
            'Línea ${lineIndex + 1} truncada o con longitud impar.',
            'Line ${lineIndex + 1} is truncated or has odd length.',
          ),
        );
      }

      final record = Uint8List(hex.length ~/ 2);
      var sum = 0;
      for (var i = 0; i < record.length; i++) {
        final v = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
        if (v == null) {
          throw IntelHexException(
            t(
              'Línea ${lineIndex + 1} contiene caracteres hexadecimales inválidos.',
              'Line ${lineIndex + 1} contains invalid hex characters.',
            ),
          );
        }
        record[i] = v;
        sum += v;
      }

      if ((sum & 0xFF) != 0) {
        throw IntelHexException(
          t(
            'Checksum Intel HEX inválido en línea ${lineIndex + 1}.',
            'Invalid Intel HEX checksum at line ${lineIndex + 1}.',
          ),
        );
      }

      final byteCount = record[0];
      if (record.length != byteCount + 5) {
        throw IntelHexException(
          t(
            'Longitud declarada ($byteCount) no coincide en línea ${lineIndex + 1}.',
            'Declared length ($byteCount) mismatch at line ${lineIndex + 1}.',
          ),
        );
      }

      final addr16 = (record[1] << 8) | record[2];
      final recordType = record[3];
      final data = Uint8List.sublistView(record, 4, 4 + byteCount);

      switch (recordType) {
        case 0x00: // Data
          if (byteCount == 0) break;
          final absAddr = upperAddress + addr16;
          segments[absAddr] = Uint8List.fromList(data);
          dataBytesCount += byteCount;
          if (minAddr == -1 || absAddr < minAddr) minAddr = absAddr;
          if (absAddr + byteCount > maxEnd) maxEnd = absAddr + byteCount;
        case 0x01: // EOF
          seenEof = true;
        case 0x02: // Extended Segment Address
          if (byteCount != 2) {
            throw IntelHexException(
              t(
                'Registro tipo 02 inválido en línea ${lineIndex + 1}.',
                'Invalid record type 02 at line ${lineIndex + 1}.',
              ),
            );
          }
          upperAddress = ((data[0] << 8) | data[1]) << 4;
        case 0x04: // Extended Linear Address
          if (byteCount != 2) {
            throw IntelHexException(
              t(
                'Registro tipo 04 inválido en línea ${lineIndex + 1}.',
                'Invalid record type 04 at line ${lineIndex + 1}.',
              ),
            );
          }
          upperAddress = ((data[0] << 8) | data[1]) << 16;
        case 0x03: // Start Segment Address (ignorable)
        case 0x05: // Start Linear Address (ignorable)
          break;
        default:
          throw IntelHexException(
            t(
              'Tipo de registro Intel HEX no soportado (0x${recordType.toRadixString(16)}) en línea ${lineIndex + 1}.',
              'Unsupported Intel HEX record type (0x${recordType.toRadixString(16)}) at line ${lineIndex + 1}.',
            ),
          );
      }

      if (seenEof) break;
    }

    if (!seenEof) {
      throw IntelHexException(
        t(
          'El archivo .hex está incompleto (falta registro EOF :00000001FF).',
          'The .hex file is incomplete (missing EOF record :00000001FF).',
        ),
      );
    }
    if (segments.isEmpty || minAddr < 0) {
      throw IntelHexException(
        t(
          'El archivo .hex no contiene datos de programa.',
          'The .hex file contains no program data.',
        ),
      );
    }

    // Para AVR normalmente comienza en 0x0000; si empieza arriba, rellenar desde 0x0
    // si es un pequeño offset, o respetar startAddress.
    final start = minAddr == 0 ? 0 : minAddr;
    final out = Uint8List(maxEnd - start)..fillRange(0, maxEnd - start, 0xFF);
    segments.forEach((addr, chunk) {
      out.setRange(addr - start, addr - start + chunk.length, chunk);
    });

    return IntelHexImage(
      bytes: out,
      startAddress: start,
      dataBytesCount: dataBytesCount,
    );
  }
}
