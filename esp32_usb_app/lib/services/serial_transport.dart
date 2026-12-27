import 'dart:typed_data';

/// Abstracción mínima de un puerto serie.
///
/// La app usa [UsbSerialTransport] (USB OTG real); los tests usan un ESP32
/// simulado que implementa esta misma interfaz, así el flasheador se puede
/// probar sin hardware.
abstract class SerialTransport {
  /// Bytes recibidos desde el dispositivo (stream broadcast).
  Stream<Uint8List> get input;

  Future<void> write(Uint8List data);

  /// DTR controla GPIO0 (IO0) en el circuito de auto-reset de las placas ESP32.
  Future<void> setDTR(bool value);

  /// RTS controla EN (reset) en el circuito de auto-reset de las placas ESP32.
  Future<void> setRTS(bool value);

  Future<void> setBaudRate(int baud);
}
