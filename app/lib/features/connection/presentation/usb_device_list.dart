import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/lab_theme.dart';
import '../../../core/transport/usb_serial_service.dart';
import '../../../core/widgets/lab_widgets.dart';
import '../state/connection_controller.dart';

class UsbDeviceList extends ConsumerWidget {
  const UsbDeviceList({
    super.key,
    required this.bauds,
    required this.onOpenFlasher,
  });

  final List<int> bauds;
  final VoidCallback onOpenFlasher;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(connectionProvider);
    final notifier = ref.read(connectionProvider.notifier);
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<BoardType>(
          segments: const [
            ButtonSegment(value: BoardType.esp32, label: Text('ESP32')),
            ButtonSegment(value: BoardType.pico, label: Text('Pico')),
            ButtonSegment(value: BoardType.arduino, label: Text('Arduino')),
          ],
          selected: {state.board},
          onSelectionChanged: (sel) => notifier.selectBoard(sel.first),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text(
              s.baudRateLabel,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: lab.surfaceElevated,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: lab.borderSubtle, width: 1),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  isDense: true,
                  dropdownColor: lab.surfaceElevated,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: lab.textPrimary,
                  ),
                  value: bauds.contains(state.baudRate)
                      ? state.baudRate
                      : SerialService.defaultBaud,
                  items: bauds
                      .map((b) => DropdownMenuItem(value: b, child: Text('$b')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) notifier.setBaudRate(v);
                  },
                ),
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: s.scanAgainTooltip,
              style: IconButton.styleFrom(
                backgroundColor: lab.surfaceElevated,
                side: BorderSide(color: lab.borderSubtle, width: 1),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: Icon(Icons.refresh, size: 18, color: lab.accent),
              onPressed: notifier.refreshDevices,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (state.bootselDevice != null) ...[
          LabCard(
            backgroundColor: lab.warningTint,
            borderColor: lab.warning,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.developer_board, color: lab.warning, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.picoBootselTitle,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: lab.warning,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.bootselDevice!.localizedChipLabel(isEn: s.isEn),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: lab.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: lab.warning,
                    foregroundColor: lab.canvas,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onPressed: () {
                    notifier.selectBoard(BoardType.pico);
                    Navigator.pop(context);
                    onOpenFlasher();
                  },
                  child: Text(s.flashUf2Button),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        LabSectionHeader(
          label: s.detectedPortsHeader(state.devices.length),
        ),
        if (state.devices.isEmpty)
          LabCard(
            backgroundColor: lab.consoleSurface,
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            child: Column(
              children: [
                Icon(Icons.usb_off, size: 36, color: lab.textMuted),
                const SizedBox(height: 8),
                Text(
                  s.noUsbPortsMessage,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          )
        else
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: state.devices.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final device = state.devices[index];
                final isCurrent = state.transport == ConnectionTransport.usb &&
                    state.connectedDevice?.deviceId == device.deviceId;
                final detected = detectBoardType(device);
                final isSharedBridge = device.vid == 0x1A86 ||
                    device.vid == 0x0403 ||
                    device.vid == 0x10C4;
                final targetBoard = isSharedBridge &&
                        (state.board == BoardType.arduino ||
                            state.board == BoardType.esp32)
                    ? state.board
                    : detected;
                final vidHex =
                    (device.vid ?? 0).toRadixString(16).padLeft(4, '0');
                final pidHex =
                    (device.pid ?? 0).toRadixString(16).padLeft(4, '0');

                return LabCard(
                  backgroundColor:
                      isCurrent ? lab.usbTint : lab.surfaceElevated,
                  borderColor: isCurrent ? lab.usb : lab.borderSubtle,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  borderRadius: LabMetrics.radiusSm,
                  child: Row(
                    children: [
                      Icon(
                        isCurrent ? Icons.check_circle : Icons.memory,
                        color: isCurrent ? lab.usb : lab.textSecondary,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              describeDevice(device, isEn: s.isEn),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: lab.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                LabPinBadge(label: '$vidHex:$pidHex'),
                                Text(
                                  '${targetBoard.label} • ${device.manufacturerName ?? device.deviceName}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (isCurrent)
                        Text(
                          s.activeLabel,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: lab.usb,
                          ),
                        )
                      else
                        FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          onPressed: () async {
                            await notifier.connectUsb(
                              device,
                              boardOverride: targetBoard,
                            );
                            if (context.mounted) Navigator.pop(context);
                          },
                          child: Text(s.connect),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
