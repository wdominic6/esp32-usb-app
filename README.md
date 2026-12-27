# ESP32 USB — App Android (Flutter) + Firmware de ejemplo

App **Android (Flutter)** para conectar un **ESP32 clásico (`ESP32-D0WD-V3`)** al teléfono mediante **cable USB OTG**, sin Wi-Fi ni Bluetooth.

## Funciones
1. **Terminal serial:** monitor en vivo con autoscroll, vista HEX y envío de comandos/texto.
2. **Panel de control:** encender/apagar el LED integrado (`GPIO2`), 2 relés (`GPIO26`/`GPIO27`), Ping, reinicio por RTS y control de frecuencia de telemetría.
3. **Gráficas en tiempo real:** grafica dinámicamente cualquier variable numérica enviada en los mensajes JSON `{"type":"data",...}`.
4. **Flasheador integrado (sin PC):** implementa en Dart el protocolo serial del bootloader ROM del ESP32 (`SLIP`, `SYNC`, `SPI_ATTACH`, `CHANGE_BAUDRATE`, escritura comprimida `FLASH_DEFL` y verificación `MD5`).

## Estructura del repositorio
- `esp32_usb_app/` — App Android en Flutter (`usb_serial`, `flutter_riverpod`, `fl_chart`, `file_picker`, `crypto`).
- `esp32_firmware/` — Firmware de ejemplo en PlatformIO (framework Arduino + `ArduinoJson`).

## Protocolo JSON (115200 baud, una línea por mensaje)
**App → ESP32:**
```json
{"cmd":"ping"}
{"cmd":"hello"}
{"cmd":"led","value":1}
{"cmd":"relay","ch":1,"value":0}
{"cmd":"rate","ms":200}
{"cmd":"stream","value":1}
```

**ESP32 → App:**
```json
{"type":"hello","fw":"1.0.0","chip":"ESP32","relays":2}
{"type":"ack","cmd":"led","ok":true}
{"type":"data","t":12345,"temp":24.6,"hum":55.1,"adc":1873}
```
Cualquier línea que no sea JSON válido se muestra en la Terminal como texto plano.

## Instalación rápida (desde Releases)
1. Descarga `esp32-usb-app.apk` desde la sección **Releases** e instálalo en tu Android.
2. Descarga `firmware_merged.bin` (recomendado si tu placa tiene un firmware antiguo) o `firmware.bin` en tu teléfono.
3. Conecta tu ESP32 al teléfono con un cable/adaptador **USB OTG** y acepta el permiso USB.
4. En la pestaña **Flashear**, elige `firmware_merged.bin` (se seleccionará automáticamente **Imagen completa 0x0**) y pulsa **Flashear ESP32**.
   - *Nota:* si tu placa usa CH340 y no entra sola al bootloader, mantén presionado el botón **BOOT** al pulsar **Flashear ESP32** y suéltalo cuando aparezca *"Sincronizado con el ROM"*.

## Compilar desde código fuente
```bash
# App Android
cd esp32_usb_app
flutter pub get
flutter test
flutter build apk --release

# Firmware ESP32
cd ../esp32_firmware
pio run
```
