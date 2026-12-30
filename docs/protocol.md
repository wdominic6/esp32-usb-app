# PocketMCU — Protocolos, UUIDs BLE y Pinout

Referencia técnica del protocolo JSON-por-líneas, los perfiles BLE, el mapeo de pines y los flasheadores integrados de **PocketMCU**.

---

## 1. Protocolo JSON por líneas (USB OTG y BLE UART)

Todos los mensajes viajan como líneas UTF-8 terminadas en `\n` (tolera `\r\n` y bytes inválidos de arranque del ROM).

### Mensajes enviados por la placa → App

| `type` | Ejemplo | Uso en la app |
|---|---|---|
| `hello` | `{"type":"hello","fw":"1.3.0","chip":"ESP32-D0WD-V3","board":"esp32","relays":2}` | Autodetecta familia de placa (`esp32`, `pico`, `arduino`), muestra chip/versión de firmware y configura el número de relés. |
| `data` | `{"type":"data","t":12345,"temp":24.5,"adc":1800}` | Alimenta las gráficas en tiempo real (`ChartsController`); cualquier clave numérica distinta de `type` y `t` se convierte en una serie. |
| `ack` | `{"type":"ack","cmd":"led","ok":true}` | Muestra confirmación del último comando en `ControlPage`. |
| `error` | `{"type":"error","msg":"unknown cmd"}` | Muestra el error reportado por el firmware en el campo `ACK`. |
| *(cualquier texto)* | `Boot OK` | Se trata como `LogLine` y se muestra en la Terminal. |

### Comandos enviados por la App → Placa

| Comando | JSON enviado | Descripción |
|---|---|---|
| Ping | `{"cmd":"ping"}` | Comprueba conectividad con la placa. |
| Hello | `{"cmd":"hello"}` | Solicita identificación (`chip`, `fw`, `board`, `relays`). |
| LED integrado | `{"cmd":"led","value":1}` | `1` enciende, `0` apaga. |
| Relé | `{"cmd":"relay","ch":1,"value":1}` | Canal `ch` (1 o 2), `value` `1`/`0`. |
| Frecuencia | `{"cmd":"rate","ms":200}` | Intervalo de telemetría (`100`, `200`, `500`, `1000` ms). |
| Streaming | `{"cmd":"stream","value":1}` | Activa (`1`) o pausa (`0`) el envío automático de `data`. |
| Reinicio | `{"cmd":"reset"}` | Reinicia la placa (por BLE o USB según corresponda). |
| BOOTSEL (Pico) | `{"cmd":"bootsel"}` | Reinicia una Raspberry Pi Pico / Pico 2 en modo `BOOTSEL`. |

---

## 2. Perfiles y UUIDs BLE

| Perfil | Service UUID | RX (Write) | TX (Notify) | Placas |
|---|---|---|---|---|
| **Nordic UART Service (NUS)** | `6e400001-b5a3-f393-e0a9-e50e24dcca9e` | `6e400002-...` | `6e400003-...` | ESP32, Pico W, Pico 2 W (C++ y MicroPython) |
| **HM-10 / JDY-23 / AT-09** | `0000ffe0-0000-1000-8000-00805f9b34fb` | `0000ffe1-...` / `0000ffe2-...` | `0000ffe1-...` | Arduino Uno/Nano y Pico sin W con módulo externo |
| **ESP32 BLE OTA** | `4fafc201-1fb5-459e-8fcc-c5c9c331914b` | Ctrl `4fafc202-...` / Data `4fafc203-...` | Ctrl `4fafc202-...` | ESP32 con tabla de particiones `min_spiffs` |

### Detalles de ESP32 BLE OTA
- Requiere haber cargado previamente `releases/firmware/firmware_merged.bin` por USB OTG (`0x0`) para instalar la tabla de particiones `min_spiffs` (slots `app0`/`app1`).
- En actualizaciones OTA posteriores se envía únicamente `firmware.bin` *(no `firmware_merged.bin`)*.
- Control de flujo por ventana de **4096 B** con confirmación y verificación **MD5** integrada.

---

## 3. Pinout por placa

| Placa | LED integrado | Relé 1 | Relé 2 | BLE externo |
|---|---|---|---|---|
| **ESP32 (`ESP32-D0WD-V3`)** | `GPIO2` | `GPIO26` | `GPIO27` | BLE integrado (NUS + OTA) |
| **Raspberry Pi Pico / W / 2 / 2 W** | `GP25` / `LED` | `GP14` | `GP15` | Integrado en Pico W / 2 W (NUS) |
| **Arduino Uno / Nano (`ATmega328P`)** | `D13` (`LED_BUILTIN`) | `D7` | `D8` | `D10` (RX ← TX módulo), `D11` (TX → RX módulo, `9600 baud`)* |

> \* Usa un divisor de voltaje `5V → 3.3V` en la línea `TX` de Arduino si el módulo HM-10/JDY-23 no es tolerante a 5V.

---

## 4. Flasheadores integrados

| Placa | Formato | Transporte | Protocolo | Implementación |
|---|---|---|---|---|
| **ESP32 / S2 / S3 / C3 / C6 / C2 / H2** | `.bin` (`0x10000` app / `0x0` merged) | USB OTG (UART y USB-Serial/JTAG `0x303A:0x1001`) | Bootloader ROM (`SLIP`, `SYNC`, `GET_SECURITY_INFO` + respaldo `READ_REG`, WDT disable en S3/C3 USB-JTAG, `SPI_ATTACH`, `FLASH_DEFL` 16/20 B, `MD5`) | `app/lib/features/flasher/protocols/esp32/` |
| **ESP32** | `.bin` (solo app) | BLE | GATT OTA (ventana `4096 B`, `MD5`) | `app/lib/features/flasher/protocols/esp32/ble_ota_flasher.dart` |
| **Raspberry Pi Pico / 2** | `.uf2` | USB OTG (SAF) | Validación de bloques UF2 (`RP2040` / `RP2350`) + detección `0x2E8A` + copia a `RPI-RP2` / `RP2350` | `app/lib/features/flasher/protocols/pico/` |
| **Arduino Uno / Nano** | `.hex` | USB OTG | Parser Intel HEX + **STK500v1** (Optiboot `115200` / Nano antiguo `57600`) con verificación byte a byte | `app/lib/features/flasher/protocols/arduino/` |
