import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketmcu/core/models/protocol.dart';
import 'package:pocketmcu/features/charts/state/charts_controller.dart';
import 'package:pocketmcu/features/control/state/device_control_controller.dart';
import 'package:pocketmcu/features/flasher/protocols/arduino/stk500_flasher.dart';
import 'package:pocketmcu/features/flasher/protocols/esp32/esp_flasher.dart';
import 'package:pocketmcu/features/flasher/state/flasher_controller.dart';
import 'package:pocketmcu/features/terminal/state/terminal_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TerminalController', () {
    test('appends entries, enforces maxEntries, clears, and formats HEX', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(terminalProvider.notifier);
      for (var i = 0; i < TerminalController.maxEntries + 15; i++) {
        notifier.append(LogDirection.rx, 'line $i');
      }

      final entries = container.read(terminalProvider);
      expect(entries.length, TerminalController.maxEntries);
      expect(entries.first.text, 'line 15');
      expect(entries.last.text, 'line ${TerminalController.maxEntries + 14}');

      expect(toHexView('AB'), '41 42');

      notifier.clear();
      expect(container.read(terminalProvider), isEmpty);
    });

    test('formatTerminalLog formats entries in text and HEX mode', () {
      final t = DateTime(2026, 12, 30, 9, 5, 3);
      final entries = [
        TerminalEntry(time: t, direction: LogDirection.tx, text: 'AB'),
        TerminalEntry(time: t, direction: LogDirection.rx, text: 'ok'),
        TerminalEntry(time: t, direction: LogDirection.sys, text: 'SYNC OK'),
        TerminalEntry(time: t, direction: LogDirection.err, text: 'E!'),
      ];

      expect(
        formatTerminalLog(entries),
        '[09:05:03] [TX] AB\n'
        '[09:05:03] [RX] ok\n'
        '[09:05:03] [SYS] SYNC OK\n'
        '[09:05:03] [ERR] E!',
      );
      expect(
        formatTerminalLog(entries, hexMode: true),
        '[09:05:03] [TX] 41 42\n'
        '[09:05:03] [RX] 6f 6b\n'
        '[09:05:03] [SYS] SYNC OK\n'
        '[09:05:03] [ERR] 45 21',
      );
    });
  });

  group('ChartsController', () {
    test('tracks multiple series, enforces maxPoints, and clears', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(chartsProvider.notifier);
      for (var i = 0; i < ChartsController.maxPoints + 5; i++) {
        notifier.addSample(
          DataSample(i * 100, {'temp': 20.0 + i, 'adc': i.toDouble()}, '{}'),
        );
      }

      final state = container.read(chartsProvider);
      expect(state.sampleCounter, ChartsController.maxPoints + 5);
      expect(state.series.keys, containsAll(['temp', 'adc']));
      expect(state.series['temp']!.length, ChartsController.maxPoints);
      expect(state.series['temp']!.first.y, 25.0);
      expect(state.series['adc']!.last.x, (ChartsController.maxPoints + 5).toDouble());

      notifier.clear();
      final cleared = container.read(chartsProvider);
      expect(cleared.series, isEmpty);
      expect(cleared.sampleCounter, 0);
    });

    test('ChartsState.toCsv exports visible series including sparse rows', () {
      expect(const ChartsState().toCsv(), isEmpty);

      const state = ChartsState(
        series: {
          'temp': [ChartPoint(1, 24.5), ChartPoint(3, 25.0)],
          'adc': [ChartPoint(1, 1800), ChartPoint(2, 1810)],
          'hum': [ChartPoint(1, 55.0)],
        },
        sampleCounter: 3,
      );

      expect(
        state.toCsv(hidden: {'hum'}),
        'sample,temp,adc\n'
        '1,24.5,1800.0\n'
        '2,,1810.0\n'
        '3,25.0,',
      );
      expect(state.toCsv(hidden: {'temp', 'adc', 'hum'}), isEmpty);
    });
  });

  group('DeviceControlController', () {
    test('handles Hello, Ack, and DeviceError messages', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(deviceControlProvider.notifier);
      notifier.handleHello(
        const Hello('1.3.0', 'ESP32-D0WD-V3', 3, '{}', board: 'esp32'),
      );

      final afterHello = container.read(deviceControlProvider);
      expect(afterHello.firmwareVersion, '1.3.0');
      expect(afterHello.chipName, 'ESP32-D0WD-V3');
      expect(afterHello.relays.length, 3);
      expect(afterHello.lastAck, contains('ESP32-D0WD-V3'));

      notifier.handleAck(const Ack('led', true, '{}'));
      expect(container.read(deviceControlProvider).lastAck, contains('led'));

      notifier.handleDeviceError(const DeviceError('bad cmd', '{}'));
      expect(container.read(deviceControlProvider).lastAck, 'Error: bad cmd');
    });
  });

  group('FlasherController', () {
    test('updates ESP32/Arduino flash settings and detects merged binaries', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(flasherProvider.notifier);
      notifier.setEspMethod(EspFlashMethod.bleOta);
      notifier.setEspMode(FlashMode.fullImage);
      notifier.setEspBaud(921600);
      notifier.setVerifyMd5(false);
      notifier.setArduinoProfile(ArduinoFlashProfile.nanoOld);
      notifier.setVerifyArduino(false);

      final state = container.read(flasherProvider);
      expect(state.espMethod, EspFlashMethod.bleOta);
      expect(state.espMode, FlashMode.fullImage);
      expect(state.espBaud, 921600);
      expect(state.verifyMd5, isFalse);
      expect(state.arduinoProfile, ArduinoFlashProfile.nanoOld);
      expect(state.verifyArduino, isFalse);

      expect(
        state.copyWith(binFileName: 'firmware_merged.bin').isMergedBin,
        isTrue,
      );
      expect(state.copyWith(binFileName: 'firmware.bin').isMergedBin, isFalse);
    });
  });
}
