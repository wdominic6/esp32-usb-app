import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/lab_theme.dart';
import '../../../../core/widgets/lab_widgets.dart';
import '../../../connection/state/connection_controller.dart';
import '../../protocols/esp32/esp_flasher.dart';
import '../../state/flasher_controller.dart';
import 'selected_file_row.dart';

class Esp32FlashSection extends ConsumerWidget {
  const Esp32FlashSection({super.key});

  static const _flashBauds = [115200, 230400, 460800, 921600];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conn = ref.watch(connectionProvider);
    final flash = ref.watch(flasherProvider);
    final notifier = ref.read(flasherProvider.notifier);
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;

    final canFlashUsb = conn.status == ConnectionStatus.connected &&
        conn.transport == ConnectionTransport.usb &&
        flash.binBytes != null &&
        !conn.isFlashing;
    final canFlashBle = conn.status == ConnectionStatus.connected &&
        conn.transport == ConnectionTransport.ble &&
        conn.bleHasOta &&
        flash.binBytes != null &&
        !flash.isMergedBin &&
        !conn.isFlashing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.espFlashMethodTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              SegmentedButton<EspFlashMethod>(
                segments: [
                  ButtonSegment(
                    value: EspFlashMethod.usbRom,
                    icon: const Icon(Icons.usb, size: 17),
                    label: Text(s.usbOtgRom),
                  ),
                  ButtonSegment(
                    value: EspFlashMethod.bleOta,
                    icon: const Icon(Icons.bluetooth, size: 17),
                    label: Text(s.bleOta),
                  ),
                ],
                selected: {flash.espMethod},
                onSelectionChanged: conn.isFlashing
                    ? null
                    : (sel) => notifier.setEspMethod(sel.first),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const LabStepBadge(step: '01'),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.stepFirmwareBin,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (flash.binFileName != null && flash.binBytes != null)
                SelectedFileRow(
                  icon: Icons.memory,
                  iconColor: lab.accent,
                  fileName: flash.binFileName!,
                  subtitle:
                      '${(flash.binBytes!.length / 1024).toStringAsFixed(1)} KB (${flash.binBytes!.length} bytes)',
                )
              else
                Text(
                  flash.espMethod == EspFlashMethod.bleOta
                      ? s.chooseBinOtaHint
                      : s.noFileSelected,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (flash.espMethod == EspFlashMethod.bleOta &&
                  flash.isMergedBin) ...[
                const SizedBox(height: 10),
                LabCalloutBanner(
                  tone: LabTone.error,
                  message: s.mergedBinOtaWarning,
                ),
              ],
              if (flash.espPickError != null) ...[
                const SizedBox(height: 8),
                LabCalloutBanner(
                  tone: LabTone.error,
                  message: flash.espPickError!,
                ),
              ],
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: conn.isFlashing ? null : notifier.pickBinFile,
                icon: const Icon(Icons.folder_open, size: 17),
                label: Text(s.chooseBinFile),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (flash.espMethod == EspFlashMethod.usbRom)
          LabCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const LabStepBadge(step: '02'),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        s.stepEspRomOptions,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<FlashMode>(
                  segments: FlashMode.values
                      .map(
                        (m) => ButtonSegment(
                          value: m,
                          label: Text(s.flashModeLabel(m)),
                        ),
                      )
                      .toList(),
                  selected: {flash.espMode},
                  onSelectionChanged: conn.isFlashing
                      ? null
                      : (sel) => notifier.setEspMode(sel.first),
                ),
                const SizedBox(height: 8),
                Text(
                  s.flashModeDescription(flash.espMode),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(
                      s.uploadBaudLabel,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(width: 10),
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
                          value: flash.espBaud,
                          items: _flashBauds
                              .map((b) =>
                                  DropdownMenuItem(value: b, child: Text('$b')))
                              .toList(),
                          onChanged: conn.isFlashing
                              ? null
                              : (v) {
                                  if (v != null) notifier.setEspBaud(v);
                                },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.verifyMd5Label),
                  value: flash.verifyMd5,
                  onChanged: conn.isFlashing ? null : notifier.setVerifyMd5,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: canFlashUsb ? notifier.flashEsp32 : null,
                    icon: const Icon(Icons.bolt, size: 18),
                    label: Text(
                      conn.isFlashing ? s.statusFlashing : s.flashEsp32,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          LabCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const LabStepBadge(step: '02'),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        s.stepBleOtaStatus,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (conn.transport == ConnectionTransport.ble && conn.bleHasOta)
                  LabCalloutBanner(
                    tone: LabTone.success,
                    icon: Icons.check_circle,
                    message: s.otaServiceDetected(conn.bleMtu),
                  )
                else
                  LabCalloutBanner(
                    tone: LabTone.warning,
                    message: conn.transport == ConnectionTransport.ble
                        ? s.otaServiceMissing
                        : s.otaConnectHint,
                  ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: canFlashBle ? notifier.flashEsp32 : null,
                    icon: const Icon(Icons.bluetooth_audio, size: 18),
                    label: Text(
                      conn.isFlashing ? s.sendingViaBle : s.flashViaBleOta,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
