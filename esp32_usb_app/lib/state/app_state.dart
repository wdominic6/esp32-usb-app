import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:usb_serial/usb_serial.dart';

import '../flasher/esp_flasher.dart';
import '../flasher/esp_rom_loader.dart';
import '../flasher/pico_uf2_flasher.dart';
import '../flasher/stk500_flasher.dart';
import '../flasher/uf2_parser.dart';
import '../services/protocol.dart';
import '../services/serial_service.dart';

enum ConnectionStatus { disconnected, connecting, connected, flashing }

enum LogDirection { rx, tx, sys, err }

class TerminalEntry {
  const TerminalEntry({
    required this.time,
    required this.direction,
    required this.text,
  });

  final DateTime time;
  final LogDirection direction;
  final String text;
}

class ChartPoint {
  const ChartPoint(this.x, this.y);
  final double x;
  final double y;
}

class AppState {
  const AppState({
    this.status = ConnectionStatus.disconnected,
    this.board = BoardType.esp32,
    this.devices = const [],
    this.connectedDevice,
    this.bootselDevice,
    this.baudRate = SerialService.defaultBaud,
    this.statusMessage,
    this.firmwareVersion,
    this.chipName,
    this.ledOn = false,
    this.relays = const [false, false],
    this.streaming = true,
    this.rateMs = 200,
    this.lastAck,
    this.terminal = const [],
    this.series = const {},
    this.sampleCounter = 0,
    this.flashProgress = 0.0,
    this.flashStage = 'Listo para flashear',
    this.flashLogs = const [],
    this.flashError,
  });

  final ConnectionStatus status;
  final BoardType board;
  final List<UsbDevice> devices;
  final UsbDevice? connectedDevice;
  final PicoBootselDevice? bootselDevice;
  final int baudRate;
  final String? statusMessage;
  final String? firmwareVersion;
  final String? chipName;

  final bool ledOn;
  final List<bool> relays;
  final bool streaming;
  final int rateMs;
  final String? lastAck;

  final List<TerminalEntry> terminal;
  final Map<String, List<ChartPoint>> series;
  final int sampleCounter;

  final double flashProgress;
  final String flashStage;
  final List<String> flashLogs;
  final String? flashError;

  bool get isConnected =>
      status == ConnectionStatus.connected ||
      status == ConnectionStatus.flashing;
  bool get isFlashing => status == ConnectionStatus.flashing;

  AppState copyWith({
    ConnectionStatus? status,
    BoardType? board,
    List<UsbDevice>? devices,
    UsbDevice? connectedDevice,
    bool clearConnectedDevice = false,
    PicoBootselDevice? bootselDevice,
    bool clearBootselDevice = false,
    int? baudRate,
    String? statusMessage,
    bool clearStatusMessage = false,
    String? firmwareVersion,
    String? chipName,
    bool? ledOn,
    List<bool>? relays,
    bool? streaming,
    int? rateMs,
    String? lastAck,
    List<TerminalEntry>? terminal,
    Map<String, List<ChartPoint>>? series,
    int? sampleCounter,
    double? flashProgress,
    String? flashStage,
    List<String>? flashLogs,
    String? flashError,
    bool clearFlashError = false,
  }) {
    return AppState(
      status: status ?? this.status,
      board: board ?? this.board,
      devices: devices ?? this.devices,
      connectedDevice: clearConnectedDevice
          ? null
          : (connectedDevice ?? this.connectedDevice),
      bootselDevice: clearBootselDevice
          ? null
          : (bootselDevice ?? this.bootselDevice),
      baudRate: baudRate ?? this.baudRate,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      chipName: chipName ?? this.chipName,
      ledOn: ledOn ?? this.ledOn,
      relays: relays ?? this.relays,
      streaming: streaming ?? this.streaming,
      rateMs: rateMs ?? this.rateMs,
      lastAck: lastAck ?? this.lastAck,
      terminal: terminal ?? this.terminal,
      series: series ?? this.series,
      sampleCounter: sampleCounter ?? this.sampleCounter,
      flashProgress: flashProgress ?? this.flashProgress,
      flashStage: flashStage ?? this.flashStage,
      flashLogs: flashLogs ?? this.flashLogs,
      flashError:
          clearFlashError ? null : (flashError ?? this.flashError),
    );
  }
}

