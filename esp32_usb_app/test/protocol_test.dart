import 'dart:convert';
import 'dart:typed_data';

import 'package:esp32_usb_app/services/protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DeviceMessage.parse', () {
    test('parses DataSample with numeric and stringified numbers', () {
      const line = '{"type":"data","t":1234,"temp":24.65,"hum":"55.2","adc":1873}';
      final msg = DeviceMessage.parse(line);
      expect(msg, isA<DataSample>());
      final sample = msg as DataSample;
      expect(sample.timeMs, 1234);
      expect(sample.values['temp'], closeTo(24.65, 1e-6));
      expect(sample.values['hum'], closeTo(55.2, 1e-6));
      expect(sample.values['adc'], 1873.0);
      expect(sample.values.containsKey('type'), isFalse);
      expect(sample.values.containsKey('t'), isFalse);
    });

    test('parses Ack, DeviceError, Hello, and falls back to LogLine', () {
      final ack = DeviceMessage.parse('{"type":"ack","cmd":"led","ok":true}');
      expect(ack, isA<Ack>());
      expect((ack as Ack).cmd, 'led');
      expect(ack.ok, isTrue);

      final err = DeviceMessage.parse('{"type":"error","msg":"bad_cmd"}');
      expect(err, isA<DeviceError>());
      expect((err as DeviceError).message, 'bad_cmd');

      final hello = DeviceMessage.parse(
        '{"type":"hello","fw":"1.1.0","chip":"RP2040","board":"pico","relays":2}',
      );
      expect(hello, isA<Hello>());
      expect((hello as Hello).firmware, '1.1.0');
      expect(hello.board, 'pico');
      expect(hello.relayCount, 2);

      final log = DeviceMessage.parse('ESP32 listo (texto plano)');
      expect(log, isA<LogLine>());
      expect(log.raw, 'ESP32 listo (texto plano)');
    });
  });

  group('Commands', () {
    test('builds newline-terminated JSON commands', () {
      expect(Commands.ping(), '{"cmd":"ping"}\n');
      expect(Commands.led(true), '{"cmd":"led","value":1}\n');
      expect(Commands.led(false), '{"cmd":"led","value":0}\n');
      expect(Commands.relay(2, true), '{"cmd":"relay","ch":2,"value":1}\n');
      expect(Commands.rate(500), '{"cmd":"rate","ms":500}\n');
      expect(Commands.stream(false), '{"cmd":"stream","value":0}\n');
      expect(Commands.reset(), '{"cmd":"reset"}\n');
      expect(Commands.bootsel(), '{"cmd":"bootsel"}\n');
    });
  });

  group('LineSplitter', () {
    test('reassembles fragmented CRLF chunks and tolerates malformed UTF-8', () {
      final splitter = LineSplitter();
      final lines = <String>[];
      lines.addAll(splitter.add(Uint8List.fromList(utf8.encode('hola '))));
      lines.addAll(splitter.add(Uint8List.fromList(utf8.encode('mundo\r\n{"a":1}\n'))));
      // Invalid UTF-8 bytes like ROM boot garbage at 74880 baud.
      lines.addAll(splitter.add(Uint8List.fromList([0xFF, 0xFE, 0x0A])));
      expect(lines.length, 3);
      expect(lines[0], 'hola mundo');
      expect(lines[1], '{"a":1}');
      expect(lines[2], isNotEmpty);
    });
  });
}
