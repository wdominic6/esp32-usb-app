import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/app_state.dart';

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
    ref.read(appStateProvider.notifier).sendText(text);
    _inputController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appStateProvider);
    final notifier = ref.read(appStateProvider.notifier);
    final colors = Theme.of(context).colorScheme;

    if (state.terminal.isNotEmpty) {
      _scrollToBottom();
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              FilterChip(
                label: const Text('Autoscroll'),
                selected: _autoScroll,
                onSelected: (v) => setState(() => _autoScroll = v),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('HEX'),
                selected: _hexMode,
                onSelected: (v) => setState(() => _hexMode = v),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Limpiar terminal',
                icon: const Icon(Icons.delete_outline),
                onPressed: notifier.clearTerminal,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: Container(
            color: colors.surfaceContainerLowest,
            child: state.terminal.isEmpty
                ? Center(
                    child: Text(
                      'Sin mensajes todavía.\nConecta el ESP32 para ver el monitor serial.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  )
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(10),
                    itemCount: state.terminal.length,
                    itemBuilder: (context, index) {
                      final entry = state.terminal[index];
                      return _TerminalRow(entry: entry, hexMode: _hexMode);
                    },
                  ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _inputController,
                  enabled: state.status == ConnectionStatus.connected,
                  decoration: const InputDecoration(
                    hintText: '{"cmd":"ping"} o texto libre…',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Enviar',
                icon: const Icon(Icons.send),
                onPressed:
                    state.status == ConnectionStatus.connected ? _send : null,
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
    final colors = Theme.of(context).colorScheme;
    final (prefix, color) = switch (entry.direction) {
      LogDirection.rx => ('<<', colors.onSurface),
      LogDirection.tx => ('>>', colors.primary),
      LogDirection.sys => ('--', colors.tertiary),
      LogDirection.err => ('!!', colors.error),
    };
    final t = entry.time;
    final ts =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
    final body = hexMode && entry.direction != LogDirection.sys
        ? toHexView(entry.text)
        : entry.text;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: SelectableText.rich(
        TextSpan(
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 12.5,
            color: color,
          ),
          children: [
            TextSpan(
              text: '$ts $prefix ',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
            TextSpan(text: body),
          ],
        ),
      ),
    );
  }
}
