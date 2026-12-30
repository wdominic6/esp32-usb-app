/// Supported microcontroller families in PocketMCU.
enum BoardType {
  esp32('ESP32'),
  pico('Raspberry Pi Pico'),
  arduino('Arduino');

  const BoardType(this.label);
  final String label;
}
