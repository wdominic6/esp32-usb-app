import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../flasher/esp_flasher.dart';
import '../flasher/intel_hex.dart';
import '../flasher/stk500_flasher.dart';
import '../flasher/uf2_parser.dart';
import '../l10n/app_strings.dart';
import '../services/serial_service.dart';
import '../state/app_state.dart';
import '../theme/lab_theme.dart';
import 'widgets/lab_widgets.dart';

enum _EspFlashMethod { usbRom, bleOta }

class FlasherPage extends ConsumerStatefulWidget {
  const FlasherPage({super.key});

  @override
  ConsumerState<FlasherPage> createState() => _FlasherPageState();
}

class _FlasherPageState extends ConsumerState<FlasherPage> {
  // ESP32 (.bin)
  _EspFlashMethod _espMethod = _EspFlashMethod.usbRom;
  String? _binFileName;
  Uint8List? _binBytes;
  FlashMode _espMode = FlashMode.appOnly;
  int _espBaud = 460800;
  bool _verifyMd5 = true;
  String? _espPickError;

  // Raspberry Pi Pico (.uf2)
  String? _uf2FileName;
  Uint8List? _uf2Bytes;
  Uf2Info? _uf2Info;
  String? _uf2PickError;

  // Arduino Uno / Nano (.hex)
  String? _hexFileName;
  IntelHexImage? _hexImage;
  ArduinoFlashProfile _arduinoProfile = ArduinoFlashProfile.unoOrNanoNew;
  bool _verifyArduino = true;
  String? _hexPickError;

  static const _flashBauds = [115200, 230400, 460800, 921600];

  bool get _isMergedBin =>
      (_binFileName ?? '').toLowerCase().contains('merged');

