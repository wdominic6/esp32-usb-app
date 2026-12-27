import 'dart:typed_data';

/// Codificación y decodificación SLIP (RFC 1055) usada por el bootloader ROM
/// del ESP32.
///
/// Cada trama empieza y termina con `0xC0`. Dentro de la carga útil:
/// - `0xC0` -> `0xDB 0xDC`
/// - `0xDB` -> `0xDB 0xDD`
class SlipCodec {
  static const int end = 0xC0;
  static const int esc = 0xDB;
  static const int escEnd = 0xDC;
  static const int escEsc = 0xDD;

  static Uint8List encode(Uint8List payload) {
    final out = BytesBuilder(copy: false);
    out.addByte(end);
    for (final b in payload) {
      if (b == end) {
        out.addByte(esc);
        out.addByte(escEnd);
      } else if (b == esc) {
        out.addByte(esc);
        out.addByte(escEsc);
      } else {
        out.addByte(b);
      }
    }
    out.addByte(end);
    return out.toBytes();
  }
}

/// Decodificador SLIP incremental para flujos de bytes fragmentados (USB).
class SlipDecoder {
  final List<int> _current = [];
  bool _inPacket = false;
  bool _escaping = false;

  /// Procesa un bloque de bytes y devuelve los paquetes completos encontrados.
  List<Uint8List> add(Uint8List chunk) {
    final packets = <Uint8List>[];
    for (final b in chunk) {
      if (b == SlipCodec.end) {
        if (_inPacket && _current.isNotEmpty) {
          packets.add(Uint8List.fromList(_current));
          _current.clear();
          _inPacket = false;
          _escaping = false;
        } else {
          // Marca el inicio de un paquete nuevo (o ignora delimitadores vacíos).
          _current.clear();
          _inPacket = true;
          _escaping = false;
        }
        continue;
      }

      if (!_inPacket) {
        // Ignora basura fuera de trama (por ejemplo el banner del ROM).
        continue;
      }

      if (_escaping) {
        _escaping = false;
        if (b == SlipCodec.escEnd) {
          _current.add(SlipCodec.end);
        } else if (b == SlipCodec.escEsc) {
          _current.add(SlipCodec.esc);
        } else {
          // Secuencia de escape inválida: descartar trama actual.
          _current.clear();
          _inPacket = false;
        }
      } else if (b == SlipCodec.esc) {
        _escaping = true;
      } else {
        _current.add(b);
      }
    }
    return packets;
  }

  void reset() {
    _current.clear();
    _inPacket = false;
    _escaping = false;
  }
}
