import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:usb_serial/usb_serial.dart';

import '../models/board_type.dart';
import '../models/protocol.dart';
import 'serial_transport.dart';

export '../models/board_type.dart';

/// VID de Raspberry Pi (RP2040 / RP2350).
const int raspberryPiVid = 0x2E8A;

/// VID/PID de Espressif USB-Serial/JTAG integrado (ESP32-C3/S3/C6/H2).
const int espressifVid = 0x303A;
const int espressifUsbJtagSerialPid = 0x1001;

/// VIDs oficiales de placas Arduino (Uno, Mega, Leonardo, etc.).
const Set<int> arduinoVids = {0x2341, 0x2A03, 0x1B4F};

/// VID conocidos de los puentes USB-UART y placas soportadas.
const Map<int, String> knownBridges = {
  0x10C4: 'Silicon Labs CP210x',
  0x1A86: 'WCH CH340/CH9102 (ESP32 / Arduino)',
  0x0403: 'FTDI (ESP32 / Arduino)',
  0x067B: 'Prolific PL2303',
  0x303A: 'Espressif (USB nativo)',
  0x2E8A: 'Raspberry Pi Pico (USB CDC)',
  0x2341: 'Arduino SA (USB)',
  0x2A03: 'Arduino.org (USB)',
  0x1B4F: 'SparkFun Arduino',
};

/// Detecta automáticamente la placa por VID/nombre.
/// Los clones CH340/FTDI se muestran como ESP32 por defecto, pero el usuario
/// puede elegir Arduino manualmente (y al recibir `hello` se autoajusta).
BoardType detectBoardType(UsbDevice device) {
  if (device.vid == raspberryPiVid) return BoardType.pico;
  if (device.vid != null && arduinoVids.contains(device.vid)) {
    return BoardType.arduino;
  }
  final name = '${device.productName ?? ''} ${device.manufacturerName ?? ''}'
      .toLowerCase();
  if (name.contains('pico') || name.contains('rp2040') || name.contains('rp2350')) {
    return BoardType.pico;
  }
  if (name.contains('arduino') || name.contains('uno') || name.contains('nano')) {
    return BoardType.arduino;
  }
  return BoardType.esp32;
}

/// Returns true when the USB device uses Espressif's internal
/// USB-Serial/JTAG peripheral (`0x303A:0x1001`).
bool isEspNativeUsbJtag(UsbDevice? device) =>
    device != null &&
    device.vid == espressifVid &&
    device.pid == espressifUsbJtagSerialPid;

String? knownBridgeLabel(int? vid, {bool isEn = false}) {
  if (vid == 0x303A) {
    return isEn ? 'Espressif (Native USB)' : 'Espressif (USB nativo)';
  }
  return knownBridges[vid];
}

String describeDevice(UsbDevice d, {bool isEn = false}) {
  final bridge = knownBridgeLabel(d.vid, isEn: isEn);
  final fallback = isEn ? 'USB Device' : 'Dispositivo USB';
  final name = d.productName ?? bridge ?? fallback;
  final ids =
      '${(d.vid ?? 0).toRadixString(16).padLeft(4, '0')}:${(d.pid ?? 0).toRadixString(16).padLeft(4, '0')}';
  return '$name ($ids)';
}

/// Puente entre `usb_serial` y [SerialTransport].
class UsbSerialTransport implements SerialTransport {
  UsbSerialTransport(this._port, this._input);

  final UsbPort _port;
  final Stream<Uint8List> _input;

  @override
  Stream<Uint8List> get input => _input;

  @override
  Future<void> write(Uint8List data) => _port.write(data);

  @override
  Future<void> setDTR(bool value) => _port.setDTR(value);

  @override
  Future<void> setRTS(bool value) => _port.setRTS(value);

  @override
  Future<void> setBaudRate(int baud) => _port.setPortParameters(
        baud,
        UsbPort.DATABITS_8,
        UsbPort.STOPBITS_1,
        UsbPort.PARITY_NONE,
      );
}

/// Dueño de la conexión USB. Expone:
/// - [lines]: líneas de texto ya separadas (Terminal, Control, Gráficas).
/// - [transport]: acceso a bytes crudos + DTR/RTS (Flasheador ESP32 / Arduino).
///
/// Mientras [rawMode] está activo (durante el flasheo) no se emiten líneas,
/// para que los paquetes binarios del bootloader no ensucien la Terminal.
class SerialService {
  SerialService() {
    _usbEventsSub = UsbSerial.usbEventStream?.listen((event) {
      if (event.event == UsbEvent.ACTION_USB_DETACHED &&
          _device != null &&
          event.device?.deviceId == _device!.deviceId) {
        disconnect();
        _detachedController.add(null);
      }
      if (event.event == UsbEvent.ACTION_USB_ATTACHED) {
        _attachedController.add(event.device);
      }
    });
  }

  static const int defaultBaud = 115200;
  static const List<int> supportedBauds = [9600, 57600, 115200, 230400, 460800];

  UsbPort? _port;
  UsbDevice? _device;
  BoardType _board = BoardType.esp32;
  StreamSubscription<Uint8List>? _inputSub;
  StreamSubscription<UsbEvent>? _usbEventsSub;
  final LineSplitter _splitter = LineSplitter();
  bool _rawMode = false;

  final _rawController = StreamController<Uint8List>.broadcast();
  final _lineController = StreamController<String>.broadcast();
  final _detachedController = StreamController<void>.broadcast();
  final _attachedController = StreamController<UsbDevice?>.broadcast();

