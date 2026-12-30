import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/protocol.dart';
import '../../connection/state/connection_controller.dart';

class DeviceControlState {
  const DeviceControlState({
    this.firmwareVersion,
    this.chipName,
    this.ledOn = false,
    this.relays = const [false, false],
    this.streaming = true,
    this.rateMs = 200,
    this.lastAck,
  });

  final String? firmwareVersion;
  final String? chipName;
  final bool ledOn;
  final List<bool> relays;
  final bool streaming;
  final int rateMs;
  final String? lastAck;

  DeviceControlState copyWith({
    String? firmwareVersion,
    String? chipName,
    bool? ledOn,
    List<bool>? relays,
    bool? streaming,
    int? rateMs,
    String? lastAck,
  }) {
    return DeviceControlState(
      firmwareVersion: firmwareVersion ?? this.firmwareVersion,
      chipName: chipName ?? this.chipName,
      ledOn: ledOn ?? this.ledOn,
      relays: relays ?? this.relays,
      streaming: streaming ?? this.streaming,
      rateMs: rateMs ?? this.rateMs,
      lastAck: lastAck ?? this.lastAck,
    );
  }
}

class DeviceControlController extends Notifier<DeviceControlState> {
  AppStrings get _s => AppStrings(ref.read(appLanguageProvider));

  @override
  DeviceControlState build() {
    final connection = ref.read(connectionProvider.notifier);
    final sub = connection.messages.listen((msg) {
      switch (msg) {
        case Hello():
          handleHello(msg);
        case Ack():
          handleAck(msg);
        case DeviceError():
          handleDeviceError(msg);
        case DataSample():
        case LogLine():
          break;
      }
    });
    ref.onDispose(sub.cancel);
    return const DeviceControlState();
  }

  void handleHello(Hello msg) {
    final relayCount = msg.relayCount > 0 ? msg.relayCount : 2;
    final relays = List<bool>.generate(
      relayCount,
      (i) => i < state.relays.length ? state.relays[i] : false,
    );
    state = state.copyWith(
      firmwareVersion: msg.firmware,
      chipName: msg.chip,
      relays: relays,
      lastAck: _s.helloConnected(msg.chip, msg.firmware),
    );
  }

  void handleAck(Ack msg) {
    state = state.copyWith(lastAck: _s.ackLabel(msg.cmd, msg.ok));
  }

  void handleDeviceError(DeviceError msg) {
    state = state.copyWith(lastAck: 'Error: ${msg.message}');
  }

  Future<void> toggleLed(bool value) async {
    state = state.copyWith(ledOn: value);
    await ref
        .read(connectionProvider.notifier)
        .sendText(Commands.led(value).trim(), appendNewline: true);
  }

  Future<void> toggleRelay(int channel, bool value) async {
    final updated = List<bool>.from(state.relays);
    if (channel >= 1 && channel <= updated.length) {
      updated[channel - 1] = value;
      state = state.copyWith(relays: updated);
    }
    await ref
        .read(connectionProvider.notifier)
        .sendText(Commands.relay(channel, value).trim(), appendNewline: true);
  }

  Future<void> sendPing() => ref
      .read(connectionProvider.notifier)
      .sendText(Commands.ping().trim(), appendNewline: true);

  Future<void> setRate(int ms) async {
    state = state.copyWith(rateMs: ms);
    await ref
        .read(connectionProvider.notifier)
        .sendText(Commands.rate(ms).trim(), appendNewline: true);
  }

  Future<void> setStreaming(bool value) async {
    state = state.copyWith(streaming: value);
    await ref
        .read(connectionProvider.notifier)
        .sendText(Commands.stream(value).trim(), appendNewline: true);
  }
}

final deviceControlProvider =
    NotifierProvider<DeviceControlController, DeviceControlState>(
  DeviceControlController.new,
);
