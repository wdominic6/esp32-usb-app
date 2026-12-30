import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/lab_theme.dart';
import '../state/connection_controller.dart';
import 'ble_device_list.dart';
import 'usb_device_list.dart';

enum _PickerMode { usb, ble }

class DevicePickerSheet extends ConsumerStatefulWidget {
  const DevicePickerSheet({
    super.key,
    required this.bauds,
    required this.onOpenFlasher,
  });

  final List<int> bauds;
  final VoidCallback onOpenFlasher;

  @override
  ConsumerState<DevicePickerSheet> createState() => _DevicePickerSheetState();
}

class _DevicePickerSheetState extends ConsumerState<DevicePickerSheet> {
  late _PickerMode _mode;

  @override
  void initState() {
    super.initState();
    final state = ref.read(connectionProvider);
    _mode = state.transport == ConnectionTransport.ble
        ? _PickerMode.ble
        : _PickerMode.usb;
  }

  @override
  Widget build(BuildContext context) {
    final isConnected = ref.watch(connectionProvider.select((s) => s.isConnected));
    final notifier = ref.read(connectionProvider.notifier);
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
                  if (isConnected)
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
                Flexible(
                  child: UsbDeviceList(
                    bauds: widget.bauds,
                    onOpenFlasher: widget.onOpenFlasher,
                  ),
                )
              else
                const Flexible(child: BleDeviceList()),
            ],
          ),
        ),
      ),
    );
  }
}
