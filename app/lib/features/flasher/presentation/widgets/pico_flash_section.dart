import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/app_strings.dart';
import '../../../../core/models/board_type.dart';
import '../../../../core/theme/lab_theme.dart';
import '../../../../core/widgets/lab_widgets.dart';
import '../../../connection/state/connection_controller.dart';
import '../../state/flasher_controller.dart';
import 'selected_file_row.dart';

class PicoFlashSection extends ConsumerWidget {
  const PicoFlashSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conn = ref.watch(connectionProvider);
    final connNotifier = ref.read(connectionProvider.notifier);
    final flash = ref.watch(flasherProvider);
    final flashNotifier = ref.read(flasherProvider.notifier);
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;
    final bootsel = conn.bootselDevice;
    final canFlash = flash.uf2Bytes != null && !conn.isFlashing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (conn.transport == ConnectionTransport.ble) ...[
          LabCalloutBanner(
            tone: LabTone.info,
            message: s.picoBleWarning,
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
                      s.stepFirmwareUf2,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (flash.uf2FileName != null && flash.uf2Info != null)
                SelectedFileRow(
                  icon: flash.uf2Info!.isRaspberryPiPico
                      ? Icons.verified
                      : Icons.warning_amber,
                  iconColor:
                      flash.uf2Info!.isRaspberryPiPico ? lab.usb : lab.warning,
                  fileName: flash.uf2FileName!,
                  subtitle: s.uf2Summary(
                    flash.uf2Info!.localizedTargetLabel(isEn: s.isEn),
                    flash.uf2Info!.blockCount,
                    (flash.uf2Bytes!.length / 1024).toStringAsFixed(1),
                  ),
                )
              else
                Text(
                  s.chooseUf2Hint,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (flash.uf2PickError != null) ...[
                const SizedBox(height: 8),
                LabCalloutBanner(
                  tone: LabTone.error,
                  message: flash.uf2PickError!,
                ),
              ],
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: conn.isFlashing ? null : flashNotifier.pickUf2File,
                icon: const Icon(Icons.folder_open, size: 17),
                label: Text(s.chooseUf2File),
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
                      s.stepBootselMode,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: s.rescanTooltip,
                    style: IconButton.styleFrom(
                      backgroundColor: lab.surfaceElevated,
                      minimumSize: const Size(34, 34),
                      maximumSize: const Size(34, 34),
                      padding: EdgeInsets.zero,
                      side: BorderSide(color: lab.borderSubtle, width: 1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: Icon(Icons.refresh, size: 18, color: lab.accent),
                    onPressed:
                        conn.isFlashing ? null : connNotifier.refreshDevices,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (bootsel != null)
                LabCalloutBanner(
                  tone: LabTone.success,
                  icon: Icons.check_circle,
                  message: s.picoBootselDetected(
                    bootsel.localizedChipLabel(isEn: s.isEn),
                  ),
                )
              else
                Text(
                  s.picoBootselInstructions,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (conn.status == ConnectionStatus.connected &&
                  conn.board == BoardType.pico) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: connNotifier.enterPicoBootsel,
                  icon: const Icon(Icons.usb, size: 17),
                  label: Text(s.sendPicoToBootsel),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: canFlash ? flashNotifier.flashPicoUf2 : null,
                  icon: const Icon(Icons.bolt, size: 18),
                  label: Text(
                    conn.isFlashing ? s.copyingUf2 : s.selectDriveAndFlash,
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
