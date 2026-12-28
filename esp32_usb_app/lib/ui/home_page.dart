import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../services/ble_service.dart';
import '../services/serial_service.dart';
import '../state/app_state.dart';
import 'charts_page.dart';
import 'control_page.dart';
import 'flasher_page.dart';
import 'terminal_page.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  int _tab = 0;

  static const _bauds = [9600, 57600, 115200, 230400, 460800];

  void _openDeviceSheet() {
    ref.read(appStateProvider.notifier).refreshDevices();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _DevicePickerSheet(
        bauds: _bauds,
        onOpenFlasher: () => setState(() => _tab = 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appStateProvider);
    final colors = Theme.of(context).colorScheme;

    final boardLabel = switch (state.board) {
      BoardType.esp32 => 'ESP32',
      BoardType.pico => 'Pico',
      BoardType.arduino => 'Arduino',
    };

    final (statusLabel, statusColor, statusIcon) = switch (state.status) {
      ConnectionStatus.disconnected => (
          'Desconectado',
          colors.outline,
          Icons.usb_off,
        ),
      ConnectionStatus.connecting => (
          'Conectando…',
          colors.tertiary,
          Icons.sync,
        ),
      ConnectionStatus.connected => (
          state.transport == ConnectionTransport.ble
              ? '$boardLabel • BLE'
              : boardLabel,
          state.transport == ConnectionTransport.ble
              ? Colors.blue.shade600
              : Colors.green.shade600,
          state.transport == ConnectionTransport.ble
              ? Icons.bluetooth_connected
              : Icons.usb,
        ),
      ConnectionStatus.flashing => (
          'Flasheando…',
          Colors.orange.shade700,
          Icons.system_update,
        ),
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('ESP / Pico / Arduino'),
        actions: [
          if (state.status == ConnectionStatus.connected)
            IconButton(
              tooltip: 'Reiniciar placa',
              icon: const Icon(Icons.restart_alt),
              onPressed: () =>
                  ref.read(appStateProvider.notifier).resetDevice(),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ActionChip(
              avatar: Icon(statusIcon, size: 18, color: statusColor),
              label: Text(statusLabel),
              onPressed: state.isFlashing ? null : _openDeviceSheet,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!state.isConnected)
            MaterialBanner(
              content: Text(
                state.bootselDevice != null
                    ? 'Raspberry Pi Pico detectada en modo BOOTSEL (${state.bootselDevice!.chipLabel}). Ve a Flashear para cargar un .uf2.'
                    : (state.statusMessage ??
                        'Conecta tu ESP32, Raspberry Pi Pico o Arduino por USB OTG o BLE.'),
              ),
              leading: Icon(
                state.bootselDevice != null ? Icons.system_update : Icons.cable,
              ),
              actions: [
                if (state.bootselDevice != null)
                  TextButton(
                    onPressed: () => setState(() => _tab = 3),
                    child: const Text('Ir a Flashear'),
                  )
                else
                  TextButton(
                    onPressed: _openDeviceSheet,
                    child: const Text('Conectar'),
                  ),
              ],
            ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: const [
                TerminalPage(),
                ControlPage(),
                ChartsPage(),
                FlasherPage(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.terminal_outlined),
            selectedIcon: Icon(Icons.terminal),
            label: 'Terminal',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune),
            label: 'Control',
          ),
          NavigationDestination(
            icon: Icon(Icons.show_chart_outlined),
            selectedIcon: Icon(Icons.show_chart),
            label: 'Gráficas',
          ),
          NavigationDestination(
            icon: Icon(Icons.system_update_outlined),
            selectedIcon: Icon(Icons.system_update),
            label: 'Flashear',
          ),
        ],
      ),
    );
  }
}

enum _PickerMode { usb, ble }

class _DevicePickerSheet extends ConsumerStatefulWidget {
  const _DevicePickerSheet({
    required this.bauds,
    required this.onOpenFlasher,
  });

  final List<int> bauds;
  final VoidCallback onOpenFlasher;

  @override
  ConsumerState<_DevicePickerSheet> createState() => _DevicePickerSheetState();
}

class _DevicePickerSheetState extends ConsumerState<_DevicePickerSheet> {
  late _PickerMode _mode;