  Stream<String> get lines => _lineController.stream;
  Stream<void> get detached => _detachedController.stream;
  Stream<UsbDevice?> get attached => _attachedController.stream;
  bool get isConnected => _port != null;
  UsbDevice? get device => _device;
  BoardType get board => _board;
  bool get isEspUsbJtag => isEspNativeUsbJtag(_device);

  SerialTransport? get transport =>
      _port == null ? null : UsbSerialTransport(_port!, _rawController.stream);

  bool get rawMode => _rawMode;
  set rawMode(bool value) {
    _rawMode = value;
    _splitter.reset();
  }

  Future<List<UsbDevice>> listDevices() => UsbSerial.listDevices();

  /// Abre el puerto. Lanza [StateError] si no se pudo (p. ej. permiso denegado).
  Future<void> connect(
    UsbDevice device, {
    int baud = defaultBaud,
    BoardType? boardOverride,
    bool isEn = false,
  }) async {
    await disconnect();
    final board = boardOverride ?? detectBoardType(device);
    final preferCdc = board == BoardType.pico || device.vid == espressifVid;
    final port = preferCdc
        ? (await device.create(UsbSerial.CDC) ?? await device.create())
        : await device.create();
    if (port == null) {
      throw StateError(
        isEn
            ? 'No driver available for this USB device.'
            : 'No hay driver para este dispositivo USB.',
      );
    }
    final opened = await port.open();
    if (!opened) {
      throw StateError(
        isEn
            ? 'Could not open port (did you grant USB permission?).'
            : 'No se pudo abrir el puerto (¿aceptaste el permiso USB?).',
      );
    }

    await port.setPortParameters(
      baud,
      UsbPort.DATABITS_8,
      UsbPort.STOPBITS_1,
      UsbPort.PARITY_NONE,
    );

    if (board == BoardType.pico) {
      // TinyUSB CDC en RP2040/RP2350 y MicroPython requieren DTR=true.
      await port.setDTR(true);
      await port.setRTS(false);
    } else {
      // ESP32 y Arduino: líneas de control en reposo tras abrir el puerto.
      await port.setDTR(false);
      await port.setRTS(false);
    }

    _port = port;
    _device = device;
    _board = board;
    _splitter.reset();
    _inputSub = port.inputStream?.listen(_onData);
  }

  void _onData(Uint8List chunk) {
    _rawController.add(chunk);
    if (_rawMode) return;
    for (final line in _splitter.add(chunk)) {
      _lineController.add(line);
    }
  }

  Future<void> send(String text, {bool isEn = false}) async {
    final port = _port;
    if (port == null) {
      throw StateError(isEn ? 'Not connected' : 'No conectado');
    }
    await port.write(Uint8List.fromList(utf8.encode(text)));
  }

  Future<void> sendBytes(Uint8List bytes, {bool isEn = false}) async {
    final port = _port;
    if (port == null) {
      throw StateError(isEn ? 'Not connected' : 'No conectado');
    }
    await port.write(bytes);
  }

  /// Reinicia la placa según su hardware:
  /// - ESP32: pulso RTS (pin EN).
  /// - Arduino Uno/Nano: pulso DTR (capacitor de 100 nF al pin RESET).
  /// - Raspberry Pi Pico: comando JSON `reset`.
  Future<void> resetDevice({BoardType? boardOverride}) async {
    final port = _port;
    if (port == null) return;
    final target = boardOverride ?? _board;
    switch (target) {
      case BoardType.pico:
        await send(Commands.reset());
      case BoardType.arduino:
        await port.setDTR(true);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await port.setDTR(false);
      case BoardType.esp32:
        await port.setDTR(false);
        await port.setRTS(true);
        if (isEspUsbJtag) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
          await port.setRTS(false);
          await Future<void>.delayed(const Duration(milliseconds: 200));
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          await port.setRTS(false);
        }
    }
  }

  /// Intenta poner una Raspberry Pi Pico conectada en modo BOOTSEL:
  /// 1) Envía el comando JSON `{"cmd":"bootsel"}`.
  /// 2) Aplica el toque estándar de 1200 baud de Pico SDK / Arduino-Pico.
  Future<void> enterPicoBootsel() async {
    final port = _port;
    if (port == null) return;
    try {
      await send(Commands.bootsel());
      await Future<void>.delayed(const Duration(milliseconds: 120));
    } catch (_) {}
    try {
      await port.setPortParameters(
        1200,
        UsbPort.DATABITS_8,
        UsbPort.STOPBITS_1,
        UsbPort.PARITY_NONE,
      );
      await port.setDTR(false);
      await Future<void>.delayed(const Duration(milliseconds: 150));
    } catch (_) {}
    await disconnect();
  }

  Future<void> setBaud(int baud) async {
    await _port?.setPortParameters(
      baud,
      UsbPort.DATABITS_8,
      UsbPort.STOPBITS_1,
      UsbPort.PARITY_NONE,
    );
  }

  Future<void> disconnect() async {
    await _inputSub?.cancel();
    _inputSub = null;
    final port = _port;
    _port = null;
    _device = null;
    _rawMode = false;
    if (port != null) {
      try {
        await port.close();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _usbEventsSub?.cancel();
    await _rawController.close();
    await _lineController.close();
    await _detachedController.close();
    await _attachedController.close();
  }
}

/// Convierte las líneas del servicio en mensajes del protocolo.
Stream<DeviceMessage> messagesFrom(Stream<String> lines) =>
    lines.map(DeviceMessage.parse);

final serialServiceProvider = Provider<SerialService>((ref) {
  final service = SerialService();
  ref.onDispose(() => service.dispose());
  return service;
});
