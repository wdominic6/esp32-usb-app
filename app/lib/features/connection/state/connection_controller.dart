import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:universal_ble/universal_ble.dart' show BleDevice;
import 'package:usb_serial/usb_serial.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/protocol.dart';
import '../../../core/platform/app_platform_service.dart';
import '../../../core/transport/ble_service.dart';
import '../../../core/transport/ble_uuids.dart';
import '../../../core/transport/usb_serial_service.dart';
import '../../flasher/protocols/pico/pico_uf2_flasher.dart';
import '../../terminal/state/terminal_controller.dart';

enum ConnectionStatus { disconnected, connecting, connected, flashing }

enum ConnectionTransport { none, usb, ble }

class DeviceConnectionState {
  const DeviceConnectionState({
    this.status = ConnectionStatus.disconnected,
    this.transport = ConnectionTransport.none,
    this.board = BoardType.esp32,
    this.devices = const [],
    this.connectedDevice,
    this.bootselDevice,
    this.bleDevices = const [],
    this.connectedBleDevice,
    this.isScanningBle = false,
    this.bleProfile,
    this.bleHasOta = false,
    this.bleMtu = 23,
    this.baudRate = SerialService.defaultBaud,
    this.statusMessage,
  });

  final ConnectionStatus status;
  final ConnectionTransport transport;
  final BoardType board;

  // USB OTG
  final List<UsbDevice> devices;
  final UsbDevice? connectedDevice;
  final PicoBootselDevice? bootselDevice;
  final int baudRate;

  // BLE
  final List<BleDevice> bleDevices;
  final BleDevice? connectedBleDevice;
  final bool isScanningBle;
  final BleUartProfile? bleProfile;
  final bool bleHasOta;
  final int bleMtu;

  final String? statusMessage;

  bool get isConnected =>
      status == ConnectionStatus.connected ||
      status == ConnectionStatus.flashing;
  bool get isFlashing => status == ConnectionStatus.flashing;
  bool get isBleConnected => isConnected && transport == ConnectionTransport.ble;
  bool get isUsbConnected => isConnected && transport == ConnectionTransport.usb;

  DeviceConnectionState copyWith({
    ConnectionStatus? status,
    ConnectionTransport? transport,
    BoardType? board,
    List<UsbDevice>? devices,
    UsbDevice? connectedDevice,
    bool clearConnectedDevice = false,
    PicoBootselDevice? bootselDevice,
    bool clearBootselDevice = false,
    List<BleDevice>? bleDevices,
    BleDevice? connectedBleDevice,
    bool clearConnectedBleDevice = false,
    bool? isScanningBle,
    BleUartProfile? bleProfile,
    bool clearBleProfile = false,
    bool? bleHasOta,
    int? bleMtu,
    int? baudRate,
    String? statusMessage,
    bool clearStatusMessage = false,
  }) {
    return DeviceConnectionState(
      status: status ?? this.status,
      transport: transport ?? this.transport,
      board: board ?? this.board,
      devices: devices ?? this.devices,
      connectedDevice: clearConnectedDevice
          ? null
          : (connectedDevice ?? this.connectedDevice),
      bootselDevice: clearBootselDevice
          ? null
          : (bootselDevice ?? this.bootselDevice),
      bleDevices: bleDevices ?? this.bleDevices,
      connectedBleDevice: clearConnectedBleDevice
          ? null
          : (connectedBleDevice ?? this.connectedBleDevice),
      isScanningBle: isScanningBle ?? this.isScanningBle,
      bleProfile: clearBleProfile ? null : (bleProfile ?? this.bleProfile),
      bleHasOta: bleHasOta ?? this.bleHasOta,
      bleMtu: bleMtu ?? this.bleMtu,
      baudRate: baudRate ?? this.baudRate,
      statusMessage: clearStatusMessage
          ? null
          : (statusMessage ?? this.statusMessage),
    );
  }
}

class ConnectionController extends Notifier<DeviceConnectionState> {
  StreamController<DeviceMessage> _messagesController =
      StreamController<DeviceMessage>.broadcast();

  StreamSubscription<String>? _usbLineSub;
  StreamSubscription<void>? _usbDetachSub;
  StreamSubscription<UsbDevice?>? _usbAttachSub;

  StreamSubscription<String>? _bleLineSub;
  StreamSubscription<void>? _bleDetachSub;
  StreamSubscription<List<BleDevice>>? _bleDevicesSub;
  StreamSubscription<bool>? _bleScanSub;