final serialServiceProvider = Provider<SerialService>((ref) {
  final service = SerialService();
  ref.onDispose(() => service.dispose());
  return service;
});

final appStateProvider =
    NotifierProvider<AppController, AppState>(AppController.new);

class AppController extends Notifier<AppState> {
  static const int _maxTerminalEntries = 500;
  static const int _maxChartPoints = 300;

  StreamSubscription<String>? _lineSub;
  StreamSubscription<void>? _detachSub;
  StreamSubscription<UsbDevice?>? _attachSub;

  SerialService get _serial => ref.read(serialServiceProvider);

  @override
  AppState build() {
    _lineSub?.cancel();
    _detachSub?.cancel();
    _attachSub?.cancel();

    _lineSub = _serial.lines.listen(_onLine);
    _detachSub = _serial.detached.listen((_) {
      _appendLog(LogDirection.err, 'Cable USB desconectado.');
      state = state.copyWith(
        status: ConnectionStatus.disconnected,
        clearConnectedDevice: true,
        statusMessage: '${state.board.label} desconectado',
      );
      refreshDevices();
    });
    _attachSub = _serial.attached.listen((_) {
      refreshDevices();
    });

    ref.onDispose(() {
      _lineSub?.cancel();
      _detachSub?.cancel();
      _attachSub?.cancel();
    });

    Future.microtask(refreshDevices);
    return const AppState();
  }

  void selectBoard(BoardType board) {
    state = state.copyWith(board: board);
  }

  Future<void> refreshDevices() async {
    try {
      final list = await _serial.listDevices();
      final bootsel = await PicoUf2Flasher.detectBootselDevice();
      state = state.copyWith(
        devices: list,
        bootselDevice: bootsel,
        clearBootselDevice: bootsel == null,
        board: bootsel != null && !state.isConnected ? BoardType.pico : null,
      );
    } catch (e) {
      state = state.copyWith(statusMessage: 'Error listando USB: $e');
    }
  }

  Future<void> connect(
    UsbDevice device, {
    int? baud,
    BoardType? boardOverride,
  }) async {
    final targetBaud = baud ?? state.baudRate;
    final detectedBoard = boardOverride ?? detectBoardType(device);
    state = state.copyWith(
      status: ConnectionStatus.connecting,
      board: detectedBoard,
      baudRate: targetBaud,
      statusMessage: 'Conectando a ${describeDevice(device)}…',
    );
    try {
      await _serial.connect(
        device,
        baud: targetBaud,
        boardOverride: detectedBoard,
      );
      state = state.copyWith(
        status: ConnectionStatus.connected,
        board: detectedBoard,
        connectedDevice: device,
        statusMessage: 'Conectado a ${describeDevice(device)}',
      );
      _appendLog(
        LogDirection.sys,
        'Conectado a ${describeDevice(device)} (${detectedBoard.label}) @ $targetBaud baud.',
      );
      try {
        await _serial.send(Commands.hello());
      } catch (_) {}
      // En Arduino Uno/Nano, abrir el puerto puede reiniciar Optiboot (~1.5 s).
      if (detectedBoard == BoardType.arduino) {
        Future<void>.delayed(const Duration(milliseconds: 1800), () async {
          if (_serial.isConnected && !state.isFlashing) {
            try {
              await _serial.send(Commands.hello());
            } catch (_) {}
          }
        });
      }
    } catch (e) {
      state = state.copyWith(
        status: ConnectionStatus.disconnected,
        clearConnectedDevice: true,
        statusMessage: '$e',
      );
      _appendLog(LogDirection.err, '$e');
    }
  }

  Future<void> disconnect() async {
    await _serial.disconnect();
    state = state.copyWith(
      status: ConnectionStatus.disconnected,
      clearConnectedDevice: true,
      statusMessage: 'Desconectado',
    );
    _appendLog(LogDirection.sys, 'Desconectado.');
  }

