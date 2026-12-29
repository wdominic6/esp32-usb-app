import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/serial_service.dart';
import '../state/app_state.dart';
import '../theme/lab_theme.dart';
import 'widgets/lab_widgets.dart';

class ControlPage extends ConsumerWidget {
  const ControlPage({super.key});

  static const _rates = [100, 200, 500, 1000];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appStateProvider);
    final notifier = ref.read(appStateProvider.notifier);
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;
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

    final (transportLabel, trFg, trBg, trIcon) = switch (state.transport) {
      ConnectionTransport.usb => (
          s.transportUsb(state.baudRate),
          lab.usb,
          lab.usbTint,
          Icons.usb,
        ),
      ConnectionTransport.ble => (
          s.transportBle(state.bleMtu, state.bleHasOta),
          lab.ble,
          lab.bleTint,
          Icons.bluetooth_connected,
        ),
      ConnectionTransport.none => (
          s.transportDisconnected,
          lab.textMuted,
          lab.surfaceElevated,
          Icons.usb_off,
        ),
    };

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        LabSectionHeader(
          label: s.sectionBoardStatus,
          icon: Icons.developer_board,
        ),
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.boardStatusTitle(state.board.label),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  LabStatusPill(
                    label: transportLabel,
                    icon: trIcon,
                    foreground: trFg,
                    background: trBg,
                    borderColor: trFg.withValues(alpha: 0.65),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: LabMetricCell(
                      label: s.metricChip,
                      value: state.chipName ?? '—',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: LabMetricCell(
                      label: s.metricFirmware,
                      value: state.firmwareVersion ?? '—',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: lab.consoleSurface,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: lab.borderSubtle, width: 1),
                ),
                child: Row(
                  children: [
                    Text(
                      'ACK',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: state.lastAck != null ? lab.usb : lab.textMuted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        state.lastAck ?? s.noResponseYet,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          color: lab.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: enabled ? notifier.sendPing : null,
                    icon: const Icon(Icons.network_ping, size: 17),
                    label: Text(s.ping),
                  ),
                  OutlinedButton.icon(
                    onPressed: enabled ? notifier.resetDevice : null,
                    icon: const Icon(Icons.restart_alt, size: 17),
                    label: Text(s.resetBoardTooltip),
                  ),
                  if (state.board == BoardType.pico)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: enabled ? lab.warning : lab.textMuted,
                        side: BorderSide(
                          color: enabled ? lab.warning : lab.borderSubtle,
                          width: 1,
                        ),
                      ),
                      onPressed: enabled ? notifier.enterPicoBootsel : null,
                      icon: const Icon(Icons.usb, size: 17),
                      label: Text(s.enterBootsel),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LabSectionHeader(
          label: s.sectionGpio,
          icon: Icons.toggle_on_outlined,
        ),
        LabCard(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            children: [
              _ActuatorTile(
                icon: state.ledOn ? Icons.lightbulb : Icons.lightbulb_outline,
                title: s.onboardLed,
                pinLabel: ledPinLabel,
                commandHint:
                    s.sendsCommand('{"cmd":"led","value":${state.ledOn ? 1 : 0}}'),
                value: state.ledOn,
                activeColor: lab.warning,
                activeTint: lab.warningTint,
                enabled: enabled,
                onChanged: notifier.toggleLed,
              ),
              const Divider(height: 1),
              for (var i = 0; i < state.relays.length; i++) ...[
                _ActuatorTile(
                  icon: Icons.power_settings_new,
                  title: s.relayChannel(i + 1),
                  pinLabel: i < relayPins.length ? relayPins[i] : 'CH${i + 1}',
                  commandHint: s.sendsCommand(
                    '{"cmd":"relay","ch":${i + 1},"value":${state.relays[i] ? 1 : 0}}',
                  ),
                  value: state.relays[i],
                  activeColor: lab.usb,
                  activeTint: lab.usbTint,
                  enabled: enabled,
                  onChanged: (v) => notifier.toggleRelay(i + 1, v),
                ),
                if (i < state.relays.length - 1) const Divider(height: 1),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        LabSectionHeader(
          label: s.sectionTelemetry,
          icon: Icons.speed,
        ),
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.autoTelemetryTitle,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.autoTelemetrySubtitle,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: state.streaming,
                    onChanged: enabled ? notifier.setStreaming : null,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                s.sendIntervalLabel,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                segments: _rates
                    .map((ms) => ButtonSegment(value: ms, label: Text('$ms')))
                    .toList(),
                selected: {
                  _rates.contains(state.rateMs) ? state.rateMs : 200,
                },
                onSelectionChanged:
                    enabled ? (sel) => notifier.setRate(sel.first) : null,
              ),
            ],
          ),
        ),
        if (state.series.isNotEmpty) ...[
          const SizedBox(height: 14),
          LabSectionHeader(
            label: s.sectionLatestReadings,
            icon: Icons.sensors,
          ),
          LabCard(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < state.series.entries.length; i++)
                  Builder(
                    builder: (context) {
                      final e = state.series.entries.elementAt(i);
                      final color = lab.chartPalette[i % lab.chartPalette.length];
                      final last = e.value.isEmpty ? 0.0 : e.value.last.y;
                      final formatted = last.toStringAsFixed(
                        last == last.roundToDouble() ? 0 : 2,
                      );
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: lab.surfaceElevated,
                          borderRadius:
                              BorderRadius.circular(LabMetrics.radiusFull),
                          border: Border.all(
                            color: color.withValues(alpha: 0.6),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${e.key}: ',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: lab.textSecondary,
                              ),
                            ),
                            Text(
                              formatted,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: color,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ActuatorTile extends StatelessWidget {
  const _ActuatorTile({
    required this.icon,
    required this.title,
    required this.pinLabel,
    required this.commandHint,
    required this.value,
    required this.activeColor,
    required this.activeTint,
    required this.enabled,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String pinLabel;
  final String commandHint;
  final bool value;
  final Color activeColor;
  final Color activeTint;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: value ? activeTint : lab.surfaceElevated,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: value ? activeColor : lab.borderSubtle,
                width: 1,
              ),
              boxShadow: value
                  ? [
                      BoxShadow(
                        color: activeColor.withValues(alpha: 0.25),
                        blurRadius: 10,
                      ),
                    ]
                  : null,
            ),
            child: Icon(
              icon,
              size: 20,
              color: value ? activeColor : lab.textMuted,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    LabPinBadge(label: pinLabel),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  commandHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: lab.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(
            value: value,
            activeTrackColor: activeColor,
            activeThumbColor: Theme.of(context).brightness == Brightness.dark
                ? lab.canvas
                : Colors.white,
            onChanged: enabled ? onChanged : null,
          ),
        ],
      ),
    );
  }
}
