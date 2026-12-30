import 'dart:async';
import 'dart:convert' show utf8;
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:universal_ble/universal_ble.dart' hide BleService;
import 'package:universal_ble/universal_ble.dart' as ub show BleService;

import '../models/board_type.dart';
import '../models/protocol.dart';
import 'ble_ota_link.dart';
import 'ble_uuids.dart';

/// Resultado de conectar un periférico BLE UART (NUS o HM-10/JDY-23).
class BleConnectInfo {
  const BleConnectInfo({
    required this.device,
    required this.profile,
    required this.hasOtaService,
    required this.mtu,
    required this.inferredBoard,
  });

  final BleDevice device;
  final BleUartProfile profile;
  final bool hasOtaService;
  final int mtu;
  final BoardType inferredBoard;
}

class _UniversalBleOtaLink implements BleOtaLink {
  _UniversalBleOtaLink({
    required this.mtu,
    required this.ctrlChar,
    required this.dataChar,
  });

  @override
  final int mtu;
  final BleCharacteristic ctrlChar;
  final BleCharacteristic dataChar;

  @override
  Stream<Uint8List> get ctrlNotifications => ctrlChar.onValueReceived;

  @override
  Future<void> writeCtrl(Uint8List data) =>
      ctrlChar.write(data, withResponse: true);

  @override
  Future<void> writeData(Uint8List data) =>
      dataChar.write(data, withResponse: true);

  @override
  Future<void> close() async {
    try {
      await ctrlChar.unsubscribe();
    } catch (_) {}
  }
}

/// Servicio BLE (Central) sobre `universal_ble`.
///
/// Soporta dos perfiles UART:
/// - **Nordic UART Service (NUS)** para ESP32 y Raspberry Pi Pico W / Pico 2 W.
/// - **HM-10 / JDY-23 / AT-09 (`FFE0`/`FFE1`/`FFE2`)** para Arduino Uno/Nano.
///
/// Además detecta el servicio opcional de **OTA por BLE** del ESP32.
/// No invoca ningún método de plataforma en el constructor para que los tests
/// de widgets funcionen sin mocks nativos.
class BleService {
  StreamSubscription<BleDevice>? _scanSub;
  StreamSubscription<bool>? _connSub;
  StreamSubscription<Uint8List>? _txSub;
  Timer? _scanTimer;

  final Map<String, BleDevice> _discovered = {};
  final LineSplitter _splitter = LineSplitter();

  BleDevice? _device;
  BleCharacteristic? _rxChar;
  BleCharacteristic? _txChar;
  BleCharacteristic? _otaCtrlChar;
  BleCharacteristic? _otaDataChar;
  BleUartProfile? _profile;
  int _mtu = 23;
  bool _scanning = false;
  bool _otaActive = false;

  final _devicesController = StreamController<List<BleDevice>>.broadcast();
  final _scanningController = StreamController<bool>.broadcast();
  final _lineController = StreamController<String>.broadcast();
  final _detachedController = StreamController<void>.broadcast();

  Stream<List<BleDevice>> get devicesStream => _devicesController.stream;
  Stream<bool> get scanningStream => _scanningController.stream;
  Stream<String> get lines => _lineController.stream;
  Stream<void> get detached => _detachedController.stream;

  bool get isConnected => _device != null && _rxChar != null;
  bool get isScanning => _scanning;
  bool get hasOtaService => _otaCtrlChar != null && _otaDataChar != null;
  BleDevice? get device => _device;
  BleUartProfile? get profile => _profile;
  int get mtu => _mtu;

  bool get otaActive => _otaActive;
  set otaActive(bool value) {
    _otaActive = value;
    _splitter.reset();
  }

  /// Comprueba permisos y que Bluetooth esté encendido.
  Future<void> ensureReady({bool isEn = false}) async {
    try {
      await UniversalBle.requestPermissions();
    } catch (e) {
      throw StateError(
        isEn
            ? 'Bluetooth permissions were not granted: $e'
            : 'No se otorgaron los permisos de Bluetooth: $e',
      );
    }

    var availability = await UniversalBle.getBluetoothAvailabilityState();
    if (availability == AvailabilityState.unsupported) {
      throw StateError(
        isEn
            ? 'This device does not support Bluetooth Low Energy (BLE).'
            : 'Este dispositivo no soporta Bluetooth Low Energy (BLE).',
      );
    }
    if (availability == AvailabilityState.poweredOff && Platform.isAndroid) {
      try {
        await UniversalBle.enableBluetooth();
      } catch (_) {}
      availability = await UniversalBle.getBluetoothAvailabilityState();
    }
    if (availability != AvailabilityState.poweredOn) {
      throw StateError(
        isEn
            ? 'Turn on Bluetooth on your phone to scan for devices.'
            : 'Activa Bluetooth en el teléfono para buscar dispositivos.',
      );
    }
  }