  Future<void> setBaudRate(int baud) async {
    state = state.copyWith(baudRate: baud);
    if (_serial.isConnected && !state.isFlashing) {
      await _serial.setBaud(baud);
      _appendLog(LogDirection.sys, 'Baud rate cambiado a $baud.');
    }
  }

  Future<void> sendText(String text, {bool appendNewline = true}) async {
    if (!state.isConnected || state.isFlashing) return;
    final payload = appendNewline ? '$text\n' : text;
    try {
      await _serial.send(payload);
      _appendLog(LogDirection.tx, text);
    } catch (e) {
      _appendLog(LogDirection.err, 'Error al enviar: $e');
    }
  }

  Future<void> toggleLed(bool value) async {
    state = state.copyWith(ledOn: value);
    await sendText(Commands.led(value).trim(), appendNewline: true);
  }

  Future<void> toggleRelay(int channel, bool value) async {
    final updated = List<bool>.from(state.relays);
    if (channel >= 1 && channel <= updated.length) {
      updated[channel - 1] = value;
      state = state.copyWith(relays: updated);
    }
    await sendText(Commands.relay(channel, value).trim(), appendNewline: true);
  }

  Future<void> sendPing() =>
      sendText(Commands.ping().trim(), appendNewline: true);

  Future<void> setRate(int ms) async {
    state = state.copyWith(rateMs: ms);
    await sendText(Commands.rate(ms).trim(), appendNewline: true);
  }

  Future<void> setStreaming(bool value) async {
    state = state.copyWith(streaming: value);
    await sendText(Commands.stream(value).trim(), appendNewline: true);
  }

  Future<void> resetDevice() async {
    if (!state.isConnected || state.isFlashing) return;
    final hint = switch (state.board) {
      BoardType.pico => 'comando JSON reset',
      BoardType.arduino => 'pulso DTR',
      BoardType.esp32 => 'pulso RTS',
    };
    _appendLog(LogDirection.sys, 'Reiniciando ${state.board.label} ($hint)…');
    await _serial.resetDevice(boardOverride: state.board);
  }

  Future<void> enterPicoBootsel() async {
    if (!state.isConnected || state.isFlashing) return;
    _appendLog(
      LogDirection.sys,
      'Enviando Raspberry Pi Pico a modo BOOTSEL…',
    );
    await _serial.enterPicoBootsel();
    state = state.copyWith(
      status: ConnectionStatus.disconnected,
      clearConnectedDevice: true,
      board: BoardType.pico,
      statusMessage: 'Pico reiniciando en modo BOOTSEL…',
    );
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    await refreshDevices();
  }

  void clearTerminal() => state = state.copyWith(terminal: const []);

  void clearCharts() =>
      state = state.copyWith(series: const {}, sampleCounter: 0);

  Future<void> flashFirmware({
    required Uint8List image,
    required FlashMode mode,
    required int baud,
    bool verifyMd5 = true,
  }) async {
    final transport = _serial.transport;
    if (transport == null) {
      state = state.copyWith(
        flashError: 'Conecta primero el ESP32 por USB.',
      );
      return;
    }

    _serial.rawMode = true;
    state = state.copyWith(
      status: ConnectionStatus.flashing,
      flashProgress: 0.0,
      flashStage: 'Iniciando…',
      flashLogs: ['Iniciando flasheo ESP32 (${image.length} bytes, ${mode.label})'],
      clearFlashError: true,
    );

    try {
      final flasher = EspFlasher(transport);
      await flasher.flash(
        image: image,
        offset: mode.offset,
        targetBaud: baud,
        verifyMd5: verifyMd5,
        onProgress: (p) {
          final logs = p.logLine == null
              ? state.flashLogs
              : [...state.flashLogs, p.logLine!];
          state = state.copyWith(
            flashProgress: p.fraction,
            flashStage: p.stage,
            flashLogs: logs,
          );
        },
      );
      _appendLog(LogDirection.sys, 'Firmware ESP32 flasheado y verificado OK.');
    } on EspLoaderException catch (e) {
      state = state.copyWith(
        flashStage: 'Error al flashear',
        flashError: e.message,
        flashLogs: [...state.flashLogs, 'ERROR: ${e.message}'],
      );
      _appendLog(LogDirection.err, 'Flasheo falló: ${e.message}');
    } catch (e) {
      state = state.copyWith(
        flashStage: 'Error al flashear',
        flashError: '$e',
        flashLogs: [...state.flashLogs, 'ERROR: $e'],
      );
      _appendLog(LogDirection.err, 'Flasheo falló: $e');
    } finally {
      _serial.rawMode = false;
      state = state.copyWith(
        status: _serial.isConnected
            ? ConnectionStatus.connected
            : ConnectionStatus.disconnected,
      );
    }
  }

