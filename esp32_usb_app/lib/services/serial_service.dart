import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:usb_serial/usb_serial.dart';

import 'protocol.dart';
import 'serial_transport.dart';

/// VID conocidos de los puentes USB-UART que usan las placas ESP32.
const Map<int, String> knownBridges = {
  0x10C4: 'Silicon Labs CP210x',
  0x1A86: 'WCH CH340/CH9102',
  0x0403: 'FTDI',
  0x067B: 'Prolific PL2303',
  0x303A: 'Espressif (USB nativo)',
};

String describeDevice(UsbDevice d) {
  final bridge = knownBridges[d.vid];
  final name = d.productName ?? bridge ?? 'Dispositivo USB';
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
/// - [transport]: acceso a bytes crudos + DTR/RTS (Flasheador).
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

  UsbPort? _port;
  UsbDevice? _device;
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

  SerialTransport? get transport =>
      _port == null ? null : UsbSerialTransport(_port!, _rawController.stream);

  bool get rawMode => _rawMode;
  set rawMode(bool value) {
    _rawMode = value;
    _splitter.reset();
  }

  Future<List<UsbDevice>> listDevices() => UsbSerial.listDevices();

  /// Abre el puerto. Lanza [StateError] si no se pudo (p. ej. permiso denegado).
  Future<void> connect(UsbDevice device, {int baud = defaultBaud}) async {
    await disconnect();
    final port = await device.create();
    if (port == null) {
      throw StateError('No hay driver para este dispositivo USB.');
    }
    final opened = await port.open();
    if (!opened) {
      throw StateError(
          'No se pudo abrir el puerto (¿aceptaste el permiso USB?).');
    }
    // DTR y RTS en reposo: el ESP32 corre normalmente (sin reset, IO0 alto).
    await port.setDTR(false);
    await port.setRTS(false);
    await port.setPortParameters(
      baud,
      UsbPort.DATABITS_8,
      UsbPort.STOPBITS_1,
      UsbPort.PARITY_NONE,
    );
    _port = port;
    _device = device;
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

  Future<void> send(String text) async {
    final port = _port;
    if (port == null) throw StateError('No conectado');
    await port.write(Uint8List.fromList(utf8.encode(text)));
  }

  Future<void> sendBytes(Uint8List bytes) async {
    final port = _port;
    if (port == null) throw StateError('No conectado');
    await port.write(bytes);
  }

  /// Reinicia el ESP32 en modo normal usando RTS (EN) con IO0 alto.
  Future<void> resetDevice() async {
    final port = _port;
    if (port == null) return;
    await port.setDTR(false);
    await port.setRTS(true);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    await port.setRTS(false);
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
      } catch (_) {
        // El cable pudo haberse retirado; ignorar.
      }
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