  Future<void> startScan({
    Duration timeout = const Duration(seconds: 12),
    bool isEn = false,
  }) async {
    await ensureReady(isEn: isEn);
    await stopScan();

    _discovered.clear();
    _devicesController.add(const []);

    _scanSub = UniversalBle.scanStream.listen(
      _onScanResult,
      onError: (_) {},
    );

    _setScanning(true);
    try {
      await UniversalBle.startScan(
        platformConfig: PlatformConfig(
          android: AndroidOptions(legacy: true),
        ),
      );
      _scanTimer = Timer(timeout, () {
        stopScan();
      });
    } catch (e) {
      await stopScan();
      rethrow;
    }
  }

  void _onScanResult(BleDevice device) {
    _discovered[device.deviceId] = device;
    final list = _discovered.values.toList()..sort(_compareDevices);
    _devicesController.add(list);
  }

  static bool isKnownCandidate(BleDevice d) {
    final name = (d.name ?? d.rawName ?? '').toLowerCase();
    if (name.contains('esp') ||
        name.contains('pico') ||
        name.contains('hm-10') ||
        name.contains('hm10') ||
        name.contains('jdy') ||
        name.contains('bt05') ||
        name.contains('at-09') ||
        name.contains('arduino')) {
      return true;
    }
    return d.services.any(
      (s) =>
          BleUuids.matches(s, BleUuids.nusService) ||
          BleUuids.matches(s, BleUuids.hm10Service) ||
          BleUuids.matches(s, BleUuids.espOtaService),
    );
  }

  static int _compareDevices(BleDevice a, BleDevice b) {
    final aKnown = isKnownCandidate(a) ? 0 : 1;
    final bKnown = isKnownCandidate(b) ? 0 : 1;
    if (aKnown != bKnown) return aKnown - bKnown;
    final aRssi = a.rssi ?? -999;
    final bRssi = b.rssi ?? -999;
    return bRssi.compareTo(aRssi);
  }

  Future<void> stopScan() async {
    _scanTimer?.cancel();
    _scanTimer = null;
    await _scanSub?.cancel();
    _scanSub = null;
    if (_scanning) {
      _setScanning(false);
      try {
        await UniversalBle.stopScan();
      } catch (_) {}
    }
  }

  void _setScanning(bool value) {
    _scanning = value;
    if (!_scanningController.isClosed) {
      _scanningController.add(value);
    }
  }