  @override
  void initState() {
    super.initState();
    final state = ref.read(appStateProvider);
    _mode = state.transport == ConnectionTransport.ble
        ? _PickerMode.ble
        : _PickerMode.usb;
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appStateProvider);
    final notifier = ref.read(appStateProvider.notifier);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.78,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    _mode == _PickerMode.usb
                        ? 'Conexión USB OTG'
                        : 'Conexión BLE (sin cables)',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  if (state.isConnected)
                    OutlinedButton.icon(
                      onPressed: () async {
                        await notifier.disconnect();
                        if (context.mounted) Navigator.pop(context);
                      },
                      icon: const Icon(Icons.link_off),
                      label: const Text('Desconectar'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              SegmentedButton<_PickerMode>(
                segments: const [
                  ButtonSegment(
                    value: _PickerMode.usb,
                    icon: Icon(Icons.usb),
                    label: Text('USB OTG'),
                  ),
                  ButtonSegment(
                    value: _PickerMode.ble,
                    icon: Icon(Icons.bluetooth),
                    label: Text('BLE (Sin cables)'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) {
                  final next = s.first;
                  setState(() => _mode = next);
                  if (next == _PickerMode.usb) {
                    notifier.stopBleScan();
                    notifier.refreshDevices();
                  }
                },
              ),
              const SizedBox(height: 10),
              if (_mode == _PickerMode.usb)
                ..._buildUsbBody(context, state, notifier)
              else
                ..._buildBleBody(context, state, notifier),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildUsbBody(
    BuildContext context,
    AppState state,
    AppController notifier,
  ) {
    return [
      SegmentedButton<BoardType>(
        segments: const [
          ButtonSegment(value: BoardType.esp32, label: Text('ESP32')),
          ButtonSegment(value: BoardType.pico, label: Text('Pico')),
          ButtonSegment(value: BoardType.arduino, label: Text('Arduino')),
        ],
        selected: {state.board},
        onSelectionChanged: (s) => notifier.selectBoard(s.first),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          const Text('Velocidad (baud): '),
          const SizedBox(width: 8),
          DropdownButton<int>(
            value: widget.bauds.contains(state.baudRate)
                ? state.baudRate
                : SerialService.defaultBaud,
            items: widget.bauds
                .map((b) => DropdownMenuItem(value: b, child: Text('$b')))
                .toList(),
            onChanged: (v) {
              if (v != null) notifier.setBaudRate(v);
            },
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Buscar de nuevo',
            icon: const Icon(Icons.refresh),
            onPressed: notifier.refreshDevices,
          ),
        ],
      ),
      const Divider(),
      if (state.bootselDevice != null)
        Card(
          child: ListTile(
            leading: const Icon(Icons.developer_board, color: Colors.teal),
            title: const Text('Pico en modo BOOTSEL'),
            subtitle: Text(state.bootselDevice!.chipLabel),
            trailing: FilledButton.tonal(
              onPressed: () {
                notifier.selectBoard(BoardType.pico);
                Navigator.pop(context);
                widget.onOpenFlasher();
              },
              child: const Text('Flashear .uf2'),
            ),
          ),
        ),
      if (state.devices.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              Icon(Icons.usb_off, size: 40),
              SizedBox(height: 8),
              Text(
                'No se detectó ningún puerto USB serial.\n'
                'Conecta tu ESP32, Raspberry Pi Pico o Arduino con cable OTG.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        )
      else
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: state.devices.length,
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
              return ListTile(
                leading: Icon(
                  isCurrent ? Icons.check_circle : Icons.memory,
                  color: isCurrent ? Colors.green : null,
                ),
                title: Text(describeDevice(device)),
                subtitle: Text(
                  '${targetBoard.label} • ${device.manufacturerName ?? device.deviceName}',
                ),
                trailing: isCurrent
                    ? const Text('Activo')
                    : FilledButton.tonal(
                        onPressed: () async {
                          await notifier.connect(
                            device,
                            boardOverride: targetBoard,
                          );
                          if (context.mounted) Navigator.pop(context);
                        },
                        child: const Text('Conectar'),
                      ),
              );
            },
          ),
        ),
    ];
  }

  List<Widget> _buildBleBody(
    BuildContext context,
    AppState state,
    AppController notifier,
  ) {
    return [
      Row(
        children: [
          Expanded(
            child: FilledButton.tonalIcon(
              onPressed: state.isScanningBle
                  ? notifier.stopBleScan
                  : notifier.startBleScan,
              icon: state.isScanningBle
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.bluetooth_searching),
              label: Text(
                state.isScanningBle ? 'Detener escaneo' : 'Buscar BLE',
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Text(
        'Compatible con ESP32 (NUS + OTA), Pico W / 2 W (NUS) y Arduino Uno/Nano con módulo HM-10 o JDY-23.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const Divider(),
      if (state.bleDevices.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(
            children: [
              const Icon(Icons.bluetooth, size: 40),
              const SizedBox(height: 8),
              Text(
                state.isScanningBle
                    ? 'Buscando dispositivos BLE cercanos…'
                    : 'Pulsa "Buscar BLE" para encontrar tu ESP32, Pico W o módulo HM-10.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        )
      else
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: state.bleDevices.length,
            itemBuilder: (context, index) {
              final device = state.bleDevices[index];
              final isCurrent = state.transport == ConnectionTransport.ble &&
                  state.connectedBleDevice?.deviceId == device.deviceId;
              final rawName = device.name ?? device.rawName;
              final displayName =
                  (rawName != null && rawName.trim().isNotEmpty)
                      ? rawName.trim()
                      : 'Dispositivo sin nombre';
              final isCandidate = BleService.isKnownCandidate(device);
              final rssiText =
                  device.rssi != null ? ' • ${device.rssi} dBm' : '';
              return ListTile(
                leading: Icon(
                  isCurrent
                      ? Icons.check_circle
                      : (isCandidate
                          ? Icons.bluetooth_connected
                          : Icons.bluetooth),
                  color: isCurrent
                      ? Colors.green
                      : (isCandidate ? Colors.blue.shade600 : null),
                ),
                title: Text(displayName),
                subtitle: Text('${device.deviceId}$rssiText'),
                trailing: isCurrent
                    ? const Text('Activo')
                    : FilledButton.tonal(
                        onPressed: () async {
                          await notifier.connectBle(device);
                          if (context.mounted) Navigator.pop(context);
                        },
                        child: const Text('Conectar'),
                      ),
              );
            },
          ),
        ),
    ];
  }
}
