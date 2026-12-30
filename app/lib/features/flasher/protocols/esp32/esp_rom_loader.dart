import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import '../../../../core/transport/serial_transport.dart';
import 'slip.dart';

/// Códigos de comando del bootloader ROM del ESP32.
class EspCmd {
  static const int flashBegin = 0x02;
  static const int flashData = 0x03;
  static const int flashEnd = 0x04;
  static const int sync = 0x08;
  static const int readReg = 0x0A;
  static const int spiSetParams = 0x0B;
  static const int spiAttach = 0x0D;
  static const int changeBaudrate = 0x0F;
  static const int flashDeflBegin = 0x10;
  static const int flashDeflData = 0x11;
  static const int flashDeflEnd = 0x12;
  static const int spiFlashMd5 = 0x13;
}

class EspLoaderException implements Exception {
  EspLoaderException(this.message);
  final String message;

  @override
  String toString() => message;
}

class EspResponse {
  EspResponse({
    required this.command,
    required this.value,
    required this.body,
  });

  final int command;
  final int value;
  final Uint8List body;
}

/// Implementación del protocolo serial del bootloader ROM del ESP32 (`--no-stub`).
///
/// Referencia: https://docs.espressif.com/projects/esptool/en/latest/esp32/advanced-topics/serial-protocol.html
class EspRomLoader {
  EspRomLoader(this.transport, {this.fastTimings = false, this.isEn = false});

  final SerialTransport transport;

  /// En tests unitarios reduce las esperas de DTR/RTS para ejecutar rápido.
  final bool fastTimings;
  final bool isEn;

  String _t(String es, String en) => isEn ? en : es;

  /// Tamaño de bloque de escritura aceptado por el ROM del ESP32 (1024 bytes).
  static const int romFlashWriteSize = 0x400;

  /// Semilla del checksum XOR en comandos `_DATA`.
  static const int checksumSeed = 0xEF;

  /// Registro de detección de chip en ESP32 clásico.
  static const int chipDetectMagicReg = 0x40001000;
  static const int esp32MagicValue = 0x00F01D83;

  static const Map<int, String> romErrors = {
    0x01: 'Parámetro inválido',
    0x02: 'Sin memoria en el ROM',
    0x05: 'Formato de mensaje inválido',
    0x06: 'Resultado incorrecto',
    0x07: 'Error de checksum',
    0x08: 'Error al escribir en flash',
    0x09: 'Error al leer flash (SPI)',
    0x0B: 'Error de descompresión deflate',
    0x0C: 'Error Adler32 en deflate',
    0x0D: 'Parámetro deflate inválido',
  };

  static const Map<int, String> romErrorsEn = {
    0x01: 'Invalid parameter',
    0x02: 'Out of ROM memory',
    0x05: 'Invalid message format',
    0x06: 'Incorrect result',
    0x07: 'Checksum error',
    0x08: 'Flash write error',
    0x09: 'Flash read error (SPI)',
    0x0B: 'Deflate decompression error',
    0x0C: 'Deflate Adler32 error',
    0x0D: 'Invalid deflate parameter',
  };

  String _romErrorDetail(int errorCode) {
    final map = isEn ? romErrorsEn : romErrors;
    return map[errorCode] ??
        _t(
          'código 0x${errorCode.toRadixString(16)}',
          'code 0x${errorCode.toRadixString(16)}',
        );
  }

  final SlipDecoder _decoder = SlipDecoder();
  final Queue<Uint8List> _packetQueue = Queue<Uint8List>();
  Completer<void>? _packetWaiter;
  StreamSubscription<Uint8List>? _sub;

  void startListening() {
    _sub ??= transport.input.listen((chunk) {
      final packets = _decoder.add(chunk);
      if (packets.isEmpty) return;
      _packetQueue.addAll(packets);
      final waiter = _packetWaiter;
      if (waiter != null && !waiter.isCompleted) {
        _packetWaiter = null;
        waiter.complete();
      }
    });
  }

  Future<void> stopListening() async {
    await _sub?.cancel();
    _sub = null;
    _packetQueue.clear();
    _decoder.reset();
    _packetWaiter = null;
  }

  Duration _delay(int ms) =>
      Duration(milliseconds: fastTimings ? (ms > 0 ? 1 : 0) : ms);

  /// Checksum de 8 bits (XOR sobre [data] con semilla `0xEF`).
  static int checksum(Uint8List data) {
    var sum = checksumSeed;
    for (final b in data) {
      sum ^= b;
    }
    return sum & 0xFF;
  }

  /// Empaqueta una trama de comando (sin SLIP todavía).
  static Uint8List buildCommandPacket(
    int command,
    Uint8List payload, {
    int checksum = 0,
  }) {
    final total = Uint8List(8 + payload.length);
    final bd = ByteData.sublistView(total);
    bd.setUint8(0, 0x00); // direction: request
    bd.setUint8(1, command);
    bd.setUint16(2, payload.length, Endian.little);
    bd.setUint32(4, checksum, Endian.little);
    total.setRange(8, total.length, payload);
    return total;
  }

