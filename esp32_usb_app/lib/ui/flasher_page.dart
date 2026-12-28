import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../flasher/esp_flasher.dart';
import '../flasher/intel_hex.dart';
import '../flasher/stk500_flasher.dart';
import '../flasher/uf2_parser.dart';
import '../services/serial_service.dart';
import '../state/app_state.dart';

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

  Future<void> _pickBinFile() async {
    setState(() => _espPickError = null);
    try {
      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        setState(() => _espPickError = 'El archivo seleccionado está vacío.');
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
      setState(() => _espPickError = 'No se pudo leer el archivo: $e');
    }
  }

  Future<void> _pickUf2File() async {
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
      setState(() => _uf2PickError = 'No se pudo leer el archivo: $e');
    }
  }

  Future<void> _pickHexFile() async {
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
      setState(() => _hexPickError = 'No se pudo leer el archivo: $e');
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
    final colors = Theme.of(context).colorScheme;

    final tipText = switch (state.board) {
      BoardType.esp32 => _espMethod == _EspFlashMethod.bleOta
          ? 'Consejo: la OTA por BLE actualiza solo la app (firmware.bin). '
              'La primera vez debes cargar firmware_merged.bin v1.3.0+ por USB OTG '
              'para instalar la tabla de particiones OTA.'
          : 'Consejo: si tu placa con CH340 no entra sola al bootloader, mantén '
              'presionado el botón BOOT al pulsar "Flashear ESP32" y suéltalo cuando '
              'aparezca "Sincronizado con el ROM".',
      BoardType.pico =>
        'Consejo: al copiar el .uf2 en la unidad RPI-RP2 o RP2350, '
            'la Raspberry Pi Pico graba la flash y reinicia sola.',
      BoardType.arduino =>
        'Consejo: los Arduino Nano clones suelen usar "Nano antiguo (57600)" '
            'y los Arduino Uno / Nano nuevos usan "Uno / Nano nuevo (115200)".',
    };

    return ListView(
      padding: const EdgeInsets.all(16),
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
          onSelectionChanged: state.isFlashing
              ? null
              : (s) => notifier.selectBoard(s.first),
        ),
        const SizedBox(height: 12),
        ...switch (state.board) {
          BoardType.esp32 => _buildEspSection(context, state, colors),
          BoardType.pico => _buildPicoSection(context, state, notifier, colors),
          BoardType.arduino => _buildArduinoSection(context, state, colors),
        },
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
                Text(tipText, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildEspSection(
    BuildContext context,
    AppState state,
    ColorScheme colors,
  ) {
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
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Método de flasheo ESP32',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SegmentedButton<_EspFlashMethod>(
                segments: const [
                  ButtonSegment(
                    value: _EspFlashMethod.usbRom,
                    icon: Icon(Icons.usb),
                    label: Text('USB OTG (ROM)'),
                  ),
                  ButtonSegment(
                    value: _EspFlashMethod.bleOta,
                    icon: Icon(Icons.bluetooth),
                    label: Text('BLE OTA'),
                  ),
                ],
                selected: {_espMethod},
                onSelectionChanged: state.isFlashing
                    ? null
                    : (s) => setState(() => _espMethod = s.first),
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
                '1. Archivo de firmware (.bin)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (_binFileName != null && _binBytes != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.memory),
                  title: Text(_binFileName!),
                  subtitle: Text(
                    '${(_binBytes!.length / 1024).toStringAsFixed(1)} KB (${_binBytes!.length} bytes)',
                  ),
                )
              else
                Text(
                  _espMethod == _EspFlashMethod.bleOta
                      ? 'Elige firmware.bin (solo app, NO firmware_merged.bin).'
                      : 'Ningún archivo seleccionado.',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              if (_espMethod == _EspFlashMethod.bleOta && _isMergedBin) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'No uses firmware_merged.bin para BLE OTA. Selecciona firmware.bin '
                    '(el binario de solo aplicación).',
                    style: TextStyle(color: colors.onErrorContainer),
                  ),
                ),
              ],
              if (_espPickError != null) ...[
                const SizedBox(height: 6),
                Text(_espPickError!, style: TextStyle(color: colors.error)),
              ],
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: state.isFlashing ? null : _pickBinFile,
                icon: const Icon(Icons.folder_open),
                label: const Text('Elegir archivo .bin'),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (_espMethod == _EspFlashMethod.usbRom)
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
                  selected: {_espMode},
                  onSelectionChanged: state.isFlashing
                      ? null
                      : (s) => setState(() => _espMode = s.first),
                ),
                const SizedBox(height: 6),
                Text(
                  _espMode == FlashMode.appOnly
                      ? 'Usa firmware.bin. Conserva el bootloader y tabla de particiones existentes.'
                      : 'Usa firmware_merged.bin. Sobrescribe desde 0x0 (bootloader + particiones OTA + app).',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Velocidad de carga: '),
                    const SizedBox(width: 8),
                    DropdownButton<int>(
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
                    onPressed: canFlashUsb ? _startEspFlash : null,
                    icon: const Icon(Icons.bolt),
                    label: Text(
                      state.isFlashing ? 'Flasheando…' : 'Flashear ESP32',
                    ),
                  ),
                ),
              ],
            ),
          ),
        )
      else
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '2. Estado de OTA por BLE',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (state.transport == ConnectionTransport.ble &&
                    state.bleHasOta)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.check_circle,
                      color: Colors.green.shade600,
                    ),
                    title: const Text('Servicio OTA detectado'),
                    subtitle: Text(
                      'MTU negociado: ${state.bleMtu} bytes • listo para enviar firmware.bin',
                    ),
                  )
                else
                  Text(
                    state.transport == ConnectionTransport.ble
                        ? 'El dispositivo BLE conectado no expone el servicio OTA. '
                            'Flashea primero firmware_merged.bin v1.3.0+ por USB OTG.'
                        : 'Conecta tu ESP32 desde la pestaña BLE (en el botón de conexión superior). '
                            'La placa debe tener firmware v1.3.0+ con particiones OTA (min_spiffs).',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: canFlashBle ? _startEspFlash : null,
                    icon: const Icon(Icons.bluetooth_audio),
                    label: Text(
                      state.isFlashing
                          ? 'Enviando por BLE…'
                          : 'Flashear por BLE OTA',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
    ];
  }

  List<Widget> _buildPicoSection(
    BuildContext context,
    AppState state,
    AppController notifier,
    ColorScheme colors,
  ) {
    final bootsel = state.bootselDevice;
    final canFlash = _uf2Bytes != null && !state.isFlashing;

    return [
      if (state.transport == ConnectionTransport.ble)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(Icons.info_outline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Estás conectado por BLE. Puedes enviar la Pico a BOOTSEL abajo, '
                    'pero copiar el archivo .uf2 requiere cable USB OTG.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ),
      if (state.transport == ConnectionTransport.ble) const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '1. Archivo de firmware (.uf2)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (_uf2FileName != null && _uf2Info != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    _uf2Info!.isRaspberryPiPico
                        ? Icons.verified
                        : Icons.warning_amber,
                    color: _uf2Info!.isRaspberryPiPico
                        ? Colors.green.shade600
                        : Colors.orange,
                  ),
                  title: Text(_uf2FileName!),
                  subtitle: Text(
                    '${_uf2Info!.targetLabel}\n'
                    '${_uf2Info!.blockCount} bloques • '
                    '${(_uf2Bytes!.length / 1024).toStringAsFixed(1)} KB',
                  ),
                )
              else
                Text(
                  'Elige un archivo .uf2 (C++ o MicroPython para Pico / Pico W / Pico 2 / Pico 2 W).',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              if (_uf2PickError != null) ...[
                const SizedBox(height: 6),
                Text(_uf2PickError!, style: TextStyle(color: colors.error)),
              ],
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: state.isFlashing ? null : _pickUf2File,
                icon: const Icon(Icons.folder_open),
                label: const Text('Elegir archivo .uf2'),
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
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '2. Modo BOOTSEL (unidad RPI-RP2 / RP2350)',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Volver a detectar',
                    icon: const Icon(Icons.refresh),
                    onPressed: state.isFlashing ? null : notifier.refreshDevices,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (bootsel != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.check_circle, color: Colors.green.shade600),
                  title: const Text('Pico detectada en modo BOOTSEL'),
                  subtitle: Text(bootsel.chipLabel),
                )
              else
                Text(
                  'Mantén presionado el botón BOOTSEL de la Pico mientras la conectas '
                  'al teléfono por USB OTG (o usa el botón de abajo si ya está conectada).',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (state.status == ConnectionStatus.connected &&
                  state.board == BoardType.pico) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: notifier.enterPicoBootsel,
                  icon: const Icon(Icons.usb),
                  label: const Text('Enviar Pico conectada a BOOTSEL'),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: canFlash ? _startPicoFlash : null,
                  icon: const Icon(Icons.bolt),
                  label: Text(
                    state.isFlashing
                        ? 'Copiando UF2…'
                        : 'Seleccionar RPI-RP2 / RP2350 y flashear',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildArduinoSection(
    BuildContext context,
    AppState state,
    ColorScheme colors,
  ) {
    final canFlash = state.status == ConnectionStatus.connected &&
        state.transport == ConnectionTransport.usb &&
        _hexImage != null &&
        !state.isFlashing;

    return [
      if (state.transport == ConnectionTransport.ble)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Icon(Icons.info_outline),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Flashear archivos .hex en Arduino Uno/Nano requiere conexión por cable USB OTG.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        ),
      if (state.transport == ConnectionTransport.ble) const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '1. Sketch compilado (.hex)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (_hexFileName != null && _hexImage != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.verified, color: Colors.green.shade600),
                  title: Text(_hexFileName!),
                  subtitle: Text(
                    'Intel HEX válido • ${_hexImage!.bytes.length} bytes '
                    '(${(_hexImage!.bytes.length / 1024).toStringAsFixed(1)} KB) '
                    'en 0x${_hexImage!.startAddress.toRadixString(16)}',
                  ),
                )
              else
                Text(
                  'Elige un archivo Intel HEX (.hex) para Arduino Uno o Nano (ATmega328P).',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              if (_hexPickError != null) ...[
                const SizedBox(height: 6),
                Text(_hexPickError!, style: TextStyle(color: colors.error)),
              ],
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: state.isFlashing ? null : _pickHexFile,
                icon: const Icon(Icons.folder_open),
                label: const Text('Elegir archivo .hex'),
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
                '2. Bootloader Arduino (STK500v1)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<ArduinoFlashProfile>(
                initialValue: _arduinoProfile,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: ArduinoFlashProfile.values
                    .map(
                      (p) => DropdownMenuItem(value: p, child: Text(p.label)),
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
                title: const Text('Verificar flash después de escribir'),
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
                  icon: const Icon(Icons.bolt),
                  label: Text(
                    state.isFlashing ? 'Flasheando…' : 'Flashear Arduino',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ];
  }
}
