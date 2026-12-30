import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/transport/ble_service.dart';
import '../../../core/transport/usb_serial_service.dart';
import '../../connection/state/connection_controller.dart';
import '../../terminal/state/terminal_controller.dart';
import '../protocols/arduino/intel_hex.dart';
import '../protocols/arduino/stk500_flasher.dart';
import '../protocols/esp32/ble_ota_flasher.dart';
import '../protocols/esp32/esp_flasher.dart';
import '../protocols/esp32/esp_rom_loader.dart';
import '../protocols/pico/pico_uf2_flasher.dart';
import '../protocols/pico/uf2_parser.dart';

enum EspFlashMethod { usbRom, bleOta }

class FlasherState {
  const FlasherState({
    // Progress & console
    this.progress = 0.0,
    this.stage = '',
    this.logs = const [],
    this.error,
    // ESP32 selection
    this.espMethod = EspFlashMethod.usbRom,
    this.binFileName,
    this.binBytes,
    this.espMode = FlashMode.appOnly,
    this.espBaud = 460800,
    this.verifyMd5 = true,
    this.espPickError,
    // Pico selection
    this.uf2FileName,
    this.uf2Bytes,
    this.uf2Info,
    this.uf2PickError,
    // Arduino selection
    this.hexFileName,
    this.hexImage,
    this.arduinoProfile = ArduinoFlashProfile.unoOrNanoNew,
    this.verifyArduino = true,
    this.hexPickError,
  });

  final double progress;
  final String stage;
  final List<String> logs;
  final String? error;

  final EspFlashMethod espMethod;
  final String? binFileName;
  final Uint8List? binBytes;
  final FlashMode espMode;
  final int espBaud;
  final bool verifyMd5;
  final String? espPickError;

  final String? uf2FileName;
  final Uint8List? uf2Bytes;
  final Uf2Info? uf2Info;
  final String? uf2PickError;

  final String? hexFileName;
  final IntelHexImage? hexImage;
  final ArduinoFlashProfile arduinoProfile;
  final bool verifyArduino;
  final String? hexPickError;

  bool get isMergedBin => (binFileName ?? '').toLowerCase().contains('merged');

  FlasherState copyWith({
    double? progress,
    String? stage,
    List<String>? logs,
    String? error,
    bool clearError = false,
    EspFlashMethod? espMethod,
    String? binFileName,
    Uint8List? binBytes,
    FlashMode? espMode,
    int? espBaud,
    bool? verifyMd5,
    String? espPickError,
    bool clearEspPickError = false,
    String? uf2FileName,
    bool clearUf2 = false,
    Uint8List? uf2Bytes,
    Uf2Info? uf2Info,
    String? uf2PickError,
    bool clearUf2PickError = false,
    String? hexFileName,
    bool clearHex = false,
    IntelHexImage? hexImage,
    ArduinoFlashProfile? arduinoProfile,
    bool? verifyArduino,
    String? hexPickError,
    bool clearHexPickError = false,
  }) {
    return FlasherState(
      progress: progress ?? this.progress,
      stage: stage ?? this.stage,
      logs: logs ?? this.logs,
      error: clearError ? null : (error ?? this.error),
      espMethod: espMethod ?? this.espMethod,
      binFileName: binFileName ?? this.binFileName,
      binBytes: binBytes ?? this.binBytes,
      espMode: espMode ?? this.espMode,
      espBaud: espBaud ?? this.espBaud,
      verifyMd5: verifyMd5 ?? this.verifyMd5,
      espPickError:
          clearEspPickError ? null : (espPickError ?? this.espPickError),
      uf2FileName: clearUf2 ? null : (uf2FileName ?? this.uf2FileName),
      uf2Bytes: clearUf2 ? null : (uf2Bytes ?? this.uf2Bytes),
      uf2Info: clearUf2 ? null : (uf2Info ?? this.uf2Info),
      uf2PickError:
          clearUf2PickError ? null : (uf2PickError ?? this.uf2PickError),
      hexFileName: clearHex ? null : (hexFileName ?? this.hexFileName),
      hexImage: clearHex ? null : (hexImage ?? this.hexImage),
      arduinoProfile: arduinoProfile ?? this.arduinoProfile,
      verifyArduino: verifyArduino ?? this.verifyArduino,
      hexPickError:
          clearHexPickError ? null : (hexPickError ?? this.hexPickError),
    );
  }
}

