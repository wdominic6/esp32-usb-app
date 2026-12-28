"""Firmware de ejemplo en MicroPython para Raspberry Pi Pico / Pico W / Pico 2 / Pico 2 W.

Copia este archivo como `main.py` en tu Raspberry Pi Pico (con MicroPython
instalado) y conéctala al teléfono Android por USB OTG o (en Pico W / Pico 2 W)
directamente por BLE (Nordic UART Service / NUS).

Habla el mismo protocolo JSON por líneas que la app:
  App -> Pico:
    {"cmd":"ping"}
    {"cmd":"hello"}
    {"cmd":"led","value":1}
    {"cmd":"relay","ch":1,"value":0}
    {"cmd":"rate","ms":200}
    {"cmd":"stream","value":1}
    {"cmd":"reset"}
    {"cmd":"bootsel"}
"""

import json
import sys
import time
import uselect
import machine
from machine import ADC, Pin

try:
    import bluetooth
except ImportError:
    bluetooth = None

FW_VERSION = "1.3.0-mpy"
CHIP_NAME = sys.platform.upper()

# "LED" funciona tanto en Pico (GP25), Pico W (CYW43) y Pico 2 / 2 W.
led = Pin("LED", Pin.OUT)
led.value(0)

relay_pins = [Pin(14, Pin.OUT), Pin(15, Pin.OUT)]
for pin in relay_pins:
    pin.value(0)

adc_ext = ADC(26)   # GP26 / ADC0
adc_temp = ADC(4)   # Sensor de temperatura interno

send_period_ms = 200
streaming = True
last_send = time.ticks_ms()

poll = uselect.poll()
poll.register(sys.stdin, uselect.POLLIN)
usb_rx_buf = ""


# --- BLE Nordic UART Service (opcional: Pico W / Pico 2 W) ---
_IRQ_CENTRAL_CONNECT = 1
_IRQ_CENTRAL_DISCONNECT = 2
_IRQ_GATTS_WRITE = 3

_FLAG_READ = 0x0002
_FLAG_WRITE_NO_RESPONSE = 0x0004
_FLAG_WRITE = 0x0008
_FLAG_NOTIFY = 0x0010

_NUS_UUID_STR = "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"
_NUS_RX_UUID_STR = "6E400002-B5A3-F393-E0A9-E50E24DCCA9E"
_NUS_TX_UUID_STR = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"


def _adv_payload(name, uuid_128_le):
    # Flags + Complete 128-bit UUID (21 bytes) en adv_data; nombre en resp_data.
    adv = bytearray(b"\x02\x01\x06\x11\x07") + uuid_128_le
    name_bytes = name.encode("utf-8")
    resp = bytearray((len(name_bytes) + 1, 0x09)) + name_bytes
    return adv, resp


class BleUart:
    def __init__(self, name="Pico-MPY-BLE"):
        self._ble = bluetooth.BLE()
        self._ble.active(True)
        self._ble.irq(self._irq)
        nus_service = (
            bluetooth.UUID(_NUS_UUID_STR),
            (
                (bluetooth.UUID(_NUS_TX_UUID_STR), _FLAG_READ | _FLAG_NOTIFY),
                (
                    bluetooth.UUID(_NUS_RX_UUID_STR),
                    _FLAG_WRITE | _FLAG_WRITE_NO_RESPONSE,
                ),
            ),
        )
        ((self._tx_handle, self._rx_handle),) = self._ble.gatts_register_services(
            (nus_service,)
        )
        self._ble.gatts_set_buffer(self._rx_handle, 256, True)
        self._connections = set()
        self._rx_buffer = bytearray()
        uuid_le = bytes(reversed(bytes.fromhex(_NUS_UUID_STR.replace("-", ""))))
        self._adv_data, self._resp_data = _adv_payload(name, uuid_le)
        self._advertise()

    def _advertise(self):
        self._ble.gap_advertise(
            100_000, adv_data=self._adv_data, resp_data=self._resp_data
        )

    def _irq(self, event, data):
        if event == _IRQ_CENTRAL_CONNECT:
            conn_handle, _, _ = data
            self._connections.add(conn_handle)
        elif event == _IRQ_CENTRAL_DISCONNECT:
            conn_handle, _, _ = data
            self._connections.discard(conn_handle)
            self._advertise()
        elif event == _IRQ_GATTS_WRITE:
            conn_handle, value_handle = data
            if conn_handle in self._connections and value_handle == self._rx_handle:
                chunk = self._ble.gatts_read(self._rx_handle)
                if chunk:
                    self._rx_buffer.extend(chunk)

    def is_connected(self):
        return bool(self._connections)

    def read_lines(self):
        lines = []
        while True:
            idx_n = self._rx_buffer.find(b"\n")
            idx_r = self._rx_buffer.find(b"\r")
            candidates = [i for i in (idx_n, idx_r) if i != -1]
            if not candidates:
                break
            idx = min(candidates)
            raw = bytes(self._rx_buffer[:idx])
            del self._rx_buffer[: idx + 1]
            if raw:
                lines.append(raw.decode("utf-8", "ignore"))
        if len(self._rx_buffer) > 512:
            self._rx_buffer[:] = b""
        return lines

    def write(self, text):
        if not self._connections:
            return
        payload = text.encode("utf-8")
        for conn_handle in list(self._connections):
            for offset in range(0, len(payload), 20):
                try:
                    self._ble.gatts_notify(
                        conn_handle, self._tx_handle, payload[offset : offset + 20]
                    )
                    if offset + 20 < len(payload):
                        time.sleep_ms(5)
                except OSError:
                    break