  Future<BleConnectInfo> connect(BleDevice device, {bool isEn = false}) async {
    await stopScan();
    await disconnect();

    await device.connect(
      platformConfig: ConnectionPlatformConfig(
        android: AndroidConnectionOptions(closeGattOnDetach: true),
      ),
    );

    var negotiatedMtu = 23;
    try {
      negotiatedMtu = await device.requestMtu(512);
    } catch (_) {
      negotiatedMtu = 23;
    }

    List<ub.BleService> services;
    try {
      services = await device.discoverServices(
        platformConfig: DiscoverServicesPlatformConfig(
          android: AndroidDiscoverServicesOptions(clearGattCache: true),
        ),
      );
    } catch (_) {
      services = await device.discoverServices();
    }

    BleCharacteristic? rxChar;
    BleCharacteristic? txChar;
    BleUartProfile? profile;
    BleCharacteristic? otaCtrl;
    BleCharacteristic? otaData;

    for (final svc in services) {
      if (BleUuids.matches(svc.uuid, BleUuids.nusService)) {
        for (final c in svc.characteristics) {
          if (BleUuids.matches(c.uuid, BleUuids.nusRx)) rxChar = c;
          if (BleUuids.matches(c.uuid, BleUuids.nusTx)) txChar = c;
        }
        if (rxChar != null && txChar != null) {
          profile = BleUartProfile.nus;
        }
      } else if (profile == null &&
          BleUuids.matches(svc.uuid, BleUuids.hm10Service)) {
        BleCharacteristic? ffe1;
        BleCharacteristic? ffe2;
        for (final c in svc.characteristics) {
          if (BleUuids.matches(c.uuid, BleUuids.hm10Char)) ffe1 = c;
          if (BleUuids.matches(c.uuid, BleUuids.hm10WriteAlt)) ffe2 = c;
        }
        if (ffe1 != null) {
          txChar = ffe1;
          final ffe2Writable = ffe2 != null &&
              (ffe2.properties.contains(CharacteristicProperty.write) ||
                  ffe2.properties
                      .contains(CharacteristicProperty.writeWithoutResponse));
          rxChar = ffe2Writable ? ffe2 : ffe1;
          profile = BleUartProfile.hm10;
        }
      }

      if (BleUuids.matches(svc.uuid, BleUuids.espOtaService)) {
        for (final c in svc.characteristics) {
          if (BleUuids.matches(c.uuid, BleUuids.espOtaCtrl)) otaCtrl = c;
          if (BleUuids.matches(c.uuid, BleUuids.espOtaData)) otaData = c;
        }
      }
    }

    if (rxChar == null || txChar == null || profile == null) {
      try {
        await device.disconnect();
      } catch (_) {}
      throw StateError(
        isEn
            ? 'This BLE device does not expose a compatible UART service '
                '(Nordic UART / NUS or HM-10 FFE0/FFE1).'
            : 'Este dispositivo BLE no expone un servicio UART compatible '
                '(Nordic UART / NUS o HM-10 FFE0/FFE1).',
      );
    }

    _splitter.reset();
    _txSub = txChar.onValueReceived.listen((chunk) {
      if (_otaActive) return;
      for (final line in _splitter.add(chunk)) {
        _lineController.add(line);
      }
    });

    if (txChar.properties.contains(CharacteristicProperty.notify)) {
      await txChar.notifications.subscribe();
    } else if (txChar.properties.contains(CharacteristicProperty.indicate)) {
      await txChar.indications.subscribe();
    }

    _device = device;
    _rxChar = rxChar;
    _txChar = txChar;
    _profile = profile;
    _otaCtrlChar = otaCtrl;
    _otaDataChar = otaData;
    _mtu = negotiatedMtu;

    _connSub = device.connectionStream.listen((connected) {
      if (!connected && _device?.deviceId == device.deviceId) {
        _clearConnectionState();
        _detachedController.add(null);
      }
    });

    final hasOta = otaCtrl != null && otaData != null;
    final inferred = inferBoardFromBle(
      name: device.name ?? device.rawName,
      hasOtaService: hasOta,
      profile: profile,
    );

    return BleConnectInfo(
      device: device,
      profile: profile,
      hasOtaService: hasOta,
      mtu: negotiatedMtu,
      inferredBoard: inferred,
    );
  }

  /// Envía texto UTF-8 troceado según el MTU negociado.
  ///
  /// Respeta las propiedades de la característica RX: usa `withResponse: true`
  /// cuando está disponible (necesario para `BLEServiceUART` en Pico W / 2 W).
  Future<void> send(String text, {bool isEn = false}) async {
    final rx = _rxChar;
    if (rx == null) {
      throw StateError(isEn ? 'BLE not connected' : 'BLE no conectado');
    }
    final bytes = Uint8List.fromList(utf8.encode(text));
    final withResponse = rx.properties.contains(CharacteristicProperty.write);
    final chunkSize = min(max(_mtu - 3, 20), 200);
    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      final end = min(offset + chunkSize, bytes.length);
      final chunk = Uint8List.sublistView(bytes, offset, end);
      await rx.write(chunk, withResponse: withResponse);
    }
  }

  /// Suscribe a `OTA_CTRL` y devuelve un enlace listo para [BleOtaFlasher].
  Future<BleOtaLink> createOtaLink({bool isEn = false}) async {
    final ctrl = _otaCtrlChar;
    final data = _otaDataChar;
    if (ctrl == null || data == null) {
      throw BleOtaException(
        isEn
            ? 'This BLE device does not expose the ESP32 OTA service.'
            : 'Este dispositivo BLE no expone el servicio OTA de ESP32.',
      );
    }
    await ctrl.notifications.subscribe();
    return _UniversalBleOtaLink(
      mtu: _mtu,
      ctrlChar: ctrl,
      dataChar: data,
    );
  }

  void _clearConnectionState() {
    _connSub?.cancel();
    _connSub = null;
    _txSub?.cancel();
    _txSub = null;
    _device = null;
    _rxChar = null;
    _txChar = null;
    _otaCtrlChar = null;
    _otaDataChar = null;
    _profile = null;
    _mtu = 23;
    _otaActive = false;
    _splitter.reset();
  }

  Future<void> disconnect() async {
    final dev = _device;
    final tx = _txChar;
    _clearConnectionState();
    if (tx != null) {
      try {
        await tx.unsubscribe();
      } catch (_) {}
    }
    if (dev != null) {
      try {
        await dev.disconnect();
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    await stopScan();
    await disconnect();
    await _devicesController.close();
    await _scanningController.close();
    await _lineController.close();
    await _detachedController.close();
  }
}

final bleServiceProvider = Provider<BleService>((ref) {
  final service = BleService();
  ref.onDispose(() => service.dispose());
  return service;
});