  SerialService get _serial => ref.read(serialServiceProvider);
  BleService get _ble => ref.read(bleServiceProvider);
  TerminalController get _terminal => ref.read(terminalProvider.notifier);
  AppStrings get _s => AppStrings(ref.read(appLanguageProvider));

  bool _keepScreenOnActive = false;

  /// Broadcast stream of parsed device messages for Charts & Control features.
  Stream<DeviceMessage> get messages => _messagesController.stream;

  @override
  DeviceConnectionState build() {
    final platform = ref.read(appPlatformServiceProvider);
    final savedBaud = ref.read(initialPreferencesProvider).baudRate;
    final initialBaud =
        savedBaud != null && SerialService.supportedBauds.contains(savedBaud)
            ? savedBaud
            : SerialService.defaultBaud;

    _cancelSubscriptions();
    if (_messagesController.isClosed) {
      _messagesController = StreamController<DeviceMessage>.broadcast();
    }

    _usbLineSub = _serial.lines.listen(_onLine);
    _usbDetachSub = _serial.detached.listen((_) {
      if (state.transport == ConnectionTransport.usb) {
        _terminal.append(LogDirection.err, _s.usbCableDisconnected);
        state = state.copyWith(
          status: ConnectionStatus.disconnected,
          transport: ConnectionTransport.none,
          clearConnectedDevice: true,
          statusMessage: _s.boardDisconnected(state.board.label),
        );
      }
      refreshDevices();
    });
    _usbAttachSub = _serial.attached.listen((_) {
      refreshDevices();
    });

    _bleLineSub = _ble.lines.listen(_onLine);
    _bleDetachSub = _ble.detached.listen((_) {
      if (state.transport == ConnectionTransport.ble) {
        _terminal.append(LogDirection.err, _s.bleConnectionClosed);
        state = state.copyWith(
          status: ConnectionStatus.disconnected,
          transport: ConnectionTransport.none,
          clearConnectedBleDevice: true,
          clearBleProfile: true,
          bleHasOta: false,
          bleMtu: 23,
          statusMessage: _s.bleDeviceDisconnected,
        );
      }
    });
    _bleDevicesSub = _ble.devicesStream.listen((list) {
      state = state.copyWith(bleDevices: list);
    });
    _bleScanSub = _ble.scanningStream.listen((scanning) {
      state = state.copyWith(isScanningBle: scanning);
    });

    ref.onDispose(() {
      if (_keepScreenOnActive) {
        _keepScreenOnActive = false;
        unawaited(platform.setKeepScreenOn(false));
      }
      _cancelSubscriptions();
      if (!_messagesController.isClosed) {
        _messagesController.close();
      }
    });

    Future.microtask(() {
      if (ref.mounted) refreshDevices();
    });
    return DeviceConnectionState(baudRate: initialBaud);
  }

  void _cancelSubscriptions() {
    _usbLineSub?.cancel();
    _usbDetachSub?.cancel();
    _usbAttachSub?.cancel();
    _bleLineSub?.cancel();
    _bleDetachSub?.cancel();
    _bleDevicesSub?.cancel();
    _bleScanSub?.cancel();
  }

  void selectBoard(BoardType board) {
    state = state.copyWith(board: board);
  }

  void beginFlashing({BoardType? board}) {
    _keepScreenOnActive = true;
    unawaited(ref.read(appPlatformServiceProvider).setKeepScreenOn(true));
    state = state.copyWith(
      status: ConnectionStatus.flashing,
      board: board,
    );
  }

  void syncAfterFlashing({required bool wasBleOta}) {
    if (_keepScreenOnActive) {
      _keepScreenOnActive = false;
      unawaited(ref.read(appPlatformServiceProvider).setKeepScreenOn(false));
    }
    if (wasBleOta) {
      final stillConnected = _ble.isConnected;
      state = state.copyWith(
        status: stillConnected
            ? ConnectionStatus.connected
            : ConnectionStatus.disconnected,
        transport: stillConnected
            ? ConnectionTransport.ble
            : ConnectionTransport.none,
        clearConnectedBleDevice: !stillConnected,
        clearBleProfile: !stillConnected,
        bleHasOta: stillConnected ? _ble.hasOtaService : false,
      );
      return;
    }

    final activeTransport = _serial.isConnected
        ? ConnectionTransport.usb
        : (_ble.isConnected
            ? ConnectionTransport.ble
            : ConnectionTransport.none);
    state = state.copyWith(
      status: activeTransport == ConnectionTransport.none
          ? ConnectionStatus.disconnected
          : ConnectionStatus.connected,
      transport: activeTransport,
    );
  }

