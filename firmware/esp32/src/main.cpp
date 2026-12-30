// Firmware de ejemplo: ESP32 <-> app Android por USB (UART0 115200) y BLE (NUS)
// + actualización inalámbrica de firmware (OTA por BLE).
//
// Protocolo JSON por líneas ('\n'):
//   App -> ESP32:
//     {"cmd":"ping"}
//     {"cmd":"hello"}
//     {"cmd":"led","value":1}
//     {"cmd":"relay","ch":1,"value":0}
//     {"cmd":"rate","ms":200}
//     {"cmd":"stream","value":1}
//     {"cmd":"reset"}
//   ESP32 -> App:
//     {"type":"hello","fw":"1.3.0","chip":"ESP32","board":"esp32","relays":2,"ble":true,"ota":true}
//     {"type":"ack","cmd":"led","ok":true}
//     {"type":"error","msg":"..."}
//     {"type":"data","t":12345,"temp":24.6,"hum":55.1,"adc":1873}
//
// Servicio BLE UART (Nordic UART Service / NUS):
//   Service: 6e400001-b5a3-f393-e0a9-e50e24dcca9e
//   RX:      6e400002-b5a3-f393-e0a9-e50e24dcca9e  (Write / WriteNR)
//   TX:      6e400003-b5a3-f393-e0a9-e50e24dcca9e  (Notify)
//
// Servicio BLE OTA (junto a NUS):
//   Service: 4fafc201-1fb5-459e-8fcc-c5c9c331914b
//   Ctrl:    4fafc202-1fb5-459e-8fcc-c5c9c331914b  (Write / Notify)
//   Data:    4fafc203-1fb5-459e-8fcc-c5c9c331914b  (Write / WriteNR)

#include <Arduino.h>
#include <ArduinoJson.h>
#include <BLE.h>
#include <Update.h>

static const char *FW_VERSION = "1.3.0";
static const char *BLE_DEVICE_NAME = "ESP32-USB-BLE";

static const BLEUUID NUS_SVC_UUID("6e400001-b5a3-f393-e0a9-e50e24dcca9e");
static const BLEUUID NUS_RX_UUID("6e400002-b5a3-f393-e0a9-e50e24dcca9e");
static const BLEUUID NUS_TX_UUID("6e400003-b5a3-f393-e0a9-e50e24dcca9e");

static const BLEUUID OTA_SVC_UUID("4fafc201-1fb5-459e-8fcc-c5c9c331914b");
static const BLEUUID OTA_CTRL_UUID("4fafc202-1fb5-459e-8fcc-c5c9c331914b");
static const BLEUUID OTA_DATA_UUID("4fafc203-1fb5-459e-8fcc-c5c9c331914b");

static const int LED_PIN = 2;              // LED azul integrado
static const int ADC_PIN = 34;             // Solo entrada (0..4095)
static const int RELAY_PINS[] = {26, 27};  // Cambia según tu hardware
static const int RELAY_COUNT = sizeof(RELAY_PINS) / sizeof(RELAY_PINS[0]);

static uint32_t sendPeriodMs = 200;
static bool streaming = true;
static uint32_t lastSend = 0;

static String usbRxLine;
static String bleRxLine;

// --- Objetos BLE ---
static BLEServer bleServer;
static BLECharacteristic nusRxChr;
static BLECharacteristic nusTxChr;
static BLECharacteristic otaCtrlChr;
static BLECharacteristic otaDataChr;
static bool bleReady = false;
static volatile uint16_t activeConnHandle = 0;
static volatile bool hasActiveConn = false;

// --- Buffers circulares protegidos con spinlock (callback BLE -> loop()) ---
static portMUX_TYPE nusMux = portMUX_INITIALIZER_UNLOCKED;
static const size_t NUS_RING_SIZE = 512;
static uint8_t nusRing[NUS_RING_SIZE];
static size_t nusHead = 0;
static size_t nusTail = 0;
static size_t nusCount = 0;