class FlasherController extends Notifier<FlasherState> {
  SerialService get _serial => ref.read(serialServiceProvider);
  BleService get _ble => ref.read(bleServiceProvider);
  ConnectionController get _connection => ref.read(connectionProvider.notifier);
  TerminalController get _terminal => ref.read(terminalProvider.notifier);
  AppStrings get _s => AppStrings(ref.read(appLanguageProvider));

  @override
  FlasherState build() => const FlasherState();

  void setEspMethod(EspFlashMethod method) {
    state = state.copyWith(espMethod: method);
  }

  void setEspMode(FlashMode mode) {
    state = state.copyWith(espMode: mode);
  }

  void setEspBaud(int baud) {
    state = state.copyWith(espBaud: baud);
  }

  void setVerifyMd5(bool value) {
    state = state.copyWith(verifyMd5: value);
  }

  void setArduinoProfile(ArduinoFlashProfile profile) {
    state = state.copyWith(arduinoProfile: profile);
  }

  void setVerifyArduino(bool value) {
    state = state.copyWith(verifyArduino: value);
  }

  Future<void> pickBinFile() async {
    state = state.copyWith(clearEspPickError: true);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        state = state.copyWith(espPickError: _s.fileEmptyError);
        return;
      }
      final suggestedMode = file.name.toLowerCase().contains('merged')
          ? FlashMode.fullImage
          : state.espMode;
      state = state.copyWith(
        binFileName: file.name,
        binBytes: bytes,
        espMode: suggestedMode,
      );
    } catch (e) {
      state = state.copyWith(espPickError: _s.fileReadError(e));
    }
  }

  Future<void> pickUf2File() async {
    state = state.copyWith(clearUf2PickError: true);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      final info = Uf2Parser.inspect(bytes, isEn: _s.isEn);
      state = state.copyWith(
        uf2FileName: file.name,
        uf2Bytes: bytes,
        uf2Info: info,
      );
    } on Uf2Exception catch (e) {
      state = state.copyWith(clearUf2: true, uf2PickError: e.message);
    } catch (e) {
      state = state.copyWith(uf2PickError: _s.fileReadError(e));
    }
  }

  Future<void> pickHexFile() async {
    state = state.copyWith(clearHexPickError: true);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final file = files.first;
      final raw = await file.readAsBytes();
      final parsed = IntelHexParser.parseBytes(raw, isEn: _s.isEn);
      final suggestedProfile = file.name.toLowerCase().contains('nano_old')
          ? ArduinoFlashProfile.nanoOld
          : state.arduinoProfile;
      state = state.copyWith(
        hexFileName: file.name,
        hexImage: parsed,
        arduinoProfile: suggestedProfile,
      );
    } on IntelHexException catch (e) {
      state = state.copyWith(clearHex: true, hexPickError: e.message);
    } catch (e) {
      state = state.copyWith(hexPickError: _s.fileReadError(e));
    }
  }

  Future<void> flashEsp32() async {
    final bytes = state.binBytes;
    if (bytes == null) return;
    if (state.espMethod == EspFlashMethod.bleOta) {
      await flashEsp32BleOta(image: bytes);
      return;
    }
    await flashEsp32Usb(
      image: bytes,
      mode: state.espMode,
      baud: state.espBaud,
      verifyMd5: state.verifyMd5,
    );
  }

  Future<void> flashEsp32Usb({
    required Uint8List image,
    required FlashMode mode,
    required int baud,
    bool verifyMd5 = true,
  }) async {
    final transport = _serial.transport;
    if (transport == null) {
      state = state.copyWith(error: _s.connectEspUsbFirst);
      return;
    }

    _serial.rawMode = true;
    _connection.beginFlashing();
    state = state.copyWith(
      progress: 0.0,
      stage: _s.flashStartingStage,
      logs: [_s.espFlashStartLog(image.length, _s.flashModeLabel(mode))],
      clearError: true,
    );

    try {
      final flasher = EspFlasher(transport, isEn: _s.isEn);
      await flasher.flash(
        image: image,
        offset: mode.offset,
        targetBaud: baud,
        verifyMd5: verifyMd5,
        usbJtagSerial: _serial.isEspUsbJtag,
        onProgress: _onProgress,
      );
      _terminal.append(LogDirection.sys, _s.espFlashSuccessLog);
    } on EspLoaderException catch (e) {
      state = state.copyWith(
        stage: _s.flashErrorStage,
        error: e.message,
        logs: [...state.logs, 'ERROR: ${e.message}'],
      );
      _terminal.append(LogDirection.err, _s.flashFailedLog(e.message));
    } catch (e) {
      state = state.copyWith(
        stage: _s.flashErrorStage,
        error: '$e',
        logs: [...state.logs, 'ERROR: $e'],
      );
      _terminal.append(LogDirection.err, _s.flashFailedLog(e));
    } finally {
      _serial.rawMode = false;
      _connection.syncAfterFlashing(wasBleOta: false);
    }
  }

  Future<void> flashEsp32BleOta({required Uint8List image}) async {
    if (!_ble.isConnected || !_ble.hasOtaService) {
      state = state.copyWith(error: _s.connectEspBleOtaFirst);
      return;
    }

    final isEn = _s.isEn;
    _ble.otaActive = true;
    _connection.beginFlashing(board: BoardType.esp32);
    state = state.copyWith(
      progress: 0.0,
      stage: _s.bleOtaPreparingStage,
      logs: [_s.bleOtaStartLog(image.length)],
      clearError: true,
    );

    try {
      final link = await _ble.createOtaLink(isEn: isEn);
      final flasher = BleOtaFlasher(link, isEn: isEn);
      await flasher.flash(image: image, onProgress: _onProgress);
      _terminal.append(LogDirection.sys, _s.bleOtaSuccessLog);
    } on BleOtaException catch (e) {
      state = state.copyWith(
        stage: _s.bleOtaErrorStage,
        error: e.message,
        logs: [...state.logs, 'ERROR: ${e.message}'],
      );
      _terminal.append(LogDirection.err, _s.bleOtaFailedLog(e.message));
    } catch (e) {
      state = state.copyWith(
        stage: _s.bleOtaErrorStage,
        error: '$e',
        logs: [...state.logs, 'ERROR: $e'],
      );
      _terminal.append(LogDirection.err, _s.bleOtaFailedLog(e));
    } finally {
      _ble.otaActive = false;
      _connection.syncAfterFlashing(wasBleOta: true);
    }
  }

  Future<void> flashArduinoHex({
    Uint8List? image,
    int? startAddress,
    ArduinoFlashProfile? profile,
    bool? verify,
  }) async {
    final hex = state.hexImage;
    final bytes = image ?? hex?.bytes;
    final address = startAddress ?? hex?.startAddress;
    if (bytes == null || address == null) return;

    final targetProfile = profile ?? state.arduinoProfile;
    final shouldVerify = verify ?? state.verifyArduino;

    final transport = _serial.transport;
    if (transport == null) {
      state = state.copyWith(error: _s.connectArduinoUsbFirst);
      return;
    }

    _serial.rawMode = true;
    _connection.beginFlashing(board: BoardType.arduino);
    state = state.copyWith(
      progress: 0.0,
      stage: _s.arduinoStartingStage,
      logs: [
        _s.arduinoStartLog(
          bytes.length,
          _s.arduinoProfileLabel(targetProfile),
        ),
      ],
      clearError: true,
    );

    try {
      final flasher = Stk500Flasher(transport, isEn: _s.isEn);
      final restoreBaud = ref.read(connectionProvider).baudRate;
      await flasher.flash(
        image: bytes,
        startAddress: address,
        profile: targetProfile,
        verify: shouldVerify,
        restoreBaud: restoreBaud,
        onProgress: _onProgress,
      );
      _terminal.append(LogDirection.sys, _s.arduinoSuccessLog);
    } on Stk500Exception catch (e) {
      state = state.copyWith(
        stage: _s.arduinoErrorStage,
        error: e.message,
        logs: [...state.logs, 'ERROR: ${e.message}'],
      );
      _terminal.append(LogDirection.err, _s.arduinoFailedLog(e.message));
    } catch (e) {
      state = state.copyWith(
        stage: _s.arduinoErrorStage,
        error: '$e',
        logs: [...state.logs, 'ERROR: $e'],
      );
      _terminal.append(LogDirection.err, _s.arduinoFailedLog(e));
    } finally {
      _serial.rawMode = false;
      _connection.syncAfterFlashing(wasBleOta: false);
    }
  }

  Future<void> flashPicoUf2({
    String? fileName,
    Uint8List? bytes,
  }) async {
    final name = fileName ?? state.uf2FileName;
    final data = bytes ?? state.uf2Bytes;
    if (name == null || data == null) return;

    final isEn = _s.isEn;
    _connection.beginFlashing(board: BoardType.pico);
    state = state.copyWith(
      progress: 0.15,
      stage: _s.uf2ValidatingStage,
      logs: [_s.uf2ValidatingLog(name, data.length)],
      clearError: true,
    );

    try {
      final info = Uf2Parser.inspect(data, isEn: isEn);
      state = state.copyWith(
        progress: 0.35,
        stage: _s.uf2SelectDriveStage,
        logs: [
          ...state.logs,
          _s.uf2ValidLog(info.localizedTargetLabel(isEn: isEn), info.blockCount),
          _s.uf2OpeningPickerLog,
        ],
      );

      final result = await PicoUf2Flasher.writeUf2ToSelectedFolder(
        fileName: name,
        bytes: data,
        isEn: isEn,
      );

      if (result.cancelled) {
        state = state.copyWith(
          progress: 0.0,
          stage: _s.uf2CancelledStage,
          logs: [...state.logs, _s.uf2CancelledLog],
        );
        return;
      }

      final rebootNote = _s.uf2RebootNote(result.autoRebooted);
      state = state.copyWith(
        progress: 1.0,
        stage: _s.uf2CopiedStage,
        logs: [
          ...state.logs,
          _s.uf2WrittenLog(result.bytesWritten, result.fileName),
          rebootNote,
        ],
      );
      _terminal.append(LogDirection.sys, _s.uf2SuccessLog);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await _connection.refreshDevices();
    } on Uf2Exception catch (e) {
      state = state.copyWith(
        progress: 0.0,
        stage: _s.uf2InvalidStage,
        error: e.message,
        logs: [...state.logs, 'ERROR: ${e.message}'],
      );
    } on PlatformException catch (e) {
      final msg = e.message ?? _s.uf2CopyErrorFallback;
      state = state.copyWith(
        progress: 0.0,
        stage: _s.uf2ErrorStage,
        error: msg,
        logs: [...state.logs, 'ERROR: $msg'],
      );
    } catch (e) {
      state = state.copyWith(
        progress: 0.0,
        stage: _s.uf2ErrorStage,
        error: '$e',
        logs: [...state.logs, 'ERROR: $e'],
      );
    } finally {
      _connection.syncAfterFlashing(wasBleOta: false);
    }
  }

  void _onProgress(FlashProgress p) {
    final logs = p.logLine == null ? state.logs : [...state.logs, p.logLine!];
    state = state.copyWith(
      progress: p.fraction,
      stage: p.stage,
      logs: logs,
    );
  }
}

final flasherProvider = NotifierProvider<FlasherController, FlasherState>(
  FlasherController.new,
);
