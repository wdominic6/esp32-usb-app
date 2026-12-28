"""Firmware de ejemplo en MicroPython para Raspberry Pi Pico / Pico W / Pico 2.

Copia este archivo como `main.py` en tu Raspberry Pi Pico (con MicroPython
instalado) y conéctala al teléfono Android con un cable USB OTG.

Habla el mismo protocolo JSON por líneas que la app Android:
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

FW_VERSION = "1.1.0-mpy"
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
rx_buf = ""


def send_json(obj):
    sys.stdout.write(json.dumps(obj) + "\n")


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


sys.stdout.write("Raspberry Pi Pico MicroPython lista\n")
send_hello()

while True:
    while poll.poll(0):
        ch = sys.stdin.read(1)
        if not ch:
            break
        if ch in ("\n", "\r"):
            if rx_buf:
                handle_line(rx_buf)
                rx_buf = ""
        elif len(rx_buf) < 512:
            rx_buf += ch
        else:
            rx_buf = ""
            send_error("linea_demasiado_larga")

    now = time.ticks_ms()
    if streaming and time.ticks_diff(now, last_send) >= send_period_ms:
        last_send = now
        send_telemetry()

    time.sleep_ms(5)
