# ESP32 / Raspberry Pi Pico USB — App Android (Flutter) + Firmwares

App **Android (Flutter)** para conectar un **ESP32 clásico (`ESP32-D0WD-V3`)** o una **Raspberry Pi Pico (`RP2040`, `Pico W`, `Pico 2` / `RP2350`)** al teléfono mediante **cable USB OTG**, sin Wi-Fi ni Bluetooth.

## Funciones
1. **Terminal serial:** monitor en vivo con autoscroll, vista HEX y envío de comandos/texto.
2. **Panel de control:** encender/apagar el LED integrado (`GPIO2` en ESP32, `GP25 / LED` en Pico), 2 relés (`GPIO26`/`GPIO27` en ESP32, `GP14`/`GP15` en Pico), Ping, reinicio, entrada a `BOOTSEL` (Pico) y control de frecuencia de telemetría.
3. **Gráficas en tiempo real:** grafica dinámicamente cualquier variable numérica enviada en los mensajes JSON `{"type":"data",...}`.
4. **Flasheador integrado (sin PC):**
   - **ESP32 (`.bin`):** implementa en Dart el protocolo serial del bootloader ROM (`SLIP`, `SYNC`, `SPI_ATTACH`, `CHANGE_BAUDRATE`, escritura comprimida `FLASH_DEFL` y verificación `MD5`).
   - **Raspberry Pi Pico (`.uf2`):** valida bloques UF2 y chip destino (`RP2040` / `RP2350`), detecta el modo `BOOTSEL` por USB (`0x2E8A`) y copia el `.uf2` a la unidad `RPI-RP2` / `RP2350` usando Storage Access Framework de Android.

## Estructura del repositorio
- `esp32_usb_app/` — App Android en Flutter (`usb_serial`, `flutter_riverpod`, `fl_chart`, `file_picker`, `crypto`).
- `esp32_firmware/` — Firmware de ejemplo para ESP32 en PlatformIO (Arduino + `ArduinoJson`).
- `pico_firmware/` — Firmware de ejemplo para Raspberry Pi Pico / Pico W / Pico 2 en PlatformIO (`arduino-pico` + `ArduinoJson`, genera `.uf2`).
- `pico_micropython/` — Script `main.py` equivalente en MicroPython para Pico / Pico W / Pico 2.

## Protocolo JSON (115200 baud, una línea por mensaje)
**App → Placa:**
```json
{"cmd":"ping"}
{"cmd":"hello"}
{"cmd":"led","value":1}
{"cmd":"relay","ch":1,"value":0}
{"cmd":"rate","ms":200}
{"cmd":"stream","value":1}
{"cmd":"reset"}
{"cmd":"bootsel"}
```

**Placa → App:**
```json
{"type":"hello","fw":"1.1.0","chip":"RP2040","board":"pico","relays":2}
{"type":"ack","cmd":"led","ok":true}
{"type":"data","t":12345,"temp":26.4,"adc":1840}
```
Cualquier línea que no sea JSON válido se muestra en la Terminal como texto plano.

## Instalación rápida (desde Releases)
1. Descarga e instala `esp32-usb-app.apk` desde **Releases**.
2. **Para ESP32:** descarga `firmware_merged.bin`, conecta por USB OTG, ve a **Flashear → ESP32 (.bin)** y flashea en **Imagen completa (`0x0`)**.
3. **Para Raspberry Pi Pico:**
   - **Opción C++ (`.uf2`):** descarga `pico_firmware.uf2` (Pico RP2040), `picow_firmware.uf2` (Pico W) o `pico2_firmware.uf2` (Pico 2 RP2350). Mantén presionado **BOOTSEL** mientras conectas el cable USB OTG, ve a **Flashear → Pico (.uf2)**, elige el `.uf2` y selecciona la unidad **`RPI-RP2`** (o **`RP2350`**).
   - **Opción MicroPython:** si ya tienes MicroPython en tu Pico, copia `pico_micropython/main.py` como `main.py` y conéctala directamente por USB OTG (la app abre el puerto USB CDC con `DTR=true` automáticamente).
