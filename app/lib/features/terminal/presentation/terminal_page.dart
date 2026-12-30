import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/theme/lab_theme.dart';
import '../../../core/widgets/lab_widgets.dart';
import '../../connection/state/connection_controller.dart';
import '../state/terminal_controller.dart';

class TerminalPage extends ConsumerStatefulWidget {
  const TerminalPage({super.key});

  @override
  ConsumerState<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends ConsumerState<TerminalPage> {
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  bool _autoScroll = true;
  bool _hexMode = false;

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (!_autoScroll || !_scrollController.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  void _send() {
    final text = _inputController.text;
    if (text.isEmpty) return;
    ref.read(connectionProvider.notifier).sendText(text);
    _inputController.clear();
  }

  Future<void> _copyLog(List<TerminalEntry> entries, AppStrings s) async {
    final formatted = formatTerminalLog(entries, hexMode: _hexMode);
    await Clipboard.setData(ClipboardData(text: formatted));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(s.logCopied),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(terminalProvider);
    final canSend = ref.watch(
      connectionProvider.select((s) => s.status == ConnectionStatus.connected),
    );
    final s = ref.watch(appStringsProvider);
    final lab = context.lab;

    if (entries.isNotEmpty) {
      _scrollToBottom();
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Row(
            children: [
              FilterChip(
                label: Text(s.autoscroll),
                selected: _autoScroll,
                avatar: Icon(
                  Icons.vertical_align_bottom,
                  size: 14,
                  color: _autoScroll ? lab.accent : lab.textSecondary,
                ),
                onSelected: (v) => setState(() => _autoScroll = v),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text(s.hex),
                selected: _hexMode,
                avatar: Icon(
                  Icons.data_object,
                  size: 14,
                  color: _hexMode ? lab.accent : lab.textSecondary,
                ),
                onSelected: (v) => setState(() => _hexMode = v),
              ),
              const Spacer(),
              LabPinBadge(label: '${entries.length} msg'),
              const SizedBox(width: 6),
              IconButton(
                tooltip: s.copyLogTooltip,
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
                icon: Icon(
                  Icons.copy_all_outlined,
                  size: 18,
                  color: entries.isEmpty ? lab.textMuted : lab.textSecondary,
                ),
                onPressed: entries.isEmpty ? null : () => _copyLog(entries, s),
              ),
              const SizedBox(width: 6),
              IconButton(
                tooltip: s.clearTerminalTooltip,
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
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: lab.textSecondary,
                ),
                onPressed: ref.read(terminalProvider.notifier).clear,
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: lab.consoleSurface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: lab.borderSubtle, width: 1),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: lab.surfaceElevated,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: lab.borderSubtle,
                                  width: 1,
                                ),
                              ),
                              child: Icon(
                                Icons.terminal,
                                size: 24,
                                color: lab.accent,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              s.noMessagesTitle,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              s.noMessagesSubtitle,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.all(10),
                      itemCount: entries.length,
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        return _TerminalRow(entry: entry, hexMode: _hexMode);
                      },
                    ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inputController,
                  enabled: canSend,
                  decoration: InputDecoration(
                    hintText: s.terminalInputHint,
                    prefixIcon: Padding(
                      padding: const EdgeInsets.only(left: 12, right: 6),
                      child: Text(
                        '>',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: canSend ? lab.accent : lab.textMuted,
                        ),
                      ),
                    ),
                    prefixIconConstraints: const BoxConstraints(
                      minWidth: 0,
                      minHeight: 0,
                    ),
                  ),
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    color: lab.textPrimary,
                  ),
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: s.sendTooltip,
                style: IconButton.styleFrom(
                  backgroundColor: lab.accent,
                  foregroundColor: lab.onAccent,
                  disabledBackgroundColor: lab.surfaceElevated,
                  disabledForegroundColor: lab.textMuted,
                  minimumSize: const Size(44, 42),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(LabMetrics.radiusSm),
                  ),
                ),
                icon: const Icon(Icons.send, size: 18),
                onPressed: canSend ? _send : null,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TerminalRow extends StatelessWidget {
  const _TerminalRow({required this.entry, required this.hexMode});

  final TerminalEntry entry;
  final bool hexMode;

  @override
  Widget build(BuildContext context) {
    final lab = context.lab;
    final (tag, tagFg, tagBg, bodyColor) = switch (entry.direction) {
      LogDirection.rx => ('RX', lab.usb, lab.usbTint, lab.textPrimary),
      LogDirection.tx => (
          'TX',
          lab.accent,
          lab.accentContainer,
          lab.onAccentContainer,
        ),
      LogDirection.sys => (
          'SYS',
          lab.warning,
          lab.warningTint,
          lab.warning,
        ),
      LogDirection.err => ('ERR', lab.error, lab.errorTint, lab.error),
    };
    final t = entry.time;
    final ts =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
    final body = hexMode && entry.direction != LogDirection.sys
        ? toHexView(entry.text)
        : entry.text;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1.5),
            child: Text(
              ts,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 10.5,
                color: lab.textMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: tagBg,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              tag,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                color: tagFg,
              ),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: SelectableText(
              body,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.5,
                height: 1.4,
                color: bodyColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
