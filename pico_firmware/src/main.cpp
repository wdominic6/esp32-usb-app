// Firmware de ejemplo: Raspberry Pi Pico (RP2040 / Pico W / Pico 2) <-> Android por USB CDC.
//
// Habla exactamente el mismo protocolo JSON por líneas que el firmware del ESP32:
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
//     {"type":"hello","fw":"1.1.0","chip":"RP2040","board":"pico","relays":2}
//     {"type":"ack","cmd":"led","ok":true}
//     {"type":"data","t":12345,"temp":26.4,"adc":1840}

#include <Arduino.h>
#include <ArduinoJson.h>

#ifndef PICO_BOARD_LABEL
#define PICO_BOARD_LABEL "RP2040"
#endif

static const char *FW_VERSION = "1.1.0";

static const int ADC_PIN = 26;             // GP26 / ADC0
static const int RELAY_PINS[] = {14, 15};  // GP14 y GP15
static const int RELAY_COUNT = sizeof(RELAY_PINS) / sizeof(RELAY_PINS[0]);

static uint32_t sendPeriodMs = 200;
static bool streaming = true;
static uint32_t lastSend = 0;
static bool helloSent = false;
static String rxLine;

static void sendJson(JsonDocument &doc) {
  serializeJson(doc, Serial);
  Serial.print('\n');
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
    Serial.flush();
    delay(80);
    rp2040.reboot();
  } else if (strcmp(cmd, "bootsel") == 0) {
    sendAck("bootsel", true);
    Serial.flush();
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
  // Sensor de temperatura interno real del RP2040/RP2350 (sin sensores externos).
  doc["temp"] = serialized(String(analogReadTemp(), 2));
  doc["adc"] = analogRead(ADC_PIN);  // GP26 (0..4095)
  sendJson(doc);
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
}

void loop() {
  // En USB CDC nativo, Serial pasa a true cuando la app abre el puerto con DTR=true.
  if (Serial && !helloSent) {
    helloSent = true;
    Serial.println("Raspberry Pi Pico lista (log de texto plano)");
    sendHello();
  } else if (!Serial) {
    helloSent = false;
  }

  while (Serial.available()) {
    char c = (char)Serial.read();
    if (c == '\n' || c == '\r') {
      if (rxLine.length() > 0) {
        handleLine(rxLine);
        rxLine = "";
      }
    } else if (rxLine.length() < 512) {
      rxLine += c;
    } else {
      rxLine = "";
      sendError("linea_demasiado_larga");
    }
  }

  uint32_t now = millis();
  if (Serial && streaming && now - lastSend >= sendPeriodMs) {
    lastSend = now;
    sendTelemetry();
  }
}
