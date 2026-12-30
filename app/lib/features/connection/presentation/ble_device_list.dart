import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/lab_theme.dart';
import '../../../core/transport/ble_service.dart';
import '../../../core/widgets/lab_widgets.dart';
import '../state/connection_controller.dart';

class BleDeviceList extends ConsumerWidget {
  const BleDeviceList({super.key});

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
        FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            backgroundColor: lab.bleTint,
            foregroundColor: lab.ble,
            side: BorderSide(color: lab.ble, width: 1),
          ),
          onPressed:
              state.isScanningBle ? notifier.stopBleScan : notifier.startBleScan,
          icon: state.isScanningBle
              ? SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: lab.ble,
                  ),
                )
              : const Icon(Icons.bluetooth_searching, size: 18),
          label: Text(
            state.isScanningBle ? s.stopScan : s.scanBle,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          s.bleCompatibilityNote,
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        LabSectionHeader(
          label: s.nearbyBleHeader(state.bleDevices.length),
        ),
        if (state.bleDevices.isEmpty)
          LabCard(
            backgroundColor: lab.consoleSurface,
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            child: Column(
              children: [
                Icon(Icons.bluetooth, size: 36, color: lab.ble),
                const SizedBox(height: 8),
                Text(
                  state.isScanningBle
                      ? s.scanningBleMessage
                      : s.tapScanBleMessage,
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
              itemCount: state.bleDevices.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final device = state.bleDevices[index];
                final isCurrent = state.transport == ConnectionTransport.ble &&
                    state.connectedBleDevice?.deviceId == device.deviceId;
                final rawName = device.name ?? device.rawName;
                final displayName =
                    (rawName != null && rawName.trim().isNotEmpty)
                        ? rawName.trim()
                        : s.unnamedDevice;
                final isCandidate = BleService.isKnownCandidate(device);
                final rssi = device.rssi;

                return LabCard(
                  backgroundColor:
                      isCurrent ? lab.usbTint : lab.surfaceElevated,
                  borderColor: isCurrent
                      ? lab.usb
                      : (isCandidate
                          ? lab.ble.withValues(alpha: 0.6)
                          : lab.borderSubtle),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  borderRadius: LabMetrics.radiusSm,
                  child: Row(
                    children: [
                      Icon(
                        isCurrent
                            ? Icons.check_circle
                            : (isCandidate
                                ? Icons.bluetooth_connected
                                : Icons.bluetooth),
                        color: isCurrent
                            ? lab.usb
                            : (isCandidate ? lab.ble : lab.textSecondary),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: lab.textPrimary,
                                    ),
                                  ),
                                ),
                                if (isCandidate) ...[
                                  const SizedBox(width: 6),
                                  LabPinBadge(
                                    label: 'LAB',
                                    foreground: lab.ble,
                                    background: lab.bleTint,
                                    borderColor: lab.ble.withValues(alpha: 0.5),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  device.deviceId,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10.5,
                                    color: lab.textMuted,
                                  ),
                                ),
                                if (rssi != null)
                                  LabPinBadge(
                                    label: '$rssi dBm',
                                    foreground: lab.textSecondary,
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
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        )
                      else
                        FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            backgroundColor: lab.bleTint,
                            foregroundColor: lab.ble,
                            side: BorderSide(color: lab.ble, width: 1),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          onPressed: () async {
                            await notifier.connectBle(device);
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
