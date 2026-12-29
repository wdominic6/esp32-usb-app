# PocketMCU — ESP32 / Raspberry Pi Pico / Arduino (Android · USB OTG + BLE + OTA)

App **Android (Flutter)** para conectar, monitorear, controlar, graficar y flashear:
- **ESP32 (`ESP32-D0WD-V3`)** — por **USB OTG** o **BLE (Nordic UART + OTA inalámbrica)**
- **Raspberry Pi Pico (`RP2040`, `Pico W`, `Pico 2` / `RP2350`, `Pico 2 W`)** — por **USB OTG** (y **BLE** en Pico W / Pico 2 W)
- **Arduino Uno / Nano (`ATmega328P`)** — por **USB OTG** (y **BLE** con módulo externo `HM-10` / `JDY-23` / `AT-09`)

## Funciones
1. **Terminal serial:** monitor en vivo por USB OTG o BLE con autoscroll, vista HEX y envío de comandos/texto.
2. **Panel de control:** LED integrado (`GPIO2` en ESP32, `GP25 / LED` en Pico, `D13` en Arduino), 2 relés (`GPIO26`/`GPIO27`, `GP14`/`GP15` o `D7`/`D8`), Ping, reinicio, entrada a `BOOTSEL` (Pico) y control de frecuencia de telemetría.
3. **Gráficas en tiempo real:** grafica dinámicamente cualquier variable numérica enviada en los mensajes JSON `{"type":"data",...}`.
4. **Flasheador integrado (sin PC):**
   - **ESP32 (`.bin`):**
     - **USB OTG (ROM):** protocolo serial del bootloader ROM (`SLIP`, `SYNC`, `SPI_ATTACH`, `CHANGE_BAUDRATE`, escritura comprimida `FLASH_DEFL` y verificación `MD5`).
     - **BLE OTA (sin cables):** envía `firmware.bin` por GATT con control de flujo por ventana (`4096 B`) y verificación `MD5` integrada. *(Requiere haber flasheado una primera vez `firmware_merged.bin` v1.3.0+ por USB OTG para instalar la tabla de particiones `min_spiffs` con slots OTA.)*
   - **Raspberry Pi Pico (`.uf2`):** valida bloques UF2 y chip destino (`RP2040` / `RP2350`), detecta `BOOTSEL` (`0x2E8A`) y copia el `.uf2` a la unidad `RPI-RP2` / `RP2350` vía USB OTG.
   - **Arduino Uno / Nano (`.hex`):** parser Intel HEX + protocolo **STK500v1** (Optiboot `115200 baud` y bootloader antiguo de Nano `57600 baud`) con verificación byte a byte vía USB OTG.
5. **Interfaz Hardware Lab (v1.4.0+):** tema moderno **Oscuro y Claro** inspirado en un osciloscopio de laboratorio con selector rápido en la barra superior, insignias de transporte/pines en tipografía monoespaciada y consola integrada. [Design System en Figma](https://www.figma.com/design/nJYonX2nsFcYL1QItwB1V0).
6. **Idioma Español / Inglés (v1.6.0+):** selector rápido **`ES` / `EN`** en la barra superior que cambia toda la interfaz en vivo (pestañas, modal USB OTG / BLE, terminal, control, gráficas, flasheador y mensajes de estado) sin dependencias adicionales.

## Perfiles BLE soportados
- **Nordic UART Service (NUS):** `6e400001-b5a3-f393-e0a9-e50e24dcca9e` (RX `...0002`, TX `...0003`) — **ESP32**, **Pico W**, **Pico 2 W** (C++ y MicroPython).
- **HM-10 / JDY-23 / AT-09:** `0000ffe0-...` (`ffe1` / `ffe2`) — **Arduino Uno/Nano** (y Pico sin W) con módulo externo en `D10` (RX ← módulo TX) y `D11` (TX → módulo RX, 9600 baud). *Usa divisor de voltaje 5V→3.3V en la línea TX de Arduino si tu módulo no es tolerante a 5V.*
- **ESP32 BLE OTA:** `4fafc201-1fb5-459e-8fcc-c5c9c331914b` (Ctrl `...0202`, Data `...0203`).

## Estructura del repositorio
- `esp32_usb_app/` — App Android **PocketMCU** en Flutter (`com.wdominic.pocketmcu`; `usb_serial`, `universal_ble`, `flutter_riverpod`, `fl_chart`, `file_picker`, `crypto`).
- `esp32_firmware/` — Firmware v1.3.0 para ESP32 en PlatformIO (`min_spiffs.csv`, USB + BLE NUS + BLE OTA).
- `pico_firmware/` — Firmware v1.3.0 para Pico / Pico W / Pico 2 / Pico 2 W en PlatformIO (`.uf2`; BLE NUS en Pico W / 2 W).
- `pico_micropython/` — Script `main.py` v1.3.0 en MicroPython (USB + BLE NUS opcional en Pico W / 2 W).
- `arduino_firmware/` — Firmware v1.3.0 para Arduino Uno y Nano en PlatformIO (`.hex`, USB + HM-10/JDY-23 opcional en `D10`/`D11`).

## Instalación rápida (desde Releases)
1. En **Releases → Assets** (`v1.6.0`), descarga e instala **`pocketmcu-arm64.apk`** (recomendado para la mayoría de teléfonos Android modernos) o **`pocketmcu-armeabi-v7a.apk`** (teléfonos antiguos de 32 bits).
   > **Si actualizas desde `v1.4.0` o anterior:** como el `applicationId` cambió a `com.wdominic.pocketmcu`, Android instalará **PocketMCU** como app nueva. Desinstala la versión anterior una sola vez y vuelve a conceder los permisos USB/BLE.
2. **ESP32:**
   - **Primera carga (USB OTG):** descarga `firmware_merged.bin` → **Flashear → ESP32 (.bin) → USB OTG (ROM)** en modo **Imagen completa (`0x0`)**.
   - **Siguientes cargas sin cables (BLE OTA):** conecta el ESP32 desde la pestaña **BLE (Sin cables)**, ve a **Flashear → ESP32 (.bin) → BLE OTA**, elige `firmware.bin` *(no `firmware_merged.bin`)* y pulsa **Flashear por BLE OTA**.
3. **Raspberry Pi Pico:** descarga `pico_firmware.uf2`, `picow_firmware.uf2`, `pico2_firmware.uf2` o `pico2w_firmware.uf2` (o copia `pico_micropython/main.py` si usas MicroPython). Flashea el `.uf2` por USB OTG en modo **BOOTSEL**; en **Pico W / 2 W** luego puedes conectarte por **BLE** (`PicoW-USB-BLE`, `Pico2W-USB-BLE` o `Pico-MPY-BLE`).
4. **Arduino Uno / Nano:** descarga `arduino_uno_firmware.hex` (o `arduino_nano_old_firmware.hex`), flashea por **USB OTG** en **Flashear → Arduino (.hex)** y opcionalmente conecta un módulo **HM-10 / JDY-23** en `D10`/`D11` (`9600 baud`) para usarlo por **BLE**.
