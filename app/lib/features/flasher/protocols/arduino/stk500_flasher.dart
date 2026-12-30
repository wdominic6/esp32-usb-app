import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import '../../../../core/transport/serial_transport.dart';
import '../flash_progress.dart';

enum ArduinoFlashProfile {
  unoOrNanoNew(
    'Uno / Nano nuevo (115200)',
    baud: 115200,
    pageSize: 128,
    maxFlashBytes: 32256,
  ),
  nanoOld(
    'Nano antiguo (57600)',
    baud: 57600,
    pageSize: 128,
    maxFlashBytes: 30720,
  );

  const ArduinoFlashProfile(
    this.label, {
    required this.baud,
    required this.pageSize,
    required this.maxFlashBytes,
  });

  final String label;
  final int baud;
  final int pageSize;
  final int maxFlashBytes;
}

class Stk500Exception implements Exception {
  Stk500Exception(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Constantes del protocolo STK500v1 (Optiboot / Arduino Uno & Nano).
class Stk500Cmd {
  static const int syncCrcEop = 0x20;
  static const int respInSync = 0x14;
  static const int respNoSync = 0x15;
  static const int respOk = 0x10;

  static const int getSync = 0x30;
  static const int enterProgmode = 0x50;
  static const int leaveProgmode = 0x51;
  static const int loadAddress = 0x55;
  static const int progPage = 0x64;
  static const int readPage = 0x74;
  static const int readSign = 0x75;
  static const int flashMemType = 0x46; // 'F'
}

/// Flasheador STK500v1 para Arduino Uno y Arduino Nano (ATmega328P).
class Stk500Flasher {
  Stk500Flasher(this.transport, {this.fastTimings = false});

  final SerialTransport transport;
  final bool fastTimings;

  static const Map<String, String> knownSignatures = {
    '1e950f': 'ATmega328P (Arduino Uno / Nano)',
    '1e9514': 'ATmega328PB',
    '1e9406': 'ATmega168',
  };

  final Queue<int> _rxQueue = Queue<int>();
  Completer<void>? _rxWaiter;
  StreamSubscription<Uint8List>? _sub;

  Duration _delay(int ms) =>
      Duration(milliseconds: fastTimings ? (ms > 0 ? 1 : 0) : ms);

  void _startListening() {
    _sub ??= transport.input.listen((chunk) {
      if (chunk.isEmpty) return;
      _rxQueue.addAll(chunk);
      final waiter = _rxWaiter;
      if (waiter != null && !waiter.isCompleted) {
        _rxWaiter = null;
        waiter.complete();
      }
    });
  }

  Future<void> _stopListening() async {
    await _sub?.cancel();
    _sub = null;
    _rxQueue.clear();
    _rxWaiter = null;
  }

  Future<Uint8List> _readExact(int count, Duration timeout) async {
    final out = Uint8List(count);
    final deadline = DateTime.now().add(timeout);
    var offset = 0;

    while (offset < count) {
      while (_rxQueue.isNotEmpty && offset < count) {
        out[offset++] = _rxQueue.removeFirst();
      }
      if (offset >= count) break;

      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw Stk500Exception(
          'Tiempo agotado esperando respuesta del bootloader STK500 '
          '($offset/$count bytes).',
        );
      }

      final waiter = Completer<void>();
      _rxWaiter = waiter;
      try {
        await waiter.future.timeout(remaining);
      } on TimeoutException {
        if (identical(_rxWaiter, waiter)) _rxWaiter = null;
        throw Stk500Exception(
          'Tiempo agotado esperando respuesta del bootloader STK500 '
          '($offset/$count bytes).',
        );
      }
    }
    return out;
  }

  Future<void> _expectInSyncOk(String step, {Duration? timeout}) async {
    final resp = await _readExact(
      2,
      timeout ?? Duration(milliseconds: fastTimings ? 150 : 1200),
    );
    if (resp[0] != Stk500Cmd.respInSync || resp[1] != Stk500Cmd.respOk) {
      throw Stk500Exception(
        'Respuesta inesperada en "$step": '
        '0x${resp[0].toRadixString(16)} 0x${resp[1].toRadixString(16)}',
      );
    }
  }

  Future<void> _pulseReset() async {
    await transport.setDTR(false);
    await transport.setRTS(false);
    await Future<void>.delayed(_delay(100));
    await transport.setDTR(true);
    await transport.setRTS(true);
    await Future<void>.delayed(_delay(100));
    await transport.setDTR(false);
    await transport.setRTS(false);
    await Future<void>.delayed(_delay(180));
    _rxQueue.clear();
  }

  Future<void> _sync({int attempts = 8}) async {
    final pkt = Uint8List.fromList([Stk500Cmd.getSync, Stk500Cmd.syncCrcEop]);
    Stk500Exception? lastErr;
    for (var i = 0; i < attempts; i++) {
      _rxQueue.clear();
      await transport.write(pkt);
      try {
        await _expectInSyncOk(
          'STK_GET_SYNC',
          timeout: Duration(milliseconds: fastTimings ? 60 : 220),
        );
        return;
      } on Stk500Exception catch (e) {
        lastErr = e;
        await Future<void>.delayed(_delay(40));
      }
    }
    throw lastErr ?? Stk500Exception('Sin respuesta a STK_GET_SYNC.');
  }

  Future<String> _readSignature() async {
    await transport.write(
      Uint8List.fromList([Stk500Cmd.readSign, Stk500Cmd.syncCrcEop]),
    );
    final resp = await _readExact(
      5,
      Duration(milliseconds: fastTimings ? 150 : 1000),
    );
    if (resp[0] != Stk500Cmd.respInSync || resp[4] != Stk500Cmd.respOk) {
      throw Stk500Exception('Error leyendo firma del chip AVR.');
    }
    return resp
        .sublist(1, 4)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<void> _loadAddress(int byteAddress) async {
    final wordAddress = byteAddress >> 1;
    await transport.write(
      Uint8List.fromList([
        Stk500Cmd.loadAddress,
        wordAddress & 0xFF,
        (wordAddress >> 8) & 0xFF,
        Stk500Cmd.syncCrcEop,
      ]),
    );
    await _expectInSyncOk('STK_LOAD_ADDRESS');
  }

  Future<void> _progPage(Uint8List page) async {
    final pkt = Uint8List(page.length + 5);
    pkt[0] = Stk500Cmd.progPage;
    pkt[1] = (page.length >> 8) & 0xFF;
    pkt[2] = page.length & 0xFF;
    pkt[3] = Stk500Cmd.flashMemType;
    pkt.setRange(4, 4 + page.length, page);
    pkt[4 + page.length] = Stk500Cmd.syncCrcEop;
    await transport.write(pkt);
    await _expectInSyncOk(
      'STK_PROG_PAGE',
      timeout: Duration(milliseconds: fastTimings ? 200 : 2500),
    );
  }

  Future<Uint8List> _readPage(int length) async {
    await transport.write(
      Uint8List.fromList([
        Stk500Cmd.readPage,
        (length >> 8) & 0xFF,
        length & 0xFF,
        Stk500Cmd.flashMemType,
        Stk500Cmd.syncCrcEop,
      ]),
    );
    final resp = await _readExact(
      length + 2,
      Duration(milliseconds: fastTimings ? 200 : 2000),
    );
    if (resp[0] != Stk500Cmd.respInSync ||
        resp[length + 1] != Stk500Cmd.respOk) {
      throw Stk500Exception('Error leyendo página de flash durante verificación.');
    }
    return Uint8List.sublistView(resp, 1, 1 + length);
  }

  Future<void> flash({
    required Uint8List image,
    required ArduinoFlashProfile profile,
    int startAddress = 0,
    bool verify = true,
    int restoreBaud = 115200,
    void Function(FlashProgress progress)? onProgress,
  }) async {
    if (image.isEmpty) {
      throw Stk500Exception('La imagen del firmware está vacía.');
    }
    if (startAddress + image.length > profile.maxFlashBytes) {
      throw Stk500Exception(
        'El firmware (${image.length} bytes) supera el límite de '
        '${profile.maxFlashBytes} bytes para ${profile.label}.',
      );
    }

    void emit(double fraction, String stage, [String? log]) {
      onProgress?.call(
        FlashProgress(fraction: fraction, stage: stage, logLine: log),
      );
    }

    _startListening();
    try {
      emit(
        0.04,
        'Reiniciando Arduino (${profile.baud} baud)…',
        'Configurando ${profile.baud} baud y enviando pulso DTR de reset…',
      );
      await transport.setBaudRate(profile.baud);

      var synced = false;
      for (var round = 1; round <= 2; round++) {
        await _pulseReset();
        try {
          await _sync();
          synced = true;
          break;
        } on Stk500Exception {
          emit(
            0.08,
            'Reintentando sincronización ($round/2)…',
            'Sin respuesta a STK_GET_SYNC (intento $round/2).',
          );
        }
      }
      if (!synced) {
        throw Stk500Exception(
          'No respondió el bootloader del Arduino a ${profile.baud} baud. '
          'Prueba cambiar entre "Uno / Nano nuevo (115200)" y "Nano antiguo (57600)", '
          'o pulsa RESET justo antes de tocar Flashear.',
        );
      }
      emit(0.12, 'Bootloader sincronizado', 'STK500v1 SYNC OK.');

      final sig = await _readSignature();
      final chip = knownSignatures[sig] ?? 'AVR desconocido (0x$sig)';
      emit(0.16, 'Chip detectado: $chip', 'Firma AVR: 0x$sig ($chip).');

      await transport.write(
        Uint8List.fromList([Stk500Cmd.enterProgmode, Stk500Cmd.syncCrcEop]),
      );
      await _expectInSyncOk('STK_ENTER_PROGMODE');

      final pageSize = profile.pageSize;
      final totalPages = (image.length + pageSize - 1) ~/ pageSize;
      emit(
        0.20,
        'Escribiendo $totalPages páginas…',
        'Escribiendo ${image.length} bytes en $totalPages páginas de $pageSize B…',
      );

      for (var p = 0; p < totalPages; p++) {
        final offset = p * pageSize;
        final chunkLen = min(pageSize, image.length - offset);
        final page = Uint8List(pageSize)..fillRange(0, pageSize, 0xFF);
        page.setRange(0, chunkLen, image, offset);

        await _loadAddress(startAddress + offset);
        await _progPage(page);

        final writeShare = verify ? 0.50 : 0.72;
        final pct = 0.20 + writeShare * ((p + 1) / totalPages);
        final shouldLog = p == 0 || (p + 1) % 32 == 0 || p + 1 == totalPages;
        emit(
          pct,
          'Escribiendo página ${p + 1}/$totalPages',
          shouldLog ? 'Escritura ${p + 1}/$totalPages OK' : null,
        );
      }

      if (verify) {
        emit(0.72, 'Verificando flash…', 'Leyendo flash para verificar bytes…');
        for (var p = 0; p < totalPages; p++) {
          final offset = p * pageSize;
          final chunkLen = min(pageSize, image.length - offset);
          await _loadAddress(startAddress + offset);
          final readBack = await _readPage(chunkLen);
          for (var i = 0; i < chunkLen; i++) {
            if (readBack[i] != image[offset + i]) {
              final addr = startAddress + offset + i;
              throw Stk500Exception(
                'Verificación falló en 0x${addr.toRadixString(16)}: '
                'esperado 0x${image[offset + i].toRadixString(16)}, '
                'leído 0x${readBack[i].toRadixString(16)}.',
              );
            }
          }
          final pct = 0.72 + 0.24 * ((p + 1) / totalPages);
          emit(pct, 'Verificando página ${p + 1}/$totalPages');
        }
        emit(0.96, 'Flash verificada', 'Verificación byte a byte OK.');
      }

      await transport.write(
        Uint8List.fromList([Stk500Cmd.leaveProgmode, Stk500Cmd.syncCrcEop]),
      );
      await _expectInSyncOk('STK_LEAVE_PROGMODE');
      await transport.setBaudRate(restoreBaud);
      emit(1.0, '¡Arduino flasheado!', 'Sketch cargado y ejecutándose.');
    } finally {
      await _stopListening();
      try {
        await transport.setBaudRate(restoreBaud);
      } catch (_) {}
    }
  }
}
