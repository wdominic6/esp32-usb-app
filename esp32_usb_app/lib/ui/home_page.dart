import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../services/ble_service.dart';
import '../services/serial_service.dart';
import '../state/app_state.dart';
import '../theme/lab_theme.dart';
import 'charts_page.dart';
import 'control_page.dart';
import 'flasher_page.dart';
import 'terminal_page.dart';
import 'widgets/lab_widgets.dart';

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
    final s = ref.watch(appStringsProvider);
    final language = ref.watch(appLanguageProvider);
    final lab = context.lab;
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;

    final boardLabel = switch (state.board) {
      BoardType.esp32 => 'ESP32',
      BoardType.pico => 'Pico',
      BoardType.arduino => 'Arduino',
    };

    final (statusLabel, statusFg, statusBg, statusBorder, statusIcon) =
        switch (state.status) {
      ConnectionStatus.disconnected => (
          s.statusDisconnected,
          lab.textSecondary,
          lab.surfaceElevated,
          lab.borderStrong,
          Icons.usb_off,
        ),
      ConnectionStatus.connecting => (
          s.statusConnecting,
          lab.warning,
          lab.warningTint,
          lab.warning,
          Icons.sync,
        ),
      ConnectionStatus.connected => (
          state.transport == ConnectionTransport.ble
              ? '$boardLabel • BLE'
              : boardLabel,
          state.transport == ConnectionTransport.ble ? lab.ble : lab.usb,
          state.transport == ConnectionTransport.ble
              ? lab.bleTint
              : lab.usbTint,
          state.transport == ConnectionTransport.ble ? lab.ble : lab.usb,
          state.transport == ConnectionTransport.ble
              ? Icons.bluetooth_connected
              : Icons.usb,
        ),
      ConnectionStatus.flashing => (
          s.statusFlashing,
          lab.warning,
          lab.warningTint,
          lab.warning,
          Icons.system_update,
        ),
    };

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: lab.accent.withValues(alpha: 0.7),
                  width: 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Image.asset(
                  'assets/icon/pocketmcu_logo.png',
                  width: 30,
                  height: 30,
                  fit: BoxFit.cover,
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(
              child: Text(
                'PocketMCU',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          Tooltip(
            message: s.toggleLanguageTooltip,
            child: Material(
              color: lab.surfaceElevated,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(color: lab.borderSubtle, width: 1),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => ref.read(appLanguageProvider.notifier).toggle(),
                child: SizedBox(
                  width: 32,
                  height: 32,
                  child: Center(
                    child: Text(
                      language.code,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: lab.accent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          IconButton(
            tooltip: s.toggleThemeTooltip,
            style: IconButton.styleFrom(
              backgroundColor: lab.surfaceElevated,
              minimumSize: const Size(32, 32),
              maximumSize: const Size(32, 32),
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            icon: Icon(
              isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
              size: 16,
              color: lab.textSecondary,
            ),
            onPressed: () =>
                ref.read(themeModeProvider.notifier).toggleFrom(brightness),
          ),
          if (state.status == ConnectionStatus.connected) ...[
            const SizedBox(width: 5),
            IconButton(
              tooltip: s.resetBoardTooltip,
              style: IconButton.styleFrom(
                backgroundColor: lab.surfaceElevated,
                minimumSize: const Size(32, 32),
                maximumSize: const Size(32, 32),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: Icon(
                Icons.restart_alt,
                size: 17,
                color: lab.textSecondary,
              ),
              onPressed: () =>
                  ref.read(appStateProvider.notifier).resetDevice(),
            ),
          ],
          const SizedBox(width: 6),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: LabStatusPill(
              label: statusLabel,
              icon: statusIcon,
              foreground: statusFg,
              background: statusBg,
              borderColor: statusBorder,
              dotColor: state.status == ConnectionStatus.disconnected
                  ? lab.textMuted
                  : statusFg,
              onTap: state.isFlashing ? null : _openDeviceSheet,
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!state.isConnected)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
              child: LabCalloutBanner(
                tone: state.bootselDevice != null
                    ? LabTone.warning
                    : LabTone.info,
                icon: state.bootselDevice != null
                    ? Icons.system_update_alt
                    : Icons.cable,
                message: state.bootselDevice != null
                    ? s.bootselBanner(state.bootselDevice!.chipLabel)
                    : (state.statusMessage ?? s.connectPromptBanner),
                actionLabel:
                    state.bootselDevice != null ? s.goToFlash : s.connect,
                onAction: state.bootselDevice != null
                    ? () => setState(() => _tab = 3)
                    : _openDeviceSheet,
              ),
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
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: lab.borderSubtle, width: 1),
          ),
        ),
        child: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.terminal_outlined),
              selectedIcon: const Icon(Icons.terminal),
              label: s.tabTerminal,
            ),
            NavigationDestination(
              icon: const Icon(Icons.tune_outlined),
              selectedIcon: const Icon(Icons.tune),
              label: s.tabControl,
            ),
            NavigationDestination(
              icon: const Icon(Icons.show_chart_outlined),
              selectedIcon: const Icon(Icons.show_chart),
              label: s.tabCharts,
            ),
            NavigationDestination(
              icon: const Icon(Icons.system_update_outlined),
              selectedIcon: const Icon(Icons.system_update),
              label: s.tabFlash,
            ),
          ],
        ),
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
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;
    final isUsb = _mode == _PickerMode.usb;
    final headerColor = isUsb ? lab.accent : lab.ble;
    final headerTint = isUsb ? lab.accentContainer : lab.bleTint;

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
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: headerTint,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: headerColor, width: 1),
                    ),
                    child: Icon(
                      isUsb ? Icons.usb : Icons.bluetooth,
                      size: 18,
                      color: headerColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isUsb ? s.usbConnectionTitle : s.bleConnectionTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (state.isConnected)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: lab.error,
                        backgroundColor: lab.errorTint,
                        side: BorderSide(color: lab.error, width: 1),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      onPressed: () async {
                        await notifier.disconnect();
                        if (context.mounted) Navigator.pop(context);
                      },
                      icon: const Icon(Icons.link_off, size: 16),
                      label: Text(s.disconnect),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<_PickerMode>(
                segments: [
                  ButtonSegment(
                    value: _PickerMode.usb,
                    icon: const Icon(Icons.usb, size: 17),
                    label: Text(s.usbOtgLabel),
                  ),
                  ButtonSegment(
                    value: _PickerMode.ble,
                    icon: const Icon(Icons.bluetooth, size: 17),
                    label: Text(s.bleWirelessLabel),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (sel) {
                  final next = sel.first;
                  setState(() => _mode = next);
                  if (next == _PickerMode.usb) {
                    notifier.stopBleScan();
                    notifier.refreshDevices();
                  }
                },
              ),
              const SizedBox(height: 12),
              if (isUsb)
                ..._buildUsbBody(context, state, notifier, s)
              else
                ..._buildBleBody(context, state, notifier, s),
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
    AppStrings s,
  ) {
    final lab = context.lab;
    return [
      SegmentedButton<BoardType>(
        segments: const [
          ButtonSegment(value: BoardType.esp32, label: Text('ESP32')),
          ButtonSegment(value: BoardType.pico, label: Text('Pico')),
          ButtonSegment(value: BoardType.arduino, label: Text('Arduino')),
        ],
        selected: {state.board},
        onSelectionChanged: (sel) => notifier.selectBoard(sel.first),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Text(
            s.baudRateLabel,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(width: 8),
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
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: s.scanAgainTooltip,
            style: IconButton.styleFrom(
              backgroundColor: lab.surfaceElevated,
              side: BorderSide(color: lab.borderSubtle, width: 1),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            icon: Icon(Icons.refresh, size: 18, color: lab.accent),
            onPressed: notifier.refreshDevices,
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (state.bootselDevice != null) ...[
        LabCard(
          backgroundColor: lab.warningTint,
          borderColor: lab.warning,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.developer_board, color: lab.warning, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.picoBootselTitle,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: lab.warning,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      state.bootselDevice!.chipLabel,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: lab.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: lab.warning,
                  foregroundColor: lab.canvas,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: () {
                  notifier.selectBoard(BoardType.pico);
                  Navigator.pop(context);
                  widget.onOpenFlasher();
                },
                child: Text(s.flashUf2Button),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      LabSectionHeader(
        label: s.detectedPortsHeader(state.devices.length),
      ),
      if (state.devices.isEmpty)
        LabCard(
          backgroundColor: lab.consoleSurface,
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          child: Column(
            children: [
              Icon(Icons.usb_off, size: 36, color: lab.textMuted),
              const SizedBox(height: 8),
              Text(
                s.noUsbPortsMessage,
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
            itemCount: state.devices.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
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
              final vidHex =
                  (device.vid ?? 0).toRadixString(16).padLeft(4, '0');
              final pidHex =
                  (device.pid ?? 0).toRadixString(16).padLeft(4, '0');

              return LabCard(
                backgroundColor: isCurrent ? lab.usbTint : lab.surfaceElevated,
                borderColor: isCurrent ? lab.usb : lab.borderSubtle,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                borderRadius: LabMetrics.radiusSm,
                child: Row(
                  children: [
                    Icon(
                      isCurrent ? Icons.check_circle : Icons.memory,
                      color: isCurrent ? lab.usb : lab.textSecondary,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            describeDevice(device),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: lab.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              LabPinBadge(label: '$vidHex:$pidHex'),
                              Text(
                                '${targetBoard.label} • ${device.manufacturerName ?? device.deviceName}',
                                style: Theme.of(context).textTheme.bodySmall,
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
                        ),
                      )
                    else
                      FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        onPressed: () async {
                          await notifier.connect(
                            device,
                            boardOverride: targetBoard,
                          );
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
    ];
  }

  List<Widget> _buildBleBody(
    BuildContext context,
    AppState state,
    AppController notifier,
    AppStrings s,
  ) {
    final lab = context.lab;
    return [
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
                backgroundColor: isCurrent ? lab.usbTint : lab.surfaceElevated,
                borderColor: isCurrent
                    ? lab.usb
                    : (isCandidate
                        ? lab.ble.withValues(alpha: 0.6)
                        : lab.borderSubtle),
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
    ];
  }
}