static portMUX_TYPE otaCtrlMux = portMUX_INITIALIZER_UNLOCKED;
static const size_t OTA_CTRL_BUF_SIZE = 256;
static char otaCtrlBuf[OTA_CTRL_BUF_SIZE];
static size_t otaCtrlLen = 0;
static volatile bool otaCtrlPending = false;

static portMUX_TYPE otaDataMux = portMUX_INITIALIZER_UNLOCKED;
static const size_t OTA_DATA_RING_SIZE = 8192;
static uint8_t otaDataRing[OTA_DATA_RING_SIZE];
static size_t otaDataHead = 0;
static size_t otaDataTail = 0;
static size_t otaDataCount = 0;
static volatile bool otaDataOverflow = false;

static portMUX_TYPE otaStateMux = portMUX_INITIALIZER_UNLOCKED;
static volatile bool otaAbortRequested = false;

// --- Estado de la actualización OTA (solo se modifica desde loop()) ---
static const size_t OTA_WINDOW_BYTES = 4096;
static bool otaRunning = false;
static size_t otaTotal = 0;
static size_t otaWritten = 0;
static size_t otaNextAck = OTA_WINDOW_BYTES;

static uint16_t currentNotifyChunkSize() {
  uint16_t mtu = 23;
  if (bleReady && hasActiveConn) {
    uint16_t peerMtu = bleServer.getPeerMTU(activeConnHandle);
    if (peerMtu > mtu) mtu = peerMtu;
  }
  uint16_t usable = (mtu > 3) ? (mtu - 3) : 20;
  if (usable < 20) usable = 20;
  if (usable > 180) usable = 180;
  return usable;
}

static void bleNotifyText(BLECharacteristic &chr, const char *data, size_t len) {
  if (!bleReady || !chr || chr.getSubscribedCount() == 0) return;
  uint16_t chunkSize = currentNotifyChunkSize();
  size_t offset = 0;
  while (offset < len) {
    size_t count = len - offset;
    if (count > chunkSize) count = chunkSize;
    chr.notify(reinterpret_cast<const uint8_t *>(data + offset), count);
    offset += count;
    if (offset < len) delay(4);
  }
}

static void notifyOtaJson(const char *json) {
  if (!json) return;
  size_t len = strlen(json);
  if (len == 0) return;
  if (json[len - 1] == '\n') {
    bleNotifyText(otaCtrlChr, json, len);
    return;
  }
  String line(json);
  line += '\n';
  bleNotifyText(otaCtrlChr, line.c_str(), line.length());
}

static void notifyOtaError(const char *msg) {
  char buf[128];
  snprintf(buf, sizeof(buf), "{\"ota\":\"err\",\"msg\":\"%s\"}", msg);
  notifyOtaJson(buf);
}

static void clearOtaDataRing() {
  portENTER_CRITICAL(&otaDataMux);
  otaDataHead = 0;
  otaDataTail = 0;
  otaDataCount = 0;
  otaDataOverflow = false;
  portEXIT_CRITICAL(&otaDataMux);
}

static void abortOtaSession(const char *reason, bool sendNotify) {
  if (otaRunning) {
    Update.abort();
    otaRunning = false;
  }
  otaTotal = 0;
  otaWritten = 0;
  otaNextAck = OTA_WINDOW_BYTES;
  clearOtaDataRing();
  if (sendNotify && reason != nullptr) {
    notifyOtaError(reason);
  }
  Serial.printf("OTA cancelada: %s\n", reason ? reason : "abort");
}

static void sendJson(JsonDocument &doc) {
  String out;
  serializeJson(doc, out);
  out += '\n';
  Serial.print(out);
  if (!otaRunning) {
    bleNotifyText(nusTxChr, out.c_str(), out.length());
  }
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
  doc["board"] = "esp32";
  doc["relays"] = RELAY_COUNT;
  doc["ble"] = bleReady;
  doc["ota"] = bleReady;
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
  } else if (strcmp(cmd, "reset") == 0) {
    sendAck("reset", true);
    Serial.flush();
    delay(80);
    ESP.restart();
  } else {
    sendError("comando_desconocido");
  }
}

