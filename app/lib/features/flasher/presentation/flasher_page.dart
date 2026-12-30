import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/models/board_type.dart';
import '../../../core/theme/lab_theme.dart';
import '../../../core/widgets/lab_widgets.dart';
import '../../connection/state/connection_controller.dart';
import '../state/flasher_controller.dart';
import 'widgets/arduino_flash_section.dart';
import 'widgets/esp32_flash_section.dart';
import 'widgets/pico_flash_section.dart';

class FlasherPage extends ConsumerWidget {
  const FlasherPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final board = ref.watch(connectionProvider.select((s) => s.board));
    final isFlashing = ref.watch(connectionProvider.select((s) => s.isFlashing));
    final connNotifier = ref.read(connectionProvider.notifier);
    final flash = ref.watch(flasherProvider);
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;

    final pct = (flash.progress.clamp(0.0, 1.0) * 100).round();
    final stageLabel = flash.stage.isEmpty ? s.flashReady : flash.stage;

    final tipText = switch (board) {
      BoardType.esp32 => flash.espMethod == EspFlashMethod.bleOta
          ? s.tipEspBleOta
          : s.tipEspUsbRom,
      BoardType.pico => s.tipPico,
      BoardType.arduino => s.tipArduino,
    };

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        SegmentedButton<BoardType>(
          segments: const [
            ButtonSegment(
              value: BoardType.esp32,
              label: Text('ESP32 (.bin)'),
            ),
            ButtonSegment(
              value: BoardType.pico,
              label: Text('Pico (.uf2)'),
            ),
            ButtonSegment(
              value: BoardType.arduino,
              label: Text('Arduino (.hex)'),
            ),
          ],
          selected: {board},
          onSelectionChanged: isFlashing
              ? null
              : (sel) => connNotifier.selectBoard(sel.first),
        ),
        const SizedBox(height: 12),
        switch (board) {
          BoardType.esp32 => const Esp32FlashSection(),
          BoardType.pico => const PicoFlashSection(),
          BoardType.arduino => const ArduinoFlashSection(),
        },
        const SizedBox(height: 14),
        LabSectionHeader(
          label: s.sectionProgressConsole,
          icon: Icons.terminal,
        ),
        LabCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      stageLabel,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  LabPinBadge(
                    label: '$pct%',
                    foreground: isFlashing
                        ? lab.warning
                        : (pct == 100 ? lab.usb : lab.textSecondary),
                    background: isFlashing
                        ? lab.warningTint
                        : (pct == 100 ? lab.usbTint : lab.surfaceElevated),
                    borderColor: isFlashing
                        ? lab.warning
                        : (pct == 100 ? lab.usb : lab.borderSubtle),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(LabMetrics.radiusFull),
                child: LinearProgressIndicator(
                  minHeight: 8,
                  backgroundColor: lab.surfaceElevated,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    flash.error != null
                        ? lab.error
                        : (pct == 100 ? lab.usb : lab.accent),
                  ),
                  value: isFlashing
                      ? (flash.progress > 0 ? flash.progress : null)
                      : flash.progress,
                ),
              ),
              if (flash.error != null) ...[
                const SizedBox(height: 10),
                LabCalloutBanner(
                  tone: LabTone.error,
                  message: flash.error!,
                ),
              ],
              if (flash.logs.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 200),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: lab.consoleSurface,
                    borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
                    border: Border.all(color: lab.borderSubtle, width: 1),
                  ),
                  child: SingleChildScrollView(
                    reverse: true,
                    child: SelectableText(
                      flash.logs.join('\n'),
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11.5,
                        height: 1.4,
                        color: lab.textPrimary,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              LabCalloutBanner(
                tone: LabTone.info,
                icon: Icons.tips_and_updates_outlined,
                message: tipText,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
