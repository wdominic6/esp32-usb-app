import 'dart:typed_data';

/// Enlace abstracto hacia el servicio GATT OTA del ESP32.
///
/// La app usa una implementación sobre `universal_ble`; los tests usan un
/// ESP32 BLE simulado para validar todo el protocolo sin hardware físico.
abstract class BleOtaLink {
  int get mtu;
  Stream<Uint8List> get ctrlNotifications;
  Future<void> writeCtrl(Uint8List data);
  Future<void> writeData(Uint8List data);
  Future<void> close();
}

class BleOtaException implements Exception {
  BleOtaException(this.message);
  final String message;

  @override
  String toString() => message;
}
