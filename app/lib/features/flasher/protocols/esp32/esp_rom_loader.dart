import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import '../../../../core/transport/serial_transport.dart';
import 'esp_chip.dart';
import 'slip.dart';

/// Códigos de comando del bootloader ROM del ESP32.
class EspCmd {
  static const int flashBegin = 0x02;
  static const int flashData = 0x03;
  static const int flashEnd = 0x04;
  static const int sync = 0x08;
  static const int writeReg = 0x09;
  static const int readReg = 0x0A;
  static const int spiSetParams = 0x0B;
  static const int spiAttach = 0x0D;
  static const int changeBaudrate = 0x0F;
  static const int flashDeflBegin = 0x10;
  static const int flashDeflData = 0x11;
  static const int flashDeflEnd = 0x12;
  static const int spiFlashMd5 = 0x13;
  static const int getSecurityInfo = 0x14;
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

  /// Secuencia de `esptool` usando DTR (IO0) y RTS (EN) para entrar al
  /// bootloader ROM (`ClassicReset` o `USBJTAGSerialReset`).
  Future<void> enterBootloader({bool usbJtagSerial = false}) async {
    if (usbJtagSerial) {
      await transport.setRTS(false);
      await transport.setDTR(false);
      await Future<void>.delayed(_delay(100));
      await transport.setDTR(true);
      await transport.setRTS(false);
      await Future<void>.delayed(_delay(100));
      await transport.setRTS(true);
      await transport.setDTR(false);
      await transport.setRTS(true);
      await Future<void>.delayed(_delay(100));
      await transport.setDTR(false);
      await transport.setRTS(false);
      await Future<void>.delayed(_delay(50));
    } else {
      await transport.setDTR(false);
      await transport.setRTS(true);
      await Future<void>.delayed(_delay(100));
      await transport.setDTR(true);
      await transport.setRTS(false);
      await Future<void>.delayed(_delay(50));
      await transport.setDTR(false);
      await Future<void>.delayed(_delay(50));
    }
    _packetQueue.clear();
    _decoder.reset();
  }

  /// Reinicio normal para arrancar el firmware recién cargado.
  Future<void> hardReset({bool usbJtagSerial = false}) async {
    await transport.setDTR(false);
    await transport.setRTS(true);
    if (usbJtagSerial) {
      await Future<void>.delayed(_delay(200));
      await transport.setRTS(false);
      await Future<void>.delayed(_delay(200));
    } else {
      await Future<void>.delayed(_delay(120));
      await transport.setRTS(false);
    }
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

  /// Lee un registro de 32 bits (usado para detectar ESP32/ESP32-S2 o SWD).
  Future<int> readReg(int address) async {
    final resp = await checkCommand(
      _t('leer registro', 'read register'),
      EspCmd.readReg,
      packUint32s([address]),
    );
    return resp.value;
  }

  /// Escribe un registro de 32 bits (usado para desactivar/alimentar WDT).
  Future<void> writeReg(
    int address,
    int value, {
    int mask = 0xFFFFFFFF,
    int delayUs = 0,
  }) async {
    await checkCommand(
      _t('escribir registro', 'write register'),
      EspCmd.writeReg,
      packUint32s([address, value, mask, delayUs]),
    );
  }

  /// Consulta `GET_SECURITY_INFO` (`0x14`) para obtener el `chip_id` en chips
  /// modernos (ESP32-S3, C3, C6, C2, H2). Devuelve `null` en ESP32 clásico o
  /// ESP32-S2 (respuesta de 12 bytes sin `chip_id`).
  Future<int?> tryGetChipIdFromSecurityInfo() async {
    try {
      final resp = await command(
        EspCmd.getSecurityInfo,
        Uint8List(0),
        timeout: _delay(fastTimings ? 100 : 800),
      );
      if (resp.body.length >= 22 && resp.body[20] == 0) {
        return ByteData.sublistView(resp.body).getUint32(12, Endian.little);
      }
      return null;
    } on EspLoaderException {
      return null;
    }
  }

  /// Detecta la variante de la familia ESP32 usando `GET_SECURITY_INFO` con
  /// respaldo a `READ_REG(0x40001000)` para ESP32 clásico y ESP32-S2.
  Future<EspChipDetection> detectChip() async {
    final chipId = await tryGetChipIdFromSecurityInfo();
    if (chipId != null) {
      return EspChipDetection(
        chip: EspChipInfo.fromChipId(chipId),
        chipId: chipId,
      );
    }
    final magic = await readReg(chipDetectMagicReg);
    return EspChipDetection(
      chip: EspChipInfo.fromMagicValue(magic),
      magicValue: magic,
    );
  }

  /// Desactiva RTC WDT y activa autofeed de SWD cuando se flashea por
  /// USB-Serial/JTAG en ESP32-S3 / ESP32-C3 (secuencia oficial de `esptool`).
  Future<void> disableWatchdogs(EspChipInfo chip) async {
    final wdtProtect = chip.rtcWdtProtectReg;
    final wdtConfig0 = chip.rtcWdtConfig0Reg;
    final swdProtect = chip.rtcSwdProtectReg;
    final swdConf = chip.rtcSwdConfReg;
    if (!chip.disableWatchdogsOnUsbJtag ||
        wdtProtect == null ||
        wdtConfig0 == null ||
        swdProtect == null ||
        swdConf == null) {
      return;
    }

    await writeReg(wdtProtect, EspChipInfo.rtcWdtWkey);
    await writeReg(wdtConfig0, 0);
    await writeReg(wdtProtect, 0);

    await writeReg(swdProtect, EspChipInfo.rtcSwdWkey);
    final currentSwd = await readReg(swdConf);
    await writeReg(swdConf, currentSwd | EspChipInfo.rtcSwdAutoFeedEn);
    await writeReg(swdProtect, 0);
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
  ///
  /// En ESP32-S2/S3/C3/C6/C2/H2 el ROM (`--no-stub`) espera un 5.º uint32
  /// (`encrypt = 0`, 20 bytes en total); en ESP32 clásico espera 16 bytes.
  Future<int> flashDeflBegin({
    required int uncompressedSize,
    required int compressedSize,
    required int offset,
    bool includeEncryptArg = false,
  }) async {
    final numBlocks =
        (compressedSize + romFlashWriteSize - 1) ~/ romFlashWriteSize;
    final eraseBlocks =
        (uncompressedSize + romFlashWriteSize - 1) ~/ romFlashWriteSize;
    // El ROM del ESP32 espera el tamaño sin comprimir redondeado a bloque.
    final writeSize = eraseBlocks * romFlashWriteSize;

    final args = includeEncryptArg
        ? [writeSize, numBlocks, romFlashWriteSize, offset, 0]
        : [writeSize, numBlocks, romFlashWriteSize, offset];

    // El ROM borra toda la región al recibir este comando: dar timeout amplio.
    final seconds = ((writeSize / (1024 * 1024)) * 40).ceil().clamp(10, 120);
    await checkCommand(
      _t(
        'iniciar escritura comprimida (borrado flash)',
        'begin compressed write (flash erase)',
      ),
      EspCmd.flashDeflBegin,
      packUint32s(args),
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