  static Uint8List packUint32s(List<int> values) {
    final bytes = Uint8List(values.length * 4);
    final bd = ByteData.sublistView(bytes);
    for (var i = 0; i < values.length; i++) {
      bd.setUint32(i * 4, values[i] & 0xFFFFFFFF, Endian.little);
    }
    return bytes;
  }

  /// Secuencia clásica de `esptool` usando DTR (IO0) y RTS (EN) para entrar
  /// al bootloader UART del ESP32.
  Future<void> enterBootloader() async {
    await transport.setDTR(false);
    await transport.setRTS(true);
    await Future<void>.delayed(_delay(100));
    await transport.setDTR(true);
    await transport.setRTS(false);
    await Future<void>.delayed(_delay(50));
    await transport.setDTR(false);
    await Future<void>.delayed(_delay(50));
    _packetQueue.clear();
    _decoder.reset();
  }

  /// Reinicio normal para arrancar el firmware recién cargado.
  Future<void> hardReset() async {
    await transport.setDTR(false);
    await transport.setRTS(true);
    await Future<void>.delayed(_delay(120));
    await transport.setRTS(false);
  }

  /// Envía un comando y espera una respuesta con el mismo opcode.
  Future<EspResponse> command(
    int op,
    Uint8List payload, {
    int checksum = 0,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    startListening();
    final framed =
        SlipCodec.encode(buildCommandPacket(op, payload, checksum: checksum));
    await transport.write(framed);

    final deadline = DateTime.now().add(timeout);
    while (true) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw EspLoaderException(
          _t(
            'Tiempo agotado esperando respuesta al comando 0x${op.toRadixString(16)}',
            'Timed out waiting for response to command 0x${op.toRadixString(16)}',
          ),
        );
      }

      final raw = await _nextPacket(remaining);
      if (raw == null) {
        throw EspLoaderException(
          _t(
            'Tiempo agotado esperando respuesta al comando 0x${op.toRadixString(16)}',
            'Timed out waiting for response to command 0x${op.toRadixString(16)}',
          ),
        );
      }
      if (raw.length < 8) continue;

      final bd = ByteData.sublistView(raw);
      final direction = bd.getUint8(0);
      final respOp = bd.getUint8(1);
      final size = bd.getUint16(2, Endian.little);
      final value = bd.getUint32(4, Endian.little);

      if (direction != 0x01 || respOp != op) {
        // Puede ser un paquete atrasado de SYNC u otro comando; seguir leyendo.
        continue;
      }

      final bodyEnd = (8 + size).clamp(8, raw.length);
      return EspResponse(
        command: respOp,
        value: value,
        body: Uint8List.sublistView(raw, 8, bodyEnd),
      );
    }
  }

  /// Ejecuta un comando y verifica los bytes de estado del ROM del ESP32.
  Future<EspResponse> checkCommand(
    String description,
    int op,
    Uint8List payload, {
    int checksum = 0,
    int respDataLen = 0,
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final resp =
        await command(op, payload, checksum: checksum, timeout: timeout);
    // El ROM del ESP32 devuelve 4 bytes de estado al final ([status, err, 0, 0]).
    // Comprobar >= respDataLen + 2 cubre tanto ROM (4 bytes) como stub (2 bytes).
    if (resp.body.length < respDataLen + 2) {
      throw EspLoaderException(
        _t(
          'Respuesta incompleta en "$description" (${resp.body.length} bytes)',
          'Incomplete response in "$description" (${resp.body.length} bytes)',
        ),
      );
    }
    final status = resp.body[respDataLen];
    final errorCode = resp.body[respDataLen + 1];
    if (status != 0) {
      final detail = _romErrorDetail(errorCode);
      throw EspLoaderException(
        _t(
          'Fallo en "$description": $detail',
          'Failed during "$description": $detail',
        ),
      );
    }
    return resp;
  }

  /// Sincroniza con el bootloader ROM (envía 0x07 0x07 0x12 0x20 + 32x 0x55).
  Future<void> sync({int attempts = 7}) async {
    final payload = Uint8List(36);
    payload[0] = 0x07;
    payload[1] = 0x07;
    payload[2] = 0x12;
    payload[3] = 0x20;
    payload.fillRange(4, 36, 0x55);

    EspLoaderException? lastError;
    for (var i = 0; i < attempts; i++) {
      try {
        await command(
          EspCmd.sync,
          payload,
          timeout: _delay(fastTimings ? 100 : 300),
        );
        // El ROM responde hasta 7 paquetes extra de SYNC: drenarlos brevemente.
        for (var j = 0; j < 7; j++) {
          final extra = await _nextPacket(_delay(fastTimings ? 5 : 40));
          if (extra == null) break;
        }
        return;
      } on EspLoaderException catch (e) {
        lastError = e;
      }
    }
    throw lastError ??
        EspLoaderException(
          _t(
            'No respondió a SYNC en el bootloader.',
            'No response to bootloader SYNC.',
          ),
        );
  }

  /// Lee un registro de 32 bits (usado para detectar el chip ESP32).
  Future<int> readReg(int address) async {
    final resp = await checkCommand(
      _t('leer registro', 'read register'),
      EspCmd.readReg,
      packUint32s([address]),
    );
    return resp.value;
  }

  /// Habilita el controlador SPI flash (8 bytes en el ROM del ESP32).
  Future<void> spiAttach() async {
    await checkCommand(
      _t('conectar SPI flash', 'attach SPI flash'),
      EspCmd.spiAttach,
      packUint32s([0, 0]),
    );
  }

  /// Configura parámetros estándar de la flash SPI (4 MB por defecto).
  Future<void> spiSetParams({int totalSizeBytes = 4 * 1024 * 1024}) async {
    await checkCommand(
      _t('configurar parámetros SPI', 'configure SPI parameters'),
      EspCmd.spiSetParams,
      packUint32s([
        0, // id
        totalSizeBytes,
        64 * 1024, // block size
        4 * 1024, // sector size
        256, // page size
        0xFFFF, // status mask
      ]),
    );
  }

  /// Cambia el baud rate en el ROM (el segundo parámetro debe ser 0 para ROM).
  Future<void> changeBaud(int newBaud) async {
    await checkCommand(
      _t('cambiar velocidad a $newBaud', 'change baud rate to $newBaud'),
      EspCmd.changeBaudrate,
      packUint32s([newBaud, 0]),
    );
    await transport.setBaudRate(newBaud);
    await Future<void>.delayed(_delay(50));
    _packetQueue.clear();
    _decoder.reset();
  }

  /// Inicia una descarga comprimida (zlib) y borra la región en flash.
  Future<int> flashDeflBegin({
    required int uncompressedSize,
    required int compressedSize,
    required int offset,
  }) async {
    final numBlocks =
        (compressedSize + romFlashWriteSize - 1) ~/ romFlashWriteSize;
    final eraseBlocks =
        (uncompressedSize + romFlashWriteSize - 1) ~/ romFlashWriteSize;
    // El ROM del ESP32 espera el tamaño sin comprimir redondeado a bloque.
    final writeSize = eraseBlocks * romFlashWriteSize;

    // El ROM borra toda la región al recibir este comando: dar timeout amplio.
    final seconds = ((writeSize / (1024 * 1024)) * 40).ceil().clamp(10, 120);
    await checkCommand(
      _t(
        'iniciar escritura comprimida (borrado flash)',
        'begin compressed write (flash erase)',
      ),
      EspCmd.flashDeflBegin,
      packUint32s([writeSize, numBlocks, romFlashWriteSize, offset]),
      timeout: Duration(seconds: seconds),
    );
    return numBlocks;
  }

  /// Envía un bloque comprimido con reintentos.
  Future<void> flashDeflBlock(
    Uint8List compressedChunk,
    int seq, {
    int maxRetries = 3,
  }) async {
    final header = packUint32s([compressedChunk.length, seq, 0, 0]);
    final payload = Uint8List(16 + compressedChunk.length)
      ..setRange(0, 16, header)
      ..setRange(16, 16 + compressedChunk.length, compressedChunk);
    final csum = checksum(compressedChunk);

    EspLoaderException? lastError;
    for (var attempt = 0; attempt < maxRetries; attempt++) {
      try {
        await checkCommand(
          _t('escribir bloque #$seq', 'write block #$seq'),
          EspCmd.flashDeflData,
          payload,
          checksum: csum,
          timeout: const Duration(seconds: 5),
        );
        return;
      } on EspLoaderException catch (e) {
        lastError = e;
      }
    }
    throw lastError!;
  }

  /// Pide al ROM el MD5 de [size] bytes escritos en [offset].
  /// En el ROM del ESP32 el cuerpo contiene 32 caracteres ASCII hex + estado.
  Future<String> flashMd5(int offset, int size) async {
    final seconds = ((size / (1024 * 1024)) * 12).ceil().clamp(8, 60);
    final resp = await checkCommand(
      _t('verificar MD5 en flash', 'verify MD5 in flash'),
      EspCmd.spiFlashMd5,
      packUint32s([offset, size, 0, 0]),
      respDataLen: 32,
      timeout: Duration(seconds: seconds),
    );
    return ascii.decode(resp.body.sublist(0, 32)).toLowerCase();
  }

  Future<Uint8List?> _nextPacket(Duration timeout) async {
    if (_packetQueue.isNotEmpty) return _packetQueue.removeFirst();
    final completer = Completer<void>();
    _packetWaiter = completer;
    try {
      await completer.future.timeout(timeout);
    } on TimeoutException {
      if (identical(_packetWaiter, completer)) _packetWaiter = null;
      return null;
    }
    return _packetQueue.isNotEmpty ? _packetQueue.removeFirst() : null;
  }
}
