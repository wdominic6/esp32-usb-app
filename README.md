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
   - **ESP32 / S2 / S3 / C3 / C6 / C2 / H2 (`.bin`):** USB OTG (`SLIP`, `GET_SECURITY_INFO`, `USB-Serial/JTAG` `0x303A:0x1001`, `FLASH_DEFL` 16/20 B, `MD5`) y **BLE OTA** (ventana `4096 B` + `MD5`; requiere haber flasheado `firmware_merged.bin` una primera vez por USB OTG).
   - **Raspberry Pi Pico (`.uf2`):** valida bloques UF2 y chip destino (`RP2040` / `RP2350`), detecta `BOOTSEL` (`0x2E8A`) y copia el `.uf2` a la unidad `RPI-RP2` / `RP2350` vía USB OTG.
   - **Arduino Uno / Nano (`.hex`):** parser Intel HEX + protocolo **STK500v1** (Optiboot `115200 baud` y Nano antiguo `57600 baud`) con verificación byte a byte vía USB OTG.
5. **Interfaz Hardware Lab (v1.4.0+):** tema **Oscuro y Claro** inspirado en un osciloscopio de laboratorio con selector rápido en la barra superior. [Design System en Figma](https://www.figma.com/design/nJYonX2nsFcYL1QItwB1V0).
6. **Idioma Español / Inglés (v1.6.0+), persistencia nativa y Wakelock:** selector **`ES` / `EN`** en la barra superior; idioma, tema y baud rate se guardan en Android (`SharedPreferences` vía `MethodChannel`, cero paquetes extra) y la pantalla se mantiene encendida (`FLAG_KEEP_SCREEN_ON`) durante todo el flasheo.

> Para el detalle completo del protocolo JSON, UUIDs BLE, pinout y flasheadores, consulta **[`docs/protocol.md`](docs/protocol.md)**.

## Estructura del repositorio

```text
pocketmcu/
├── app/                              # App Android PocketMCU en Flutter (paquete: pocketmcu)
│   ├── lib/
│   │   ├── app/                      # AppShell (AppBar, banner, NavigationBar)
│   │   ├── core/                     # models, platform, transport, theme, l10n, widgets
│   │   └── features/                 # connection, terminal, control, charts, flasher
│   └── test/                         # unit/ (protocol, flasher, state) y widget/
├── firmware/
│   ├── esp32/                        # Firmware ESP32 (PlatformIO, min_spiffs.csv, USB + BLE + OTA)
│   ├── pico/                         # Firmware Pico / W / 2 / 2 W (PlatformIO, .uf2)
│   ├── pico_micropython/             # Script main.py en MicroPython (USB + BLE NUS en W / 2 W)
│   └── arduino/                      # Firmware Arduino Uno y Nano (PlatformIO, .hex)
├── docs/
│   └── protocol.md                   # Protocolo JSON, UUIDs BLE, pinout y flasheadores
├── releases/
│   └── firmware/                     # Binarios de firmware compilados (.bin, .uf2, .hex)
└── .github/workflows/
    ├── ci.yml                        # flutter analyze + flutter test en push/PR
    ├── firmware-ci.yml               # Compila firmwares PlatformIO + valida MicroPython
    └── attach-release-assets.yml     # Compila APKs split-per-abi y adjunta assets al Release
```

## CI y Releases

- Los **APKs** ya no se versionan dentro de git para mantener el repositorio ligero.
- Cada `push` / `pull_request` sobre `app/**` ejecuta `.github/workflows/ci.yml` (`flutter analyze` + `flutter test` + verificación de imports `material_ui`).
- Cada `push` / `pull_request` sobre `firmware/**` ejecuta `.github/workflows/firmware-ci.yml` (compila `esp32`, `pico`/`picow`/`pico2`/`pico2w`, `arduino` `uno`/`nano_old` con PlatformIO y valida sintaxis de `firmware/pico_micropython/main.py`).
- Al publicar un Release (o ejecutar `workflow_dispatch`), `.github/workflows/attach-release-assets.yml` compila `pocketmcu-arm64.apk` y `pocketmcu-armeabi-v7a.apk` firmados con el keystore persistente (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) y los adjunta junto con `releases/firmware/*` y `firmware/pico_micropython/main.py` (como `pico_micropython_main.py`).

## Instalación rápida (desde Releases)
1. En **Releases → Assets**, descarga e instala **`pocketmcu-arm64.apk`** (recomendado para la mayoría de teléfonos Android modernos) o **`pocketmcu-armeabi-v7a.apk`** (teléfonos antiguos de 32 bits).
   > **Si actualizas desde `v1.6.0` o anterior:** como el `applicationId` cambió a `com.wdominic.pocketmcu` en `v1.5.0` y las compilaciones anteriores usaban firma `debug`, desinstala la versión anterior una última vez antes de instalar la próxima release firmada con certificado persistente. Las actualizaciones posteriores sí se instalarán encima sin desinstalar.
2. **ESP32:**
   - **Primera carga (USB OTG):** descarga `firmware_merged.bin` → **Flashear → ESP32 (.bin) → USB OTG (ROM)** en modo **Imagen completa (`0x0`)**.
   - **Siguientes cargas sin cables (BLE OTA):** conecta el ESP32 desde la pestaña **BLE (Sin cables)**, ve a **Flashear → ESP32 (.bin) → BLE OTA**, elige `firmware.bin` *(no `firmware_merged.bin`)* y pulsa **Flashear por BLE OTA**.
3. **Raspberry Pi Pico:** descarga `pico_firmware.uf2`, `picow_firmware.uf2`, `pico2_firmware.uf2` o `pico2w_firmware.uf2` (o copia `firmware/pico_micropython/main.py` si usas MicroPython). Flashea el `.uf2` por USB OTG en modo **BOOTSEL**; en **Pico W / 2 W** luego puedes conectarte por **BLE** (`PicoW-USB-BLE`, `Pico2W-USB-BLE` o `Pico-MPY-BLE`).
4. **Arduino Uno / Nano:** descarga `arduino_uno_firmware.hex` (o `arduino_nano_old_firmware.hex`), flashea por **USB OTG** en **Flashear → Arduino (.hex)** y opcionalmente conecta un módulo **HM-10 / JDY-23** en `D10`/`D11` (`9600 baud`) para usarlo por **BLE**.
