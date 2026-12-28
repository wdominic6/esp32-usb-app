# ESP32 / Raspberry Pi Pico / Arduino USB — App Android (Flutter) + Firmwares

App **Android (Flutter)** para conectar un **ESP32 (`ESP32-D0WD-V3`)**, una **Raspberry Pi Pico (`RP2040`, `Pico W`, `Pico 2` / `RP2350`)** o un **Arduino Uno / Nano (`ATmega328P`)** al teléfono mediante **cable USB OTG**, sin Wi-Fi ni Bluetooth.

## Funciones
1. **Terminal serial:** monitor en vivo con autoscroll, vista HEX y envío de comandos/texto.
2. **Panel de control:** encender/apagar el LED integrado (`GPIO2` en ESP32, `GP25 / LED` en Pico, `D13` en Arduino), 2 relés (`GPIO26`/`GPIO27`, `GP14`/`GP15` o `D7`/`D8`), Ping, reinicio, entrada a `BOOTSEL` (Pico) y control de frecuencia de telemetría.
3. **Gráficas en tiempo real:** grafica dinámicamente cualquier variable numérica enviada en los mensajes JSON `{"type":"data",...}`.
4. **Flasheador integrado (sin PC):**
   - **ESP32 (`.bin`):** protocolo serial del bootloader ROM (`SLIP`, `SYNC`, `SPI_ATTACH`, `CHANGE_BAUDRATE`, escritura comprimida `FLASH_DEFL` y verificación `MD5`).
   - **Raspberry Pi Pico (`.uf2`):** valida bloques UF2 y chip destino (`RP2040` / `RP2350`), detecta `BOOTSEL` (`0x2E8A`) y copia el `.uf2` a la unidad `RPI-RP2` / `RP2350`.
   - **Arduino Uno / Nano (`.hex`):** parser Intel HEX + protocolo **STK500v1** (Optiboot `115200 baud` y bootloader antiguo de Nano `57600 baud`) con verificación de firma AVR y lectura de comprobación byte a byte.

## Estructura del repositorio
- `esp32_usb_app/` — App Android en Flutter (`usb_serial`, `flutter_riverpod`, `fl_chart`, `file_picker`, `crypto`).
- `esp32_firmware/` — Firmware de ejemplo para ESP32 en PlatformIO (`firmware_merged.bin` / `firmware.bin`).
- `pico_firmware/` — Firmware de ejemplo para Pico / Pico W / Pico 2 en PlatformIO (`.uf2`).
- `pico_micropython/` — Script `main.py` equivalente en MicroPython para Pico / Pico W / Pico 2.
- `arduino_firmware/` — Firmware de ejemplo para Arduino Uno y Nano en PlatformIO (`.hex`).

## Instalación rápida (desde Releases)
1. Descarga e instala `esp32-usb-app.apk` desde **Releases**.
2. **ESP32:** descarga `firmware_merged.bin` → **Flashear → ESP32 (.bin)** en modo **Imagen completa (`0x0`)**.
3. **Raspberry Pi Pico:** descarga `pico_firmware.uf2`, `picow_firmware.uf2` o `pico2_firmware.uf2` (o copia `pico_micropython/main.py` si usas MicroPython) → modo **BOOTSEL** → **Flashear → Pico (.uf2)**.
4. **Arduino Uno / Nano:** descarga `arduino_uno_firmware.hex` (o `arduino_nano_old_firmware.hex`), conecta por USB OTG, ve a **Flashear → Arduino (.hex)**, elige **Uno / Nano nuevo (115200)** o **Nano antiguo (57600)** y pulsa **Flashear Arduino**.
