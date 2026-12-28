// Firmware de ejemplo: Raspberry Pi Pico (RP2040 / Pico W / Pico 2 / Pico 2 W)
// <-> app Android por USB CDC y (en Pico W / Pico 2 W) por BLE (NUS).
//
// Habla exactamente el mismo protocolo JSON por líneas que el ESP32 y Arduino:
//   App -> Pico:
//     {"cmd":"ping"}
//     {"cmd":"hello"}
//     {"cmd":"led","value":1}
//     {"cmd":"relay","ch":1,"value":0}
//     {"cmd":"rate","ms":200}
//     {"cmd":"stream","value":1}
//     {"cmd":"reset"}
//     {"cmd":"bootsel"}
//   Pico -> App:
//     {"type":"hello","fw":"1.3.0","chip":"RP2040-W","board":"pico","relays":2,"ble":true}
//     {"type":"ack","cmd":"led","ok":true}
//     {"type":"data","t":12345,"temp":26.4,"adc":1840}

#include <Arduino.h>
#include <ArduinoJson.h>

#ifdef PICO_HAS_BLE
#include <BLE.h>
#endif

#ifndef PICO_BOARD_LABEL
#define PICO_BOARD_LABEL "RP2040"
#endif

#ifndef PICO_BLE_NAME
#define PICO_BLE_NAME "Pico-USB-BLE"
#endif

static const char *FW_VERSION = "1.3.0";

static const int ADC_PIN = 26;             // GP26 / ADC0
static const int RELAY_PINS[] = {14, 15};  // GP14 y GP15
static const int RELAY_COUNT = sizeof(RELAY_PINS) / sizeof(RELAY_PINS[0]);

static uint32_t sendPeriodMs = 200;
static bool streaming = true;
static uint32_t lastSend = 0;
static bool usbHelloSent = false;
static String usbRxLine;

#ifdef PICO_HAS_BLE
// RX 256 B para comandos JSON completos; TX 20 B para encajar en MTU BLE por defecto.
static BLEServiceUART bleUart(256, 20);
static bool bleHelloSent = false;
static String bleRxLine;
#endif

static void sendJson(JsonDocument &doc) {
  String out;
  serializeJson(doc, out);
  out += '\n';

  if (Serial) {
    Serial.print(out);
  }
#ifdef PICO_HAS_BLE
  if (bleUart) {
    bleUart.write(reinterpret_cast<const uint8_t *>(out.c_str()), out.length());
  }
#endif
}

static void sendAck(const char *cmd, bool ok) {
  JsonDocument doc;
  doc["type"] = "ack";
  doc["cmd"] = cmd;
  doc["ok"] = ok;
  sendJson(doc);
}

static void sendError(const char *msg) {
  JsonDocument doc;
  doc["type"] = "error";
  doc["msg"] = msg;
  sendJson(doc);
}

static void sendHello() {
  JsonDocument doc;
  doc["type"] = "hello";
  doc["fw"] = FW_VERSION;
  doc["chip"] = PICO_BOARD_LABEL;
  doc["board"] = "pico";
  doc["relays"] = RELAY_COUNT;
#ifdef PICO_HAS_BLE
  doc["ble"] = true;
#else
  doc["ble"] = false;
#endif
  sendJson(doc);
}

static void handleLine(const String &line) {
  JsonDocument doc;
  DeserializationError err = deserializeJson(doc, line);
  if (err) {
    sendError("json_invalido");
    return;
  }
  const char *cmd = doc["cmd"] | "";

  if (strcmp(cmd, "ping") == 0) {
    sendAck("ping", true);
  } else if (strcmp(cmd, "hello") == 0) {
    sendHello();
  } else if (strcmp(cmd, "led") == 0) {
    int value = doc["value"] | 0;
    digitalWrite(LED_BUILTIN, value ? HIGH : LOW);
    sendAck("led", true);
  } else if (strcmp(cmd, "relay") == 0) {
    int ch = doc["ch"] | 0;
    int value = doc["value"] | 0;
    if (ch < 1 || ch > RELAY_COUNT) {
      sendError("canal_relay_invalido");
      return;
    }
    digitalWrite(RELAY_PINS[ch - 1], value ? HIGH : LOW);
    sendAck("relay", true);
  } else if (strcmp(cmd, "rate") == 0) {
    uint32_t ms = doc["ms"] | 200;
    sendPeriodMs = constrain(ms, (uint32_t)20, (uint32_t)10000);
    sendAck("rate", true);
  } else if (strcmp(cmd, "stream") == 0) {
    streaming = (doc["value"] | 1) != 0;
    sendAck("stream", true);
  } else if (strcmp(cmd, "reset") == 0) {
    sendAck("reset", true);
    if (Serial) Serial.flush();
    delay(80);
    rp2040.reboot();
  } else if (strcmp(cmd, "bootsel") == 0) {
    sendAck("bootsel", true);
    if (Serial) Serial.flush();
    delay(80);
    rp2040.rebootToBootloader();
  } else {
    sendError("comando_desconocido");
  }
}

static void sendTelemetry() {
  JsonDocument doc;
  doc["type"] = "data";
  doc["t"] = millis();
  doc["temp"] = serialized(String(analogReadTemp(), 2));
  doc["adc"] = analogRead(ADC_PIN);
  sendJson(doc);
}

static void pollStream(Stream &stream, String &buf) {
  while (stream.available()) {
    char c = static_cast<char>(stream.read());
    if (c == '\n' || c == '\r') {
      if (buf.length() > 0) {
        handleLine(buf);
        buf = "";
      }
    } else if (buf.length() < 512) {
      buf += c;
    } else {
      buf = "";
      sendError("linea_demasiado_larga");
    }
  }
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  digitalWrite(LED_BUILTIN, LOW);
  for (int i = 0; i < RELAY_COUNT; i++) {
    pinMode(RELAY_PINS[i], OUTPUT);
    digitalWrite(RELAY_PINS[i], LOW);
  }
  analogReadResolution(12);

#ifdef PICO_HAS_BLE
  BLE.begin(PICO_BLE_NAME);
  BLE.server()->addService(&bleUart);
  BLE.startAdvertising();
  bleUart.setAutoflush(30);
#endif
}

void loop() {
  if (Serial && !usbHelloSent) {
    usbHelloSent = true;
    Serial.println("Raspberry Pi Pico lista (USB + protocol JSON)");
    sendHello();
  } else if (!Serial) {
    usbHelloSent = false;
  }

#ifdef PICO_HAS_BLE
  if (bleUart && !bleHelloSent) {
    bleHelloSent = true;
    delay(200);
    sendHello();
  } else if (!bleUart) {
    bleHelloSent = false;
  }
#endif

  pollStream(Serial, usbRxLine);
#ifdef PICO_HAS_BLE
  pollStream(bleUart, bleRxLine);
#endif

  bool anyClient = bool(Serial);
#ifdef PICO_HAS_BLE
  anyClient = anyClient || bool(bleUart);
#endif

  uint32_t now = millis();
  if (anyClient && streaming && now - lastSend >= sendPeriodMs) {
    lastSend = now;
    sendTelemetry();
  }
}