  Future<void> flashArduinoHex({
    required Uint8List image,
    required int startAddress,
    required ArduinoFlashProfile profile,
    bool verify = true,
  }) async {
    final transport = _serial.transport;
    if (transport == null) {
      state = state.copyWith(
        flashError: 'Conecta primero el Arduino por USB.',
      );
      return;
    }

    _serial.rawMode = true;
    state = state.copyWith(
      status: ConnectionStatus.flashing,
      board: BoardType.arduino,
      flashProgress: 0.0,
      flashStage: 'Iniciando STK500v1…',
      flashLogs: [
        'Iniciando flasheo Arduino (${image.length} bytes, ${profile.label})',
      ],
      clearFlashError: true,
    );

    try {
      final flasher = Stk500Flasher(transport);
      await flasher.flash(
        image: image,
        startAddress: startAddress,
        profile: profile,
        verify: verify,
        restoreBaud: state.baudRate,
        onProgress: (p) {
          final logs = p.logLine == null
              ? state.flashLogs
              : [...state.flashLogs, p.logLine!];
          state = state.copyWith(
            flashProgress: p.fraction,
            flashStage: p.stage,
            flashLogs: logs,
          );
        },
      );
      _appendLog(LogDirection.sys, 'Sketch de Arduino flasheado OK.');
    } on Stk500Exception catch (e) {
      state = state.copyWith(
        flashStage: 'Error al flashear Arduino',
        flashError: e.message,
        flashLogs: [...state.flashLogs, 'ERROR: ${e.message}'],
      );
      _appendLog(LogDirection.err, 'Flasheo Arduino falló: ${e.message}');
    } catch (e) {
      state = state.copyWith(
        flashStage: 'Error al flashear Arduino',
        flashError: '$e',
        flashLogs: [...state.flashLogs, 'ERROR: $e'],
      );
      _appendLog(LogDirection.err, 'Flasheo Arduino falló: $e');
    } finally {
      _serial.rawMode = false;
      state = state.copyWith(
        status: _serial.isConnected
            ? ConnectionStatus.connected
            : ConnectionStatus.disconnected,
      );
    }
  }

