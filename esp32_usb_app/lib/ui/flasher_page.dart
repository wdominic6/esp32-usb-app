import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../flasher/esp_flasher.dart';
import '../state/app_state.dart';

class FlasherPage extends ConsumerStatefulWidget {
  const FlasherPage({super.key});

  @override
  ConsumerState<FlasherPage> createState() => _FlasherPageState();
}

class _FlasherPageState extends ConsumerState<FlasherPage> {
  String? _fileName;
  Uint8List? _fileBytes;
  FlashMode _mode = FlashMode.appOnly;
  int _baud = 460800;
  bool _verifyMd5 = true;
  String? _pickError;

  static const _flashBauds = [115200, 230400, 460800, 921600];

  Future<void> _pickFile() async {
    setState(() => _pickError = null);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        setState(() => _pickError = 'El archivo seleccionado está vacío.');
        return;
      }
      final suggestedMode = file.name.toLowerCase().contains('merged')
          ? FlashMode.fullImage
          : _mode;
      setState(() {
        _fileName = file.name;
        _fileBytes = bytes;
        _mode = suggestedMode;
      });
    } catch (e) {
      setState(() => _pickError = 'No se pudo leer el archivo: $e');
    }
  }

  Future<void> _startFlash() async {
    final bytes = _fileBytes;
    if (bytes == null) return;
    await ref.read(appStateProvider.notifier).flashFirmware(
          image: bytes,
          mode: _mode,
          baud: _baud,
          verifyMd5: _verifyMd5,
        );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appStateProvider);
    final colors = Theme.of(context).colorScheme;
    final canFlash = state.status == ConnectionStatus.connected &&
        _fileBytes != null &&
        !state.isFlashing;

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
                  '1. Archivo de firmware (.bin)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_fileName != null && _fileBytes != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.memory),
                    title: Text(_fileName!),
                    subtitle: Text(
                      '${(_fileBytes!.length / 1024).toStringAsFixed(1)} KB (${_fileBytes!.length} bytes)',
                    ),
                  )
                else
                  Text(
                    'Ningún archivo seleccionado.',
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                if (_pickError != null) ...[
                  const SizedBox(height: 6),
                  Text(_pickError!, style: TextStyle(color: colors.error)),
                ],
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: state.isFlashing ? null : _pickFile,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Elegir archivo .bin'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '2. Opciones de flasheo (ESP32 ROM)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                SegmentedButton<FlashMode>(
                  segments: FlashMode.values
                      .map((m) => ButtonSegment(value: m, label: Text(m.label)))
                      .toList(),
                  selected: {_mode},
                  onSelectionChanged: state.isFlashing
                      ? null
                      : (s) => setState(() => _mode = s.first),
                ),
                const SizedBox(height: 6),
                Text(
                  _mode == FlashMode.appOnly
                      ? 'Usa firmware.bin. Conserva el bootloader y tabla de particiones existentes.'
                      : 'Usa firmware_merged.bin. Sobrescribe desde 0x0 (bootloader + particiones + app).',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Velocidad de carga: '),
                    const SizedBox(width: 8),
                    DropdownButton<int>(
                      value: _baud,
                      items: _flashBauds
                          .map((b) =>
                              DropdownMenuItem(value: b, child: Text('$b')))
                          .toList(),
                      onChanged: state.isFlashing
                          ? null
                          : (v) {
                              if (v != null) setState(() => _baud = v);
                            },
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Verificar MD5 después de escribir'),
                  value: _verifyMd5,
                  onChanged: state.isFlashing
                      ? null
                      : (v) => setState(() => _verifyMd5 = v),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: canFlash ? _startFlash : null,
                    icon: const Icon(Icons.bolt),
                    label: Text(
                      state.isFlashing ? 'Flasheando…' : 'Flashear ESP32',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.flashStage,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: state.isFlashing
                      ? (state.flashProgress > 0 ? state.flashProgress : null)
                      : state.flashProgress,
                ),
                if (state.flashError != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      state.flashError!,
                      style: TextStyle(color: colors.onErrorContainer),
                    ),
                  ),
                ],
                if (state.flashLogs.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 200),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLowest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SingleChildScrollView(
                      reverse: true,
                      child: SelectableText(
                        state.flashLogs.join('\n'),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  'Consejo: si tu placa con CH340 no entra sola al bootloader, mantén '
                  'presionado el botón BOOT al pulsar "Flashear ESP32" y suéltalo cuando '
                  'aparezca "Sincronizado con el ROM".',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