static void sendTelemetry() {
  float t = millis() / 1000.0f;
  JsonDocument doc;
  doc["type"] = "data";
  doc["t"] = millis();
  doc["temp"] = serialized(String(24.0f + 2.0f * sinf(t / 5.0f) + random(-10, 10) / 50.0f, 2));
  doc["hum"] = serialized(String(55.0f + 8.0f * cosf(t / 7.0f) + random(-10, 10) / 20.0f, 1));
  doc["adc"] = analogRead(ADC_PIN);
  sendJson(doc);
}

static void drainOtaData() {
  if (!otaRunning) return;

  bool overflow = false;
  portENTER_CRITICAL(&otaDataMux);
  overflow = otaDataOverflow;
  portEXIT_CRITICAL(&otaDataMux);
  if (overflow) {
    abortOtaSession("buffer_overflow", true);
    return;
  }

  uint8_t chunk[512];
  while (true) {
    size_t n = 0;
    portENTER_CRITICAL(&otaDataMux);
    while (n < sizeof(chunk) && otaDataCount > 0) {
      chunk[n++] = otaDataRing[otaDataTail];
      otaDataTail = (otaDataTail + 1) % OTA_DATA_RING_SIZE;
      otaDataCount--;
    }
    portEXIT_CRITICAL(&otaDataMux);
    if (n == 0) break;

    size_t written = Update.write(chunk, n);
    if (written != n) {
      abortOtaSession(Update.errorString(), true);
      return;
    }
    otaWritten += written;

    if (otaWritten >= otaNextAck || otaWritten == otaTotal) {
      while (otaNextAck <= otaWritten) {
        otaNextAck += OTA_WINDOW_BYTES;
      }
      char buf[64];
      snprintf(buf, sizeof(buf), "{\"ota\":\"ack\",\"written\":%u}", (unsigned)otaWritten);
      notifyOtaJson(buf);
    }
  }
}

static void processOtaControl() {
  bool abortNow = false;
  portENTER_CRITICAL(&otaStateMux);
  abortNow = otaAbortRequested;
  otaAbortRequested = false;
  portEXIT_CRITICAL(&otaStateMux);
  if (abortNow && otaRunning) {
    abortOtaSession("ble_disconnected", false);
  }

  char cmdText[OTA_CTRL_BUF_SIZE];
  bool haveCmd = false;
  portENTER_CRITICAL(&otaCtrlMux);
  if (otaCtrlPending) {
    size_t n = otaCtrlLen;
    if (n >= sizeof(cmdText)) n = sizeof(cmdText) - 1;
    memcpy(cmdText, otaCtrlBuf, n);
    cmdText[n] = '\0';
    otaCtrlPending = false;
    otaCtrlLen = 0;
    haveCmd = true;
  }
  portEXIT_CRITICAL(&otaCtrlMux);
  if (!haveCmd) return;

  JsonDocument doc;
  DeserializationError err = deserializeJson(doc, cmdText);
  if (err) {
    notifyOtaError("ota_json_invalido");
    return;
  }

  const char *op = doc["ota"] | "";
  if (strcmp(op, "begin") == 0) {
    size_t size = doc["size"] | 0;
    const char *md5Hex = doc["md5"] | "";
    if (size == 0) {
      notifyOtaError("tamano_invalido");
      return;
    }
    if (otaRunning) {
      Update.abort();
      otaRunning = false;
    }
    clearOtaDataRing();
    if (!Update.begin(size, U_FLASH)) {
      notifyOtaError(Update.errorString());
      return;
    }
    if (strlen(md5Hex) == 32) {
      Update.setMD5(md5Hex);
    }
    otaRunning = true;
    otaTotal = size;
    otaWritten = 0;
    otaNextAck = OTA_WINDOW_BYTES;

    char buf[64];
    snprintf(buf, sizeof(buf), "{\"ota\":\"ready\",\"window\":%u}", (unsigned)OTA_WINDOW_BYTES);
    notifyOtaJson(buf);
    Serial.printf("OTA iniciada: %u bytes\n", (unsigned)size);
  } else if (strcmp(op, "end") == 0) {
    if (!otaRunning) {
      notifyOtaError("ota_no_iniciada");
      return;
    }
    drainOtaData();
    if (!otaRunning) return;  // abortada durante el drenado

    if (!Update.end(false)) {
      abortOtaSession(Update.errorString(), true);
      return;
    }
    otaRunning = false;
    notifyOtaJson("{\"ota\":\"done\"}");
    Serial.println("OTA completada; reiniciando...");
    Serial.flush();
    delay(350);
    ESP.restart();
  } else if (strcmp(op, "abort") == 0) {
    abortOtaSession("aborted_by_app", false);
    notifyOtaJson("{\"ota\":\"aborted\"}");
  } else {
    notifyOtaError("ota_op_desconocida");
  }
}