  Future<void> flashPicoUf2({
    required String fileName,
    required Uint8List bytes,
  }) async {
    state = state.copyWith(
      status: ConnectionStatus.flashing,
      board: BoardType.pico,
      flashProgress: 0.15,
      flashStage: 'Validando archivo UF2…',
      flashLogs: ['Validando $fileName (${bytes.length} bytes)…'],
      clearFlashError: true,
    );

    try {
      final info = Uf2Parser.inspect(bytes);
      state = state.copyWith(
        flashProgress: 0.35,
        flashStage: 'Selecciona la unidad RPI-RP2 o RP2350…',
        flashLogs: [
          ...state.flashLogs,
          'UF2 válido: ${info.targetLabel} (${info.blockCount} bloques).',
          'Abriendo selector de carpeta de Android para copiar el archivo…',
        ],
      );

      final result = await PicoUf2Flasher.writeUf2ToSelectedFolder(
        fileName: fileName,
        bytes: bytes,
      );

      if (result.cancelled) {
        state = state.copyWith(
          flashProgress: 0.0,
          flashStage: 'Cancelado por el usuario',
          flashLogs: [...state.flashLogs, 'Selección de carpeta cancelada.'],
        );
        return;
      }

      final rebootNote = result.autoRebooted
          ? 'La Pico recibió la imagen y reinició automáticamente.'
          : 'Archivo copiado; la Pico reiniciará automáticamente.';
      state = state.copyWith(
        flashProgress: 1.0,
        flashStage: '¡UF2 copiado a la Pico!',
        flashLogs: [
          ...state.flashLogs,
          'Escritos ${result.bytesWritten} bytes en ${result.fileName}.',
          rebootNote,
        ],
      );
      _appendLog(LogDirection.sys, 'UF2 flasheado en Raspberry Pi Pico OK.');
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await refreshDevices();
    } on Uf2Exception catch (e) {
      state = state.copyWith(
        flashProgress: 0.0,
        flashStage: 'Archivo UF2 inválido',
        flashError: e.message,
        flashLogs: [...state.flashLogs, 'ERROR: ${e.message}'],
      );
    } on PlatformException catch (e) {
      final msg = e.message ?? 'Error al copiar UF2 a la unidad USB.';
      state = state.copyWith(
        flashProgress: 0.0,
        flashStage: 'Error al flashear UF2',
        flashError: msg,
        flashLogs: [...state.flashLogs, 'ERROR: $msg'],
      );
    } catch (e) {
      state = state.copyWith(
        flashProgress: 0.0,
        flashStage: 'Error al flashear UF2',
        flashError: '$e',
        flashLogs: [...state.flashLogs, 'ERROR: $e'],
      );
    } finally {
      state = state.copyWith(
        status: _serial.isConnected
            ? ConnectionStatus.connected
            : ConnectionStatus.disconnected,
      );
    }
  }

  void _onLine(String line) {
    final msg = DeviceMessage.parse(line);
    _appendLog(LogDirection.rx, line);

    switch (msg) {
      case DataSample():
        final nextX = (state.sampleCounter + 1).toDouble();
        final updated = <String, List<ChartPoint>>{
          for (final e in state.series.entries) e.key: List.of(e.value),
        };
        msg.values.forEach((key, value) {
          final pts = updated.putIfAbsent(key, () => []);
          pts.add(ChartPoint(nextX, value));
          if (pts.length > _maxChartPoints) {
            pts.removeRange(0, pts.length - _maxChartPoints);
          }
        });
        state = state.copyWith(
          series: updated,
          sampleCounter: state.sampleCounter + 1,
        );
      case Ack():
        final label = msg.ok ? '${msg.cmd}: OK' : '${msg.cmd}: fallo';
        state = state.copyWith(lastAck: label);
      case DeviceError():
        state = state.copyWith(lastAck: 'Error: ${msg.message}');
      case Hello():
        final relayCount = msg.relayCount > 0 ? msg.relayCount : 2;
        final relays = List<bool>.generate(
          relayCount,
          (i) => i < state.relays.length ? state.relays[i] : false,
        );
        final chipUp = msg.chip.toUpperCase();
        final inferredBoard = msg.board == 'pico' || chipUp.startsWith('RP2')
            ? BoardType.pico
            : (msg.board == 'arduino' || chipUp.startsWith('ATMEGA')
                ? BoardType.arduino
                : (msg.board == 'esp32' || chipUp.startsWith('ESP')
                    ? BoardType.esp32
                    : state.board));
        state = state.copyWith(
          board: inferredBoard,
          firmwareVersion: msg.firmware,
          chipName: msg.chip,
          relays: relays,
          lastAck: 'Conectado (${msg.chip} fw ${msg.firmware})',
        );
      case LogLine():
        break;
    }
  }

  void _appendLog(LogDirection dir, String text) {
    final list = [
      ...state.terminal,
      TerminalEntry(time: DateTime.now(), direction: dir, text: text),
    ];
    if (list.length > _maxTerminalEntries) {
      list.removeRange(0, list.length - _maxTerminalEntries);
    }
    state = state.copyWith(terminal: list);
  }
}

/// Formatea un texto UTF-8 como pares hexadecimales para la vista HEX.
String toHexView(String text) {
  final bytes = utf8.encode(text);
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
}
