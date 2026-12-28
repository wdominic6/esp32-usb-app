import 'dart:convert';
import 'dart:typed_data';

/// Mensajes que el ESP32 envía a la app (una línea JSON por mensaje).
sealed class DeviceMessage {
  const DeviceMessage(this.raw);

  /// Línea original tal como llegó (para la Terminal).
  final String raw;

  /// Convierte una línea recibida en el mensaje correspondiente.
  /// Todo lo que no sea JSON con un campo `type` conocido es [LogLine].
  static DeviceMessage parse(String line) {
    final trimmed = line.trim();
    if (trimmed.startsWith('{') && trimmed.endsWith('}')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          switch (decoded['type']) {
            case 'data':
              return DataSample.fromJson(decoded, line);
            case 'ack':
              return Ack(
                decoded['cmd']?.toString() ?? '',
                decoded['ok'] == true,
                line,
              );
            case 'error':
              return DeviceError(decoded['msg']?.toString() ?? '?', line);
            case 'hello':
              return Hello(
                decoded['fw']?.toString() ?? '?',
                decoded['chip']?.toString() ?? '?',
                (decoded['relays'] as num?)?.toInt() ?? 0,
                line,
                board: decoded['board']?.toString(),
              );
          }
        }
      } on FormatException {
        // No era JSON válido: se trata como log de texto.
      }
    }
    return LogLine(line);
  }
}

class DataSample extends DeviceMessage {
  const DataSample(this.timeMs, this.values, String raw) : super(raw);

  /// Marca de tiempo del dispositivo (`millis()`), si viene en el mensaje.
  final int? timeMs;

  /// Todas las variables numéricas del mensaje excepto `type` y `t`.
  final Map<String, double> values;

  factory DataSample.fromJson(Map<String, dynamic> json, String raw) {
    final values = <String, double>{};
    json.forEach((key, value) {
      if (key == 'type' || key == 't') return;
      if (value is num) values[key] = value.toDouble();
      if (value is String) {
        final parsed = double.tryParse(value);
        if (parsed != null) values[key] = parsed;
      }
    });
    return DataSample((json['t'] as num?)?.toInt(), values, raw);
  }
}

class Ack extends DeviceMessage {
  const Ack(this.cmd, this.ok, String raw) : super(raw);
  final String cmd;
  final bool ok;
}

class DeviceError extends DeviceMessage {
  const DeviceError(this.message, String raw) : super(raw);
  final String message;
}

class Hello extends DeviceMessage {
  const Hello(
    this.firmware,
    this.chip,
    this.relayCount,
    String raw, {
    this.board,
  }) : super(raw);
  final String firmware;
  final String chip;
  final int relayCount;
  final String? board;
}

class LogLine extends DeviceMessage {
  const LogLine(super.raw);
}

/// Comandos que la app envía al dispositivo (ESP32 o Raspberry Pi Pico).
class Commands {
  static String _line(Map<String, Object> json) => '${jsonEncode(json)}\n';

  static String ping() => _line({'cmd': 'ping'});
  static String hello() => _line({'cmd': 'hello'});
  static String led(bool on) => _line({'cmd': 'led', 'value': on ? 1 : 0});
  static String relay(int channel, bool on) =>
      _line({'cmd': 'relay', 'ch': channel, 'value': on ? 1 : 0});
  static String rate(int ms) => _line({'cmd': 'rate', 'ms': ms});
  static String stream(bool on) =>
      _line({'cmd': 'stream', 'value': on ? 1 : 0});
  static String reset() => _line({'cmd': 'reset'});
  static String bootsel() => _line({'cmd': 'bootsel'});
}

/// Divide un flujo de bytes en líneas de texto (separadas por `\n`).
///
/// Tolera `\r\n`, fragmentos parciales entre lecturas USB y bytes que no son
/// UTF-8 válido (por ejemplo la basura que imprime el ROM al arrancar a 74880).
class LineSplitter {
  LineSplitter({this.maxLineLength = 4096});

  final int maxLineLength;
  final List<int> _buffer = [];

  List<String> add(Uint8List chunk) {
    final lines = <String>[];
    for (final byte in chunk) {
      if (byte == 0x0A) {
        lines.add(_flush());
      } else if (byte != 0x0D) {
        _buffer.add(byte);
        if (_buffer.length >= maxLineLength) lines.add(_flush());
      }
    }
    return lines;
  }

  String _flush() {
    final line = utf8.decode(_buffer, allowMalformed: true);
    _buffer.clear();
    return line;
  }

  void reset() => _buffer.clear();
}
