import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/theme/lab_theme.dart';
import '../../../../core/widgets/lab_widgets.dart';
import '../../../connection/state/connection_controller.dart';
import '../../protocols/arduino/stk500_flasher.dart';
import '../../state/flasher_controller.dart';
import 'selected_file_row.dart';

class ArduinoFlashSection extends ConsumerWidget {
  const ArduinoFlashSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conn = ref.watch(connectionProvider);
    final flash = ref.watch(flasherProvider);
    final notifier = ref.read(flasherProvider.notifier);
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;

    final canFlash = conn.status == ConnectionStatus.connected &&
        conn.transport == ConnectionTransport.usb &&
        flash.hexImage != null &&
        !conn.isFlashing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (conn.transport == ConnectionTransport.ble) ...[
          LabCalloutBanner(
            tone: LabTone.info,
            message: s.arduinoBleWarning,
          ),
          const SizedBox(height: 12),
        ],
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
                      s.stepCompiledHex,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (flash.hexFileName != null && flash.hexImage != null)
                SelectedFileRow(
                  icon: Icons.verified,
                  iconColor: lab.usb,
                  fileName: flash.hexFileName!,
                  subtitle: s.hexSummary(
                    flash.hexImage!.bytes.length,
                    (flash.hexImage!.bytes.length / 1024).toStringAsFixed(1),
                    flash.hexImage!.startAddress.toRadixString(16),
                  ),
                )
              else
                Text(
                  s.chooseHexHint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (flash.hexPickError != null) ...[
                const SizedBox(height: 8),
                LabCalloutBanner(
                  tone: LabTone.error,
                  message: flash.hexPickError!,
                ),
              ],
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: conn.isFlashing ? null : notifier.pickHexFile,
                icon: const Icon(Icons.folder_open, size: 17),
                label: Text(s.chooseHexFile),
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
                  const LabStepBadge(step: '02'),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.stepArduinoBootloader,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<ArduinoFlashProfile>(
                initialValue: flash.arduinoProfile,
                dropdownColor: lab.surfaceElevated,
                items: ArduinoFlashProfile.values
                    .map(
                      (p) => DropdownMenuItem(
                        value: p,
                        child: Text(s.arduinoProfileLabel(p)),
                      ),
                    )
                    .toList(),
                onChanged: conn.isFlashing
                    ? null
                    : (v) {
                        if (v != null) notifier.setArduinoProfile(v);
                      },
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.verifyFlashLabel),
                value: flash.verifyArduino,
                onChanged: conn.isFlashing ? null : notifier.setVerifyArduino,
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: canFlash ? notifier.flashArduinoHex : null,
                  icon: const Icon(Icons.bolt, size: 18),
                  label: Text(
                    conn.isFlashing ? s.statusFlashing : s.flashArduino,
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
