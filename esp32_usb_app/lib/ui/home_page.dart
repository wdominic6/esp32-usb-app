import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

    final (statusLabel, statusColor) = switch (state.status) {
      ConnectionStatus.disconnected => ('Desconectado', colors.outline),
      ConnectionStatus.connecting => ('Conectando…', colors.tertiary),
      ConnectionStatus.connected => (
          state.board == BoardType.pico ? 'Pico' : 'ESP32',
          Colors.green.shade600,
        ),
      ConnectionStatus.flashing => ('Flasheando…', Colors.orange.shade700),
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('ESP32 / Pico USB'),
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
              avatar: Icon(
                state.isConnected ? Icons.usb : Icons.usb_off,
                size: 18,
                color: statusColor,
              ),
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
                        'Conecta tu ESP32 o Raspberry Pi Pico por cable USB OTG y toca "Conectar".'),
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

class _DevicePickerSheet extends ConsumerWidget {
  const _DevicePickerSheet({
    required this.bauds,
    required this.onOpenFlasher,
  });

  final List<int> bauds;
  final VoidCallback onOpenFlasher;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appStateProvider);
    final notifier = ref.read(appStateProvider.notifier);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Dispositivos USB OTG',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Buscar de nuevo',
                  icon: const Icon(Icons.refresh),
                  onPressed: notifier.refreshDevices,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('Velocidad (baud): '),
                const SizedBox(width: 8),
                DropdownButton<int>(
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
                      onOpenFlasher();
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
                      'Conecta tu ESP32 o Raspberry Pi Pico con cable OTG.',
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
                    final isCurrent =
                        state.connectedDevice?.deviceId == device.deviceId;
                    final detected = detectBoardType(device);
                    return ListTile(
                      leading: Icon(
                        isCurrent ? Icons.check_circle : Icons.memory,
                        color: isCurrent ? Colors.green : null,
                      ),
                      title: Text(describeDevice(device)),
                      subtitle: Text(
                        '${detected.label} • ${device.manufacturerName ?? device.deviceName}',
                      ),
                      trailing: isCurrent
                          ? const Text('Activo')
                          : FilledButton.tonal(
                              onPressed: () async {
                                await notifier.connect(device);
                                if (context.mounted) Navigator.pop(context);
                              },
                              child: const Text('Conectar'),
                            ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
