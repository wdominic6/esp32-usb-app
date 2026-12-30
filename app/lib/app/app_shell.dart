import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_strings.dart';
import '../core/models/board_type.dart';
import '../core/theme/lab_theme.dart';
import '../core/widgets/lab_widgets.dart';
import '../features/charts/presentation/charts_page.dart';
import '../features/connection/presentation/device_picker_sheet.dart';
import '../features/connection/state/connection_controller.dart';
import '../features/control/presentation/control_page.dart';
import '../features/flasher/presentation/flasher_page.dart';
import '../features/terminal/presentation/terminal_page.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  int _tab = 0;

  static const _bauds = [9600, 57600, 115200, 230400, 460800];

  void _openDeviceSheet() {
    ref.read(connectionProvider.notifier).refreshDevices();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => DevicePickerSheet(
        bauds: _bauds,
        onOpenFlasher: () => setState(() => _tab = 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(connectionProvider);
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
                  ref.read(connectionProvider.notifier).resetDevice(),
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
                    ? s.bootselBanner(
                        state.bootselDevice!.localizedChipLabel(isEn: s.isEn),
                      )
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