  Future<void> _pickBinFile(AppStrings s) async {
    setState(() => _espPickError = null);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        setState(() => _espPickError = s.fileEmptyError);
        return;
      }
      final suggestedMode = file.name.toLowerCase().contains('merged')
          ? FlashMode.fullImage
          : _espMode;
      setState(() {
        _binFileName = file.name;
        _binBytes = bytes;
        _espMode = suggestedMode;
      });
    } catch (e) {
      setState(() => _espPickError = s.fileReadError(e));
    }
  }

  Future<void> _pickUf2File(AppStrings s) async {
    setState(() => _uf2PickError = null);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      final info = Uf2Parser.inspect(bytes);
      setState(() {
        _uf2FileName = file.name;
        _uf2Bytes = bytes;
        _uf2Info = info;
      });
    } on Uf2Exception catch (e) {
      setState(() {
        _uf2FileName = null;
        _uf2Bytes = null;
        _uf2Info = null;
        _uf2PickError = e.message;
      });
    } catch (e) {
      setState(() => _uf2PickError = s.fileReadError(e));
    }
  }

  Future<void> _pickHexFile(AppStrings s) async {
    setState(() => _hexPickError = null);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final file = files.first;
      final raw = await file.readAsBytes();
      final parsed = IntelHexParser.parseBytes(raw);
      final suggestedProfile = file.name.toLowerCase().contains('nano_old')
          ? ArduinoFlashProfile.nanoOld
          : _arduinoProfile;
      setState(() {
        _hexFileName = file.name;
        _hexImage = parsed;
        _arduinoProfile = suggestedProfile;
      });
    } on IntelHexException catch (e) {
      setState(() {
        _hexFileName = null;
        _hexImage = null;
        _hexPickError = e.message;
      });
    } catch (e) {
      setState(() => _hexPickError = s.fileReadError(e));
    }
  }

  Future<void> _startEspFlash() async {
    final bytes = _binBytes;
    if (bytes == null) return;
    if (_espMethod == _EspFlashMethod.bleOta) {
      await ref.read(appStateProvider.notifier).flashEsp32BleOta(image: bytes);
      return;
    }
    await ref.read(appStateProvider.notifier).flashFirmware(
          image: bytes,
          mode: _espMode,
          baud: _espBaud,
          verifyMd5: _verifyMd5,
        );
  }

  Future<void> _startPicoFlash() async {
    final bytes = _uf2Bytes;
    final name = _uf2FileName;
    if (bytes == null || name == null) return;
    await ref.read(appStateProvider.notifier).flashPicoUf2(
          fileName: name,
          bytes: bytes,
        );
  }

  Future<void> _startArduinoFlash() async {
    final img = _hexImage;
    if (img == null) return;
    await ref.read(appStateProvider.notifier).flashArduinoHex(
          image: img.bytes,
          startAddress: img.startAddress,
          profile: _arduinoProfile,
          verify: _verifyArduino,
        );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appStateProvider);
    final notifier = ref.read(appStateProvider.notifier);
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;
    final pct = (state.flashProgress.clamp(0.0, 1.0) * 100).round();
    final stageLabel =
        state.flashStage.isEmpty ? s.flashReady : state.flashStage;

    final tipText = switch (state.board) {
      BoardType.esp32 => _espMethod == _EspFlashMethod.bleOta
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
          selected: {state.board},
          onSelectionChanged:
              state.isFlashing ? null : (sel) => notifier.selectBoard(sel.first),
        ),
        const SizedBox(height: 12),
        ...switch (state.board) {
          BoardType.esp32 => _buildEspSection(context, state, s),
          BoardType.pico => _buildPicoSection(context, state, notifier, s),
          BoardType.arduino => _buildArduinoSection(context, state, s),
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
                    foreground: state.isFlashing
                        ? lab.warning
                        : (pct == 100 ? lab.usb : lab.textSecondary),
                    background: state.isFlashing
                        ? lab.warningTint
                        : (pct == 100 ? lab.usbTint : lab.surfaceElevated),
                    borderColor: state.isFlashing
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
                    state.flashError != null
                        ? lab.error
                        : (pct == 100 ? lab.usb : lab.accent),
                  ),
                  value: state.isFlashing
                      ? (state.flashProgress > 0 ? state.flashProgress : null)
                      : state.flashProgress,
                ),
              ),
              if (state.flashError != null) ...[
                const SizedBox(height: 10),
                LabCalloutBanner(
                  tone: LabTone.error,
                  message: state.flashError!,
                ),
              ],
              if (state.flashLogs.isNotEmpty) ...[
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
                      state.flashLogs.join('\n'),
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

  List<Widget> _buildEspSection(
    BuildContext context,
    AppState state,
    AppStrings s,
  ) {
    final lab = context.lab;
    final canFlashUsb = state.status == ConnectionStatus.connected &&
        state.transport == ConnectionTransport.usb &&
        _binBytes != null &&
        !state.isFlashing;
    final canFlashBle = state.status == ConnectionStatus.connected &&
        state.transport == ConnectionTransport.ble &&
        state.bleHasOta &&
        _binBytes != null &&
        !_isMergedBin &&
        !state.isFlashing;

    return [
      LabCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.espFlashMethodTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            SegmentedButton<_EspFlashMethod>(
              segments: [
                ButtonSegment(
                  value: _EspFlashMethod.usbRom,
                  icon: const Icon(Icons.usb, size: 17),
                  label: Text(s.usbOtgRom),
                ),
                ButtonSegment(
                  value: _EspFlashMethod.bleOta,
                  icon: const Icon(Icons.bluetooth, size: 17),
                  label: Text(s.bleOta),
                ),
              ],
              selected: {_espMethod},
              onSelectionChanged: state.isFlashing
                  ? null
                  : (sel) => setState(() => _espMethod = sel.first),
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
            if (_binFileName != null && _binBytes != null)
              _SelectedFileRow(
                icon: Icons.memory,
                iconColor: lab.accent,
                fileName: _binFileName!,
                subtitle:
                    '${(_binBytes!.length / 1024).toStringAsFixed(1)} KB (${_binBytes!.length} bytes)',
              )
            else
              Text(
                _espMethod == _EspFlashMethod.bleOta
                    ? s.chooseBinOtaHint
                    : s.noFileSelected,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (_espMethod == _EspFlashMethod.bleOta && _isMergedBin) ...[
              const SizedBox(height: 10),
              LabCalloutBanner(
                tone: LabTone.error,
                message: s.mergedBinOtaWarning,
              ),
            ],
            if (_espPickError != null) ...[
              const SizedBox(height: 8),
              LabCalloutBanner(tone: LabTone.error, message: _espPickError!),
            ],
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: state.isFlashing ? null : () => _pickBinFile(s),
              icon: const Icon(Icons.folder_open, size: 17),
              label: Text(s.chooseBinFile),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (_espMethod == _EspFlashMethod.usbRom)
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
                selected: {_espMode},
                onSelectionChanged: state.isFlashing
                    ? null
                    : (sel) => setState(() => _espMode = sel.first),
              ),
              const SizedBox(height: 8),
              Text(
                s.flashModeDescription(_espMode),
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
                        value: _espBaud,
                        items: _flashBauds
                            .map((b) =>
                                DropdownMenuItem(value: b, child: Text('$b')))
                            .toList(),
                        onChanged: state.isFlashing
                            ? null
                            : (v) {
                                if (v != null) setState(() => _espBaud = v);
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
                value: _verifyMd5,
                onChanged: state.isFlashing
                    ? null
                    : (v) => setState(() => _verifyMd5 = v),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: canFlashUsb ? _startEspFlash : null,
                  icon: const Icon(Icons.bolt, size: 18),
                  label: Text(
                    state.isFlashing ? s.statusFlashing : s.flashEsp32,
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
              if (state.transport == ConnectionTransport.ble && state.bleHasOta)
                LabCalloutBanner(
                  tone: LabTone.success,
                  icon: Icons.check_circle,
                  message: s.otaServiceDetected(state.bleMtu),
                )
              else
                LabCalloutBanner(
                  tone: LabTone.warning,
                  message: state.transport == ConnectionTransport.ble
                      ? s.otaServiceMissing
                      : s.otaConnectHint,
                ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: canFlashBle ? _startEspFlash : null,
                  icon: const Icon(Icons.bluetooth_audio, size: 18),
                  label: Text(
                    state.isFlashing ? s.sendingViaBle : s.flashViaBleOta,
                  ),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _buildPicoSection(
    BuildContext context,
    AppState state,
    AppController notifier,
    AppStrings s,
  ) {
    final lab = context.lab;
    final bootsel = state.bootselDevice;
    final canFlash = _uf2Bytes != null && !state.isFlashing;

    return [
      if (state.transport == ConnectionTransport.ble) ...[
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
            if (_uf2FileName != null && _uf2Info != null)
              _SelectedFileRow(
                icon: _uf2Info!.isRaspberryPiPico
                    ? Icons.verified
                    : Icons.warning_amber,
                iconColor:
                    _uf2Info!.isRaspberryPiPico ? lab.usb : lab.warning,
                fileName: _uf2FileName!,
                subtitle: s.uf2Summary(
                  _uf2Info!.targetLabel,
                  _uf2Info!.blockCount,
                  (_uf2Bytes!.length / 1024).toStringAsFixed(1),
                ),
              )
            else
              Text(
                s.chooseUf2Hint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (_uf2PickError != null) ...[
              const SizedBox(height: 8),
              LabCalloutBanner(tone: LabTone.error, message: _uf2PickError!),
            ],
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: state.isFlashing ? null : () => _pickUf2File(s),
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
                  onPressed: state.isFlashing ? null : notifier.refreshDevices,
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (bootsel != null)
              LabCalloutBanner(
                tone: LabTone.success,
                icon: Icons.check_circle,
                message: s.picoBootselDetected(bootsel.chipLabel),
              )
            else
              Text(
                s.picoBootselInstructions,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (state.status == ConnectionStatus.connected &&
                state.board == BoardType.pico) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: notifier.enterPicoBootsel,
                icon: const Icon(Icons.usb, size: 17),
                label: Text(s.sendPicoToBootsel),
              ),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: canFlash ? _startPicoFlash : null,
                icon: const Icon(Icons.bolt, size: 18),
                label: Text(
                  state.isFlashing ? s.copyingUf2 : s.selectDriveAndFlash,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildArduinoSection(
    BuildContext context,
    AppState state,
    AppStrings s,
  ) {
    final lab = context.lab;
    final canFlash = state.status == ConnectionStatus.connected &&
        state.transport == ConnectionTransport.usb &&
        _hexImage != null &&
        !state.isFlashing;

    return [
      if (state.transport == ConnectionTransport.ble) ...[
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
            if (_hexFileName != null && _hexImage != null)
              _SelectedFileRow(
                icon: Icons.verified,
                iconColor: lab.usb,
                fileName: _hexFileName!,
                subtitle: s.hexSummary(
                  _hexImage!.bytes.length,
                  (_hexImage!.bytes.length / 1024).toStringAsFixed(1),
                  _hexImage!.startAddress.toRadixString(16),
                ),
              )
            else
              Text(
                s.chooseHexHint,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (_hexPickError != null) ...[
              const SizedBox(height: 8),
              LabCalloutBanner(tone: LabTone.error, message: _hexPickError!),
            ],
            const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: state.isFlashing ? null : () => _pickHexFile(s),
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
              initialValue: _arduinoProfile,
              dropdownColor: lab.surfaceElevated,
              items: ArduinoFlashProfile.values
                  .map(
                    (p) => DropdownMenuItem(
                      value: p,
                      child: Text(s.arduinoProfileLabel(p)),
                    ),
                  )
                  .toList(),
              onChanged: state.isFlashing
                  ? null
                  : (v) {
                      if (v != null) setState(() => _arduinoProfile = v);
                    },
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.verifyFlashLabel),
              value: _verifyArduino,
              onChanged: state.isFlashing
                  ? null
                  : (v) => setState(() => _verifyArduino = v),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: canFlash ? _startArduinoFlash : null,
                icon: const Icon(Icons.bolt, size: 18),
                label: Text(
                  state.isFlashing ? s.statusFlashing : s.flashArduino,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }
}

class _SelectedFileRow extends StatelessWidget {
  const _SelectedFileRow({
    required this.icon,
    required this.iconColor,
    required this.fileName,
    required this.subtitle,
  });

  final IconData icon;
  final Color iconColor;
  final String fileName;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: lab.surfaceElevated,
        borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
        border: Border.all(color: lab.borderSubtle, width: 1),
      ),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileName,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: lab.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: lab.textSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