  Future<void> refreshDevices() async {
    if (!ref.mounted) return;
    try {
      final list = await _serial.listDevices();
      final bootsel = await PicoUf2Flasher.detectBootselDevice(isEn: _s.isEn);
      if (!ref.mounted) return;
      state = state.copyWith(
        devices: list,
        bootselDevice: bootsel,
        clearBootselDevice: bootsel == null,
        board: bootsel != null && !state.isConnected ? BoardType.pico : null,
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(statusMessage: _s.usbListError(e));
    }
  }

  Future<void> startBleScan() async {
    try {
      await _ble.startScan(isEn: _s.isEn);
    } catch (e) {
      state = state.copyWith(statusMessage: 'BLE: $e');
      _terminal.append(LogDirection.err, _s.bleScanError(e));
    }
  }

  Future<void> stopBleScan() => _ble.stopScan();

  Future<void> connectUsb(
    UsbDevice device, {
    int? baud,
    BoardType? boardOverride,
  }) async {
    final isEn = _s.isEn;
    final targetBaud = baud ?? state.baudRate;
    final detectedBoard = boardOverride ?? detectBoardType(device);
    final devLabel = describeDevice(device, isEn: isEn);
    state = state.copyWith(
      status: ConnectionStatus.connecting,
      board: detectedBoard,
      baudRate: targetBaud,
      statusMessage: _s.usbConnecting(devLabel),
    );
    try {
      await _ble.disconnect();
      await _serial.connect(
        device,
        baud: targetBaud,
        boardOverride: detectedBoard,
        isEn: isEn,
      );
      state = state.copyWith(
        status: ConnectionStatus.connected,
        transport: ConnectionTransport.usb,
        board: detectedBoard,
        connectedDevice: device,
        clearConnectedBleDevice: true,
        clearBleProfile: true,
        bleHasOta: false,
        bleMtu: 23,
        statusMessage: _s.usbConnected(devLabel),
      );
      _terminal.append(
        LogDirection.sys,
        _s.usbConnectedLog(
          devLabel,
          detectedBoard.label,
          targetBaud,
        ),
      );
      try {
        await _serial.send(Commands.hello(), isEn: isEn);
      } catch (_) {}
      // En Arduino Uno/Nano, abrir el puerto puede reiniciar Optiboot (~1.5 s).
      if (detectedBoard == BoardType.arduino) {
        Future<void>.delayed(const Duration(milliseconds: 1800), () async {
          if (_serial.isConnected && !state.isFlashing) {
            try {
              await _serial.send(Commands.hello(), isEn: _s.isEn);
            } catch (_) {}
          }
        });
      }
    } catch (e) {
      state = state.copyWith(
        status: ConnectionStatus.disconnected,
        transport: ConnectionTransport.none,
        clearConnectedDevice: true,
        statusMessage: '$e',
      );
      _terminal.append(LogDirection.err, '$e');
    }
  }

  Future<void> connectBle(
    BleDevice device, {
    BoardType? boardOverride,
  }) async {
    final isEn = _s.isEn;
    final label = device.name ?? device.rawName ?? device.deviceId;
    state = state.copyWith(
      status: ConnectionStatus.connecting,
      statusMessage: _s.bleConnecting(label),
    );
    try {
      await _serial.disconnect();
      final info = await _ble.connect(device, isEn: isEn);
      final targetBoard = boardOverride ?? info.inferredBoard;
      state = state.copyWith(
        status: ConnectionStatus.connected,
        transport: ConnectionTransport.ble,
        board: targetBoard,
        connectedBleDevice: device,
        clearConnectedDevice: true,
        bleProfile: info.profile,
        bleHasOta: info.hasOtaService,
        bleMtu: info.mtu,
        statusMessage: _s.bleConnected(label),
      );
      _terminal.append(
        LogDirection.sys,
        _s.bleConnectedLog(
          label,
          info.profile.label,
          info.mtu,
          info.hasOtaService,
        ),
      );
      try {
        await _ble.send(Commands.hello(), isEn: isEn);
      } catch (_) {}
    } catch (e) {
      state = state.copyWith(
        status: ConnectionStatus.disconnected,
        transport: ConnectionTransport.none,
        clearConnectedBleDevice: true,
        clearBleProfile: true,
        bleHasOta: false,
        bleMtu: 23,
        statusMessage: 'BLE: $e',
      );
      _terminal.append(LogDirection.err, _s.bleErrorLog(e));
    }
  }

  Future<void> disconnect() async {
    await _serial.disconnect();
    await _ble.disconnect();
    state = state.copyWith(
      status: ConnectionStatus.disconnected,
      transport: ConnectionTransport.none,
      clearConnectedDevice: true,
      clearConnectedBleDevice: true,
      clearBleProfile: true,
      bleHasOta: false,
      bleMtu: 23,
      statusMessage: _s.disconnectedStatus,
    );
    _terminal.append(LogDirection.sys, _s.disconnectedLog);
  }

  Future<void> setBaudRate(int baud) async {
    state = state.copyWith(baudRate: baud);
    unawaited(ref.read(appPlatformServiceProvider).setBaudRate(baud));
    if (_serial.isConnected && !state.isFlashing) {
      await _serial.setBaud(baud);
      _terminal.append(LogDirection.sys, _s.baudChangedLog(baud));
    }
  }

  Future<void> sendText(String text, {bool appendNewline = true}) async {
    if (!state.isConnected || state.isFlashing) return;
    final payload = appendNewline ? '$text\n' : text;
    try {
      if (state.transport == ConnectionTransport.ble) {
        await _ble.send(payload, isEn: _s.isEn);
      } else {
        await _serial.send(payload, isEn: _s.isEn);
      }
      _terminal.append(LogDirection.tx, text);
    } catch (e) {
      _terminal.append(LogDirection.err, _s.sendErrorLog(e));
    }
  }

  Future<void> resetDevice() async {
    if (!state.isConnected || state.isFlashing) return;
    if (state.transport == ConnectionTransport.ble) {
      if (state.board == BoardType.arduino) {
        _terminal.append(LogDirection.sys, _s.arduinoBleResetWarning);
        return;
      }
      _terminal.append(LogDirection.sys, _s.resettingViaBle(state.board.label));
      await sendText(Commands.reset().trim(), appendNewline: true);
      return;
    }
    final hint = switch (state.board) {
      BoardType.pico => _s.resetHint('pico'),
      BoardType.arduino => _s.resetHint('arduino'),
      BoardType.esp32 => _s.resetHint('esp32'),
    };
    _terminal.append(
      LogDirection.sys,
      _s.resettingBoard(state.board.label, hint),
    );
    await _serial.resetDevice(boardOverride: state.board);
  }

  Future<void> enterPicoBootsel() async {
    if (!state.isConnected || state.isFlashing) return;
    _terminal.append(LogDirection.sys, _s.enteringPicoBootselLog);
    if (state.transport == ConnectionTransport.ble) {
      try {
        await _ble.send(Commands.bootsel());
      } catch (_) {}
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await _ble.disconnect();
    } else {
      await _serial.enterPicoBootsel();
    }
    state = state.copyWith(
      status: ConnectionStatus.disconnected,
      transport: ConnectionTransport.none,
      clearConnectedDevice: true,
      clearConnectedBleDevice: true,
      clearBleProfile: true,
      bleHasOta: false,
      board: BoardType.pico,
      statusMessage: _s.picoRebootingBootsel,
    );
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    await refreshDevices();
  }

  void _onLine(String line) {
    final msg = DeviceMessage.parse(line);
    _terminal.append(LogDirection.rx, line);

    if (msg is Hello) {
      final chipUp = msg.chip.toUpperCase();
      final inferredBoard = msg.board == 'pico' || chipUp.startsWith('RP2')
          ? BoardType.pico
          : (msg.board == 'arduino' || chipUp.startsWith('ATMEGA')
              ? BoardType.arduino
              : (msg.board == 'esp32' || chipUp.startsWith('ESP')
                  ? BoardType.esp32
                  : state.board));
      if (inferredBoard != state.board) {
        state = state.copyWith(board: inferredBoard);
      }
    }

    if (!_messagesController.isClosed) {
      _messagesController.add(msg);
    }
  }
}

final connectionProvider =
    NotifierProvider<ConnectionController, DeviceConnectionState>(
  ConnectionController.new,
);
