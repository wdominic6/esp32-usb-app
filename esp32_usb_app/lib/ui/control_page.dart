import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../services/serial_service.dart';
import '../state/app_state.dart';

class ControlPage extends ConsumerWidget {
  const ControlPage({super.key});

  static const _rates = [100, 200, 500, 1000];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appStateProvider);
    final notifier = ref.read(appStateProvider.notifier);
    final enabled = state.status == ConnectionStatus.connected;

    final ledPinLabel = switch (state.board) {
      BoardType.esp32 => 'GPIO2',
      BoardType.pico => 'GP25 / LED',
      BoardType.arduino => 'D13 / LED_BUILTIN',
    };
    final relayPins = switch (state.board) {
      BoardType.esp32 => const ['GPIO26', 'GPIO27'],
      BoardType.pico => const ['GP14', 'GP15'],
      BoardType.arduino => const ['D7', 'D8'],
    };

    final transportLabel = switch (state.transport) {
      ConnectionTransport.usb => 'USB OTG (${state.baudRate} baud)',
      ConnectionTransport.ble =>
        'BLE · ${state.bleProfile?.label ?? "UART"} · MTU ${state.bleMtu}'
            '${state.bleHasOta ? " · OTA lista" : ""}',
      ConnectionTransport.none => 'Sin conexión',
    };

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Estado de ${state.board.label}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text('Transporte: $transportLabel'),
                const SizedBox(height: 4),
                Text(
                  'Chip: ${state.chipName ?? '—'}   •   Firmware: ${state.firmwareVersion ?? '—'}',
                ),
                const SizedBox(height: 4),
                Text('Última respuesta: ${state.lastAck ?? 'Sin respuesta aún'}'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: enabled ? notifier.sendPing : null,
                      icon: const Icon(Icons.network_ping),
                      label: const Text('Ping'),
                    ),
                    OutlinedButton.icon(
                      onPressed: enabled ? notifier.resetDevice : null,
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Reiniciar placa'),
                    ),
                    if (state.board == BoardType.pico)
                      OutlinedButton.icon(
                        onPressed: enabled ? notifier.enterPicoBootsel : null,
                        icon: const Icon(Icons.usb),
                        label: const Text('Entrar a BOOTSEL'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                secondary: Icon(
                  state.ledOn ? Icons.lightbulb : Icons.lightbulb_outline,
                  color: state.ledOn ? Colors.amber.shade700 : null,
                ),
                title: Text('LED integrado ($ledPinLabel)'),
                subtitle: const Text('Envía {"cmd":"led","value":0|1}'),
                value: state.ledOn,
                onChanged: enabled ? notifier.toggleLed : null,
              ),
              const Divider(height: 1),
              for (var i = 0; i < state.relays.length; i++) ...[
                SwitchListTile(
                  secondary: const Icon(Icons.power_settings_new),
                  title: Text(
                    'Relé ${i + 1} (${i < relayPins.length ? relayPins[i] : 'CH${i + 1}'})',
                  ),
                  subtitle: Text('Envía {"cmd":"relay","ch":${i + 1},"value":0|1}'),
                  value: state.relays[i],
                  onChanged: enabled
                      ? (v) => notifier.toggleRelay(i + 1, v)
                      : null,
                ),
                if (i < state.relays.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Telemetría automática'),
                  subtitle: const Text('Recibir JSON de sensores continuamente'),
                  value: state.streaming,
                  onChanged: enabled ? notifier.setStreaming : null,
                ),
                const SizedBox(height: 8),
                const Text('Intervalo de envío (ms):'),
                const SizedBox(height: 8),
                SegmentedButton<int>(
                  segments: _rates
                      .map((ms) => ButtonSegment(value: ms, label: Text('$ms')))
                      .toList(),
                  selected: {
                    _rates.contains(state.rateMs) ? state.rateMs : 200,
                  },
                  onSelectionChanged: enabled
                      ? (s) => notifier.setRate(s.first)
                      : null,
                ),
              ],
            ),
          ),
        ),
        if (state.series.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Últimas lecturas',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: state.series.entries.map((e) {
                      final last = e.value.isEmpty ? 0.0 : e.value.last.y;
                      return Chip(
                        label: Text(
                          '${e.key}: ${last.toStringAsFixed(last == last.roundToDouble() ? 0 : 2)}',
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