ble_uart = None
if bluetooth is not None:
    try:
        ble_uart = BleUart()
    except Exception:
        ble_uart = None


def send_json(obj):
    line = json.dumps(obj) + "\n"
    sys.stdout.write(line)
    if ble_uart is not None and ble_uart.is_connected():
        ble_uart.write(line)


def send_ack(cmd, ok=True):
    send_json({"type": "ack", "cmd": cmd, "ok": ok})


def send_error(msg):
    send_json({"type": "error", "msg": msg})


def send_hello():
    send_json({
        "type": "hello",
        "fw": FW_VERSION,
        "chip": CHIP_NAME,
        "board": "pico",
        "relays": len(relay_pins),
        "ble": ble_uart is not None,
    })


def read_internal_temp_c():
    reading = adc_temp.read_u16() * (3.3 / 65535.0)
    return round(27.0 - (reading - 0.706) / 0.001721, 2)


def handle_line(line):
    global send_period_ms, streaming
    try:
        doc = json.loads(line)
    except ValueError:
        send_error("json_invalido")
        return

    cmd = doc.get("cmd", "")
    if cmd == "ping":
        send_ack("ping", True)
    elif cmd == "hello":
        send_hello()
    elif cmd == "led":
        led.value(1 if doc.get("value", 0) else 0)
        send_ack("led", True)
    elif cmd == "relay":
        ch = int(doc.get("ch", 0))
        val = 1 if doc.get("value", 0) else 0
        if ch < 1 or ch > len(relay_pins):
            send_error("canal_relay_invalido")
            return
        relay_pins[ch - 1].value(val)
        send_ack("relay", True)
    elif cmd == "rate":
        ms = int(doc.get("ms", 200))
        send_period_ms = max(20, min(10000, ms))
        send_ack("rate", True)
    elif cmd == "stream":
        streaming = bool(doc.get("value", 1))
        send_ack("stream", True)
    elif cmd == "reset":
        send_ack("reset", True)
        time.sleep_ms(80)
        machine.reset()
    elif cmd == "bootsel":
        send_ack("bootsel", True)
        time.sleep_ms(80)
        machine.bootloader()
    else:
        send_error("comando_desconocido")


def send_telemetry():
    send_json({
        "type": "data",
        "t": time.ticks_ms(),
        "temp": read_internal_temp_c(),
        "adc": adc_ext.read_u16() >> 4,  # 12 bits (0..4095)
    })


sys.stdout.write("Raspberry Pi Pico MicroPython lista (USB + BLE)\n")
send_hello()

while True:
    while poll.poll(0):
        ch = sys.stdin.read(1)
        if not ch:
            break
        if ch in ("\n", "\r"):
            if usb_rx_buf:
                handle_line(usb_rx_buf)
                usb_rx_buf = ""
        elif len(usb_rx_buf) < 512:
            usb_rx_buf += ch
        else:
            usb_rx_buf = ""
            send_error("linea_demasiado_larga")

    if ble_uart is not None:
        for line in ble_uart.read_lines():
            handle_line(line)

    now = time.ticks_ms()
    if streaming and time.ticks_diff(now, last_send) >= send_period_ms:
        last_send = now
        send_telemetry()

    time.sleep_ms(5)