static void drainNusRx() {
  uint8_t buf[64];
  while (true) {
    size_t n = 0;
    portENTER_CRITICAL(&nusMux);
    while (n < sizeof(buf) && nusCount > 0) {
      buf[n++] = nusRing[nusTail];
      nusTail = (nusTail + 1) % NUS_RING_SIZE;
      nusCount--;
    }
    portEXIT_CRITICAL(&nusMux);
    if (n == 0) break;

    for (size_t i = 0; i < n; i++) {
      char c = static_cast<char>(buf[i]);
      if (c == '\n' || c == '\r') {
        if (bleRxLine.length() > 0) {
          handleLine(bleRxLine);
          bleRxLine = "";
        }
      } else if (bleRxLine.length() < 512) {
        bleRxLine += c;
      } else {
        bleRxLine = "";
        sendError("linea_demasiado_larga");
      }
    }
  }
}

static void setupBle() {
  BLE.setMTU(517);
  BTStatus st = BLE.begin(BLE_DEVICE_NAME);
  if (!st) {
    Serial.printf("BLE begin fallo: %s\n", st.toString());
    return;
  }

  bleServer = BLE.createServer();
  if (!bleServer) {
    Serial.println("BLE createServer fallo");
    return;
  }

  bleServer.onConnect([](BLEServer srv, const BLEConnInfo &conn) {
    (void)srv;
    activeConnHandle = conn.getHandle();
    hasActiveConn = true;
    Serial.printf("BLE conectado: %s (MTU %u)\n",
                  conn.getAddress().toString().c_str(),
                  (unsigned)conn.getMTU());
  });

  bleServer.onDisconnect([](BLEServer srv, const BLEConnInfo &conn, uint8_t reason) {
    (void)conn;
    Serial.printf("BLE desconectado (0x%02X)\n", reason);
    if (srv.getConnectedCount() == 0) {
      hasActiveConn = false;
      activeConnHandle = 0;
    }
    portENTER_CRITICAL(&otaStateMux);
    otaAbortRequested = true;
    portEXIT_CRITICAL(&otaStateMux);
    srv.startAdvertising();
  });

  // Servicio Nordic UART (NUS)
  BLEService nusSvc = bleServer.createService(NUS_SVC_UUID);
  if (!nusSvc) {
    Serial.println("BLE createService NUS fallo");
    return;
  }
  nusRxChr = nusSvc.createCharacteristic(
      NUS_RX_UUID,
      BLEProperty::Write | BLEProperty::WriteNR,
      BLEPermission::WriteOpen);
  nusTxChr = nusSvc.createCharacteristic(
      NUS_TX_UUID,
      BLEProperty::Notify,
      BLEPermission::None);
  if (!nusRxChr || !nusTxChr) {
    Serial.println("BLE createCharacteristic NUS fallo");
    return;
  }
  nusRxChr.onWrite([](BLECharacteristic &chr, const BLEConnInfo &conn) {
    (void)conn;
    size_t len = 0;
    const uint8_t *data = chr.getValue(&len);
    if (!data || len == 0) return;
    portENTER_CRITICAL(&nusMux);
    for (size_t i = 0; i < len; i++) {
      if (nusCount < NUS_RING_SIZE) {
        nusRing[nusHead] = data[i];
        nusHead = (nusHead + 1) % NUS_RING_SIZE;
        nusCount++;
      }
    }
    portEXIT_CRITICAL(&nusMux);
  });

  // Servicio OTA por BLE
  BLEService otaSvc = bleServer.createService(OTA_SVC_UUID);
  if (!otaSvc) {
    Serial.println("BLE createService OTA fallo");
    return;
  }
  otaCtrlChr = otaSvc.createCharacteristic(
      OTA_CTRL_UUID,
      BLEProperty::Write | BLEProperty::Notify,
      BLEPermission::WriteOpen);
  otaDataChr = otaSvc.createCharacteristic(
      OTA_DATA_UUID,
      BLEProperty::Write | BLEProperty::WriteNR,
      BLEPermission::WriteOpen);
  if (!otaCtrlChr || !otaDataChr) {
    Serial.println("BLE createCharacteristic OTA fallo");
    return;
  }
  otaCtrlChr.onWrite([](BLECharacteristic &chr, const BLEConnInfo &conn) {
    (void)conn;
    size_t len = 0;
    const uint8_t *data = chr.getValue(&len);
    if (!data || len == 0) return;
    portENTER_CRITICAL(&otaCtrlMux);
    if (len >= OTA_CTRL_BUF_SIZE) len = OTA_CTRL_BUF_SIZE - 1;
    memcpy(otaCtrlBuf, data, len);
    otaCtrlBuf[len] = '\0';
    otaCtrlLen = len;
    otaCtrlPending = true;
    portEXIT_CRITICAL(&otaCtrlMux);
  });
  otaDataChr.onWrite([](BLECharacteristic &chr, const BLEConnInfo &conn) {
    (void)conn;
    size_t len = 0;
    const uint8_t *data = chr.getValue(&len);
    if (!data || len == 0) return;
    portENTER_CRITICAL(&otaDataMux);
    for (size_t i = 0; i < len; i++) {
      if (otaDataCount >= OTA_DATA_RING_SIZE) {
        otaDataOverflow = true;
        break;
      }
      otaDataRing[otaDataHead] = data[i];
      otaDataHead = (otaDataHead + 1) % OTA_DATA_RING_SIZE;
      otaDataCount++;
    }
    portEXIT_CRITICAL(&otaDataMux);
  });

  st = bleServer.start();
  if (!st) {
    Serial.printf("BLE server.start fallo: %s\n", st.toString());
    return;
  }

  BLEAdvertising adv = BLE.getAdvertising();
  adv.addServiceUUID(NUS_SVC_UUID);
  st = adv.start();
  if (!st) {
    Serial.printf("BLE advertising.start fallo: %s\n", st.toString());
    return;
  }

  bleReady = true;
  Serial.printf("BLE activo como %s (NUS + OTA)\n", BLE_DEVICE_NAME);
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

  setupBle();
  Serial.println("ESP32 listo (USB + BLE + OTA)");
  sendHello();
}

void loop() {
  // 1. Procesar control y datos OTA primero (sin bloquear callbacks BLE)
  processOtaControl();
  drainOtaData();

  // 2. Comandos por USB Serial
  while (Serial.available()) {
    char c = static_cast<char>(Serial.read());
    if (c == '\n' || c == '\r') {
      if (usbRxLine.length() > 0) {
        handleLine(usbRxLine);
        usbRxLine = "";
      }
    } else if (usbRxLine.length() < 512) {
      usbRxLine += c;
    } else {
      usbRxLine = "";
      sendError("linea_demasiado_larga");
    }
  }

  // 3. Comandos por BLE UART (NUS)
  if (!otaRunning) {
    drainNusRx();
  }

  // 4. Telemetría periódica (se pausa automáticamente durante OTA)
  uint32_t now = millis();
  if (!otaRunning && streaming && now - lastSend >= sendPeriodMs) {
    lastSend = now;
    sendTelemetry();
  }
}
