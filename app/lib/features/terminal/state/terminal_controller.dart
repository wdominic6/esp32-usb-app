import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

enum LogDirection { rx, tx, sys, err }

class TerminalEntry {
  const TerminalEntry({
    required this.time,
    required this.direction,
    required this.text,
  });

  final DateTime time;
  final LogDirection direction;
  final String text;
}

class TerminalController extends Notifier<List<TerminalEntry>> {
  static const int maxEntries = 500;

  @override
  List<TerminalEntry> build() => const [];

  void append(LogDirection direction, String text) {
    final list = [
      ...state,
      TerminalEntry(time: DateTime.now(), direction: direction, text: text),
    ];
    if (list.length > maxEntries) {
      list.removeRange(0, list.length - maxEntries);
    }
    state = list;
  }

  void clear() => state = const [];
}

final terminalProvider =
    NotifierProvider<TerminalController, List<TerminalEntry>>(
  TerminalController.new,
);

/// Formatea un texto UTF-8 como pares hexadecimales para la vista HEX.
String toHexView(String text) {
  final bytes = utf8.encode(text);
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ');
}

/// Formatea las entradas de la terminal como texto plano listo para copiar.
String formatTerminalLog(
  List<TerminalEntry> entries, {
  bool hexMode = false,
}) {
  final buf = StringBuffer();
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    final t = e.time;
    final ts =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
    final tag = switch (e.direction) {
      LogDirection.rx => 'RX',
      LogDirection.tx => 'TX',
      LogDirection.sys => 'SYS',
      LogDirection.err => 'ERR',
    };
    final body =
        hexMode && e.direction != LogDirection.sys ? toHexView(e.text) : e.text;
    if (i > 0) buf.writeln();
    buf.write('[$ts] [$tag] $body');
  }
  return buf.toString();
}
