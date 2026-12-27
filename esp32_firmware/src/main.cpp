// Firmware de ejemplo: ESP32 <-> app Android por USB (UART0 a 115200 baud).
//
// Protocolo: una línea JSON por mensaje, terminada en '\n'.
//   App -> ESP32:
//     {"cmd":"ping"}
//     {"cmd":"led","value":1}
//     {"cmd":"relay","ch":1,"value":0}
//     {"cmd":"rate","ms":200}            // periodo de envío de datos
//     {"cmd":"stream","value":0}         // pausar/reanudar telemetría
//   ESP32 -> App:
//     {"type":"hello","fw":"1.0.0","chip":"ESP32"}
//     {"type":"ack","cmd":"led","ok":true}
//     {"type":"error","msg":"..."}
//     {"type":"data","t":12345,"temp":24.6,"adc":1873,"hall":3}
//   Cualquier texto que no sea JSON (por ejemplo logs) la app lo muestra en la Terminal.

#include <Arduino.h>
#include <ArduinoJson.h>

static const char *FW_VERSION = "1.0.0";

static const int LED_PIN = 2;      // LED azul integrado en la mayoría de DevKit
static const int ADC_PIN = 34;     // Solo entrada; queda flotante si no hay nada conectado
static const int RELAY_PINS[] = {26, 27};  // Cambia según tu hardware
static const int RELAY_COUNT = sizeof(RELAY_PINS) / sizeof(RELAY_PINS[0]);

static uint32_t sendPeriodMs = 200;
static bool streaming = true;
static uint32_t lastSend = 0;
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
  doc["chip"] = "ESP32";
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
    digitalWrite(LED_PIN, value ? HIGH : LOW);
    sendAck("led", true);
  } else if (strcmp(cmd, "relay") == 0) {
    int ch = doc["ch"] | 0;  // 1..RELAY_COUNT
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
  } else {
    sendError("comando_desconocido");
  }
}

static void sendTelemetry() {
  float t = millis() / 1000.0f;
  JsonDocument doc;
  doc["type"] = "data";
  doc["t"] = millis();
  // Valores simulados (no hay sensores conectados todavía): onda suave + ruido.
  doc["temp"] = serialized(String(24.0f + 2.0f * sinf(t / 5.0f) + random(-10, 10) / 50.0f, 2));
  doc["hum"] = serialized(String(55.0f + 8.0f * cosf(t / 7.0f) + random(-10, 10) / 20.0f, 1));
  doc["adc"] = analogRead(ADC_PIN);  // lectura real de GPIO34 (0..4095)
  sendJson(doc);
}

void setup() {
  Serial.begin(115200);
  Serial.setRxBufferSize(1024);
  pinMode(LED_PIN, OUTPUT);
  digitalWrite(LED_PIN, LOW);
  for (int i = 0; i < RELAY_COUNT; i++) {
    pinMode(RELAY_PINS[i], OUTPUT);
    digitalWrite(RELAY_PINS[i], LOW);
  }
  analogReadResolution(12);
  randomSeed(esp_random());
  delay(200);
  Serial.println("ESP32 listo (log de texto plano)");
  sendHello();
}

void loop() {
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
  if (streaming && now - lastSend >= sendPeriodMs) {
    lastSend = now;
    sendTelemetry();
  }
}
