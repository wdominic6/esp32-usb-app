// Firmware de ejemplo: Arduino Uno / Nano (ATmega328P) <-> Android por USB OTG.
// Optimizado para los 2 KB de RAM del ATmega328P (sin fragmentación de String).
//
// Protocolo JSON por líneas (115200 baud):
//   App -> Arduino:
//     {"cmd":"ping"}
//     {"cmd":"hello"}
//     {"cmd":"led","value":1}
//     {"cmd":"relay","ch":1,"value":0}
//     {"cmd":"rate","ms":200}
//     {"cmd":"stream","value":1}
//   Arduino -> App:
//     {"type":"hello","fw":"1.2.0","chip":"ATmega328P","board":"arduino","relays":2}
//     {"type":"ack","cmd":"led","ok":true}
//     {"type":"data","t":12345,"a0":512,"a1":480,"vcc":4.98}

#include <Arduino.h>
#include <ArduinoJson.h>

#ifndef ARDUINO_BOARD_LABEL
#define ARDUINO_BOARD_LABEL "ATmega328P"
#endif

static const char *FW_VERSION = "1.2.0";

static const uint8_t RELAY_PINS[] = {7, 8};  // D7 y D8
static const uint8_t RELAY_COUNT = sizeof(RELAY_PINS) / sizeof(RELAY_PINS[0]);

static uint32_t sendPeriodMs = 200;
static bool streaming = true;
static uint32_t lastSend = 0;

static char rxBuf[160];
static uint8_t rxLen = 0;

// Mide el voltaje real de alimentación Vcc del ATmega328P usando la referencia
// interna de 1.1V (no requiere ningún sensor externo).
static float readVccVolts() {
  ADMUX = _BV(REFS0) | _BV(MUX3) | _BV(MUX2) | _BV(MUX1);
  delayMicroseconds(500);
  ADCSRA |= _BV(ADSC);
  while (bit_is_set(ADCSRA, ADSC)) {}
  uint16_t result = ADC;
  if (result == 0) return 0.0f;
  return 1125.3f / (float)result;
}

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
  doc["chip"] = ARDUINO_BOARD_LABEL;
  doc["board"] = "arduino";
  doc["relays"] = RELAY_COUNT;
  sendJson(doc);
}

static void handleLine(const char *line) {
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
    if (ms < 50) ms = 50;
    if (ms > 10000) ms = 10000;
    sendPeriodMs = ms;
    sendAck("rate", true);
  } else if (strcmp(cmd, "stream") == 0) {
    streaming = (doc["value"] | 1) != 0;
    sendAck("stream", true);
  } else {
    sendError("comando_desconocido");
  }
}

static void sendTelemetry() {
  int a0 = analogRead(A0);
  int a1 = analogRead(A1);
  float vcc = readVccVolts();

  JsonDocument doc;
  doc["type"] = "data";
  doc["t"] = millis();
  doc["a0"] = a0;
  doc["a1"] = a1;
  doc["vcc"] = serialized(String(vcc, 2));
  sendJson(doc);
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  digitalWrite(LED_BUILTIN, LOW);
  for (uint8_t i = 0; i < RELAY_COUNT; i++) {
    pinMode(RELAY_PINS[i], OUTPUT);
    digitalWrite(RELAY_PINS[i], LOW);
  }
  delay(100);
  Serial.println(F("Arduino listo (log de texto plano)"));
  sendHello();
}

void loop() {
  while (Serial.available()) {
    char c = (char)Serial.read();
    if (c == '\n' || c == '\r') {
      if (rxLen > 0) {
        rxBuf[rxLen] = '\0';
        handleLine(rxBuf);
        rxLen = 0;
      }
    } else if (rxLen < sizeof(rxBuf) - 1) {
      rxBuf[rxLen++] = c;
    } else {
      rxLen = 0;
      sendError("linea_demasiado_larga");
    }
  }

  uint32_t now = millis();
  if (streaming && now - lastSend >= sendPeriodMs) {
    lastSend = now;
    sendTelemetry();
  }
}
