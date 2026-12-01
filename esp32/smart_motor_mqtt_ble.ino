// =====================================================================
// SMART MOTOR DASHBOARD - MQTT + BLuetooth Low Energy
// Hardware: MQ-2 (P35), Flame Analog (P34), Water Level (P32),
//           DHT22 (P27), TFT ILI9341, LED, Buzzer
// =====================================================================

#include <SPI.h>
#include <WiFi.h>
#include <PubSubClient.h>
#include <Adafruit_GFX.h>
#include <Adafruit_ILI9341.h>
#include <DHT.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>

// =========================
// KONFIGURASI
// =========================
const char* WIFI_SSID = "s";
const char* WIFI_PASSWORD = "28092007";
const char* MQTT_SERVER = "192.168.101.142";
const int MQTT_PORT = 1883;

const char* MQTT_TOPIC_SENSOR = "smart_motor/sensor";
const char* MQTT_TOPIC_ALERT = "smart_motor/alert";

static const char* BLE_DEVICE_NAME = "ESP32_Smart_Dashboard";
static const char* BLE_SERVICE_UUID =
    "4fafc201-1fb5-459e-8fcc-c5c9c331914b";
static const char* BLE_CHARACTERISTIC_UUID =
    "beb5483e-36e1-4688-b7f5-ea07361b26a8";

// =========================
// PIN
// =========================
#define TFT_CS 23
#define TFT_RST 22
#define TFT_DC 21
#define TFT_MOSI 19
#define TFT_SCLK 18

const int MQ2_PIN = 35;
const int FLAME_PIN = 34;
const int WATER_PIN = 32;
const int DHT_PIN = 27;
const int DHT_TYPE = DHT22;

const int LED_MERAH = 5;
const int LED_KUNING = 4;
const int LED_HIJAU = 2;
const int BUZZER_PIN = 25;

// =========================
// AMBANG BATAS
// =========================
const int THRESHOLD_MQ2_SEDANG = 600;
const int THRESHOLD_MQ2_TINGGI = 1200;
const int THRESHOLD_FLAME = 2500;
const int THRESHOLD_WATER = 20;
const unsigned long SENSOR_INTERVAL_MS = 5000;
const unsigned long TFT_INTERVAL_MS = 500;

// =========================
// OBJEK GLOBAL
// =========================
Adafruit_ILI9341 tft =
    Adafruit_ILI9341(&SPI, TFT_DC, TFT_CS, TFT_RST);
DHT dht(DHT_PIN, DHT_TYPE);
WiFiClient espClient;
PubSubClient mqttClient(espClient);

BLECharacteristic* sensorCharacteristic = nullptr;
bool bleConnected = false;

int currentMq2 = 0;
int currentFlame = 0;
int currentWater = 0;
float cachedTemperature = 26.5;
float cachedHumidity = 50.0;
String currentStatus = "AMAN";

unsigned long lastSensorSend = 0;
unsigned long lastTftUpdate = 0;
unsigned long lastMqttReconnect = 0;
unsigned long lastWifiReconnect = 0;
bool wasInDanger = false;

// =========================
// CALLBACK DAN SERVER BLE
// =========================
class SmartMotorBleCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer*) override {
    bleConnected = true;
    Serial.println("[BLE] Aplikasi terhubung");
  }

  void onDisconnect(BLEServer* server) override {
    bleConnected = false;
    Serial.println("[BLE] Aplikasi terputus");
    delay(100);
    server->getAdvertising()->start();
  }
};

void startBleServer() {
  BLEDevice::init(BLE_DEVICE_NAME);

  BLEServer* server = BLEDevice::createServer();
  server->setCallbacks(new SmartMotorBleCallbacks());

  BLEService* service = server->createService(BLE_SERVICE_UUID);
  sensorCharacteristic = service->createCharacteristic(
      BLE_CHARACTERISTIC_UUID,
      BLECharacteristic::PROPERTY_READ |
          BLECharacteristic::PROPERTY_NOTIFY);
  sensorCharacteristic->addDescriptor(new BLE2902());
  sensorCharacteristic->setValue("{\"status\":\"ready\"}");

  service->start();
  BLEAdvertising* advertising = BLEDevice::getAdvertising();
  advertising->addServiceUUID(BLE_SERVICE_UUID);
  advertising->setScanResponse(true);
  advertising->setMinPreferred(0x06);
  advertising->setMinPreferred(0x12);
  BLEDevice::startAdvertising();

  Serial.println("[BLE] Server aktif: ESP32_Smart_Dashboard");
}

// =========================
// MQTT
// =========================
bool reconnectMqtt() {
  String clientId = "ESP32_SMART_MOTOR_" +
                    String((uint32_t)ESP.getEfuseMac(), HEX);
  Serial.print("[MQTT] Menghubungkan ke Mosquitto... ");

  if (mqttClient.connect(clientId.c_str())) {
    Serial.println("TERHUBUNG");
    return true;
  }

  Serial.print("GAGAL, rc=");
  Serial.println(mqttClient.state());
  return false;
}

// =========================
// STATUS SENSOR DAN JSON
// =========================
bool isDanger() {
  return currentMq2 >= THRESHOLD_MQ2_TINGGI ||
         currentFlame < THRESHOLD_FLAME ||
         currentWater >= THRESHOLD_WATER;
}

bool isWarning() {
  return (!isDanger() &&
          (currentMq2 >= THRESHOLD_MQ2_SEDANG ||
           currentFlame < THRESHOLD_FLAME ||
           currentWater >= THRESHOLD_WATER));
}

String triggerReason() {
  String reason = "";
  if (currentMq2 >= THRESHOLD_MQ2_TINGGI)
    reason += "GAS_TINGGI ";
  if (currentFlame < THRESHOLD_FLAME)
    reason += "API_TERDETEKSI ";
  if (currentWater >= THRESHOLD_WATER)
    reason += "TERKENA_AIR ";
  reason.trim();
  return reason.isEmpty() ? "NONE" : reason;
}

String buildSensorJson() {
  const bool flameDetected = currentFlame < THRESHOLD_FLAME;
  String json = "{";
  json += "\"device\":\"SMART_MOTOR_DASHBOARD\",";
  json += "\"device_id\":\"esp32-smart-motor-01\",";
  json += "\"temperature_c\":" + String(cachedTemperature, 1) + ",";
  json += "\"humidity_pct\":" + String(cachedHumidity, 1) + ",";
  json += "\"mq2_value\":" + String(currentMq2) + ",";
  json += "\"gas_raw\":" + String(currentMq2) + ",";
  json += "\"flame_value\":" + String(currentFlame) + ",";
  json += "\"flame_detected\":" +
          String(flameDetected ? "true" : "false") + ",";
  json += "\"water_value\":" + String(currentWater) + ",";
  json += "\"status\":\"" + currentStatus + "\",";
  json += "\"trigger_reason\":\"" + triggerReason() + "\"";
  json += "}";
  return json;
}

void sendSensorToBle(const String& payload) {
  if (!bleConnected || sensorCharacteristic == nullptr) return;
  sensorCharacteristic->setValue(payload.c_str());
  sensorCharacteristic->notify();
}

void sendSensorToMqtt(const String& payload) {
  if (!mqttClient.connected()) return;
  mqttClient.publish(MQTT_TOPIC_SENSOR, payload.c_str());

  if (isDanger() && !wasInDanger) {
    mqttClient.publish(MQTT_TOPIC_ALERT, payload.c_str());
    Serial.println("[MQTT ALERT] " + payload);
  }
}

// =========================
// TAMPILAN TFT
// =========================
void updateNetworkIndicator(bool wifiOk, bool mqttOk) {
  tft.fillRect(215, 8, 100, 22, ILI9341_BLACK);
  tft.drawRect(215, 8, 100, 22, ILI9341_DARKGREY);
  tft.setTextSize(1);
  tft.setCursor(222, 15);

  if (wifiOk && mqttOk) {
    tft.setTextColor(ILI9341_GREEN);
    tft.print("MQTT: ONLINE");
  } else if (wifiOk) {
    tft.setTextColor(ILI9341_YELLOW);
    tft.print("WIFI OK/NO MQTT");
  } else {
    tft.setTextColor(ILI9341_RED);
    tft.print("NO WIFI");
  }
}

void setupTft() {
  SPI.begin(TFT_SCLK, -1, TFT_MOSI, TFT_CS);
  tft.begin(40000000);
  tft.setRotation(1);
  tft.fillScreen(ILI9341_BLACK);

  tft.drawRect(15, 10, 290, 70, ILI9341_DARKGREY);
  tft.setTextColor(ILI9341_YELLOW);
  tft.setTextSize(1);
  tft.setCursor(25, 15);
  tft.println("MQ-2 GAS (P35)");

  tft.drawRect(15, 85, 140, 60, ILI9341_DARKGREY);
  tft.setCursor(25, 92);
  tft.println("FLAME (P34)");

  tft.drawRect(165, 85, 140, 60, ILI9341_DARKGREY);
  tft.setCursor(175, 92);
  tft.println("WATER LVL (P32)");

  tft.drawRect(15, 150, 290, 75, ILI9341_DARKGREY);
  tft.setTextSize(1);
  tft.setCursor(25, 160);
  tft.println("STATUS KONDISI SISTEM:");
}

void updateTft() {
  tft.fillRect(25, 30, 150, 20, ILI9341_BLACK);
  tft.setTextSize(2);
  tft.setCursor(25, 30);
  tft.setTextColor(ILI9341_WHITE);
  tft.print("VAL: ");
  tft.print(currentMq2);

  tft.fillRect(25, 106, 120, 34, ILI9341_BLACK);
  tft.setTextSize(1);
  tft.setCursor(25, 108);
  tft.setTextColor(
      currentFlame < THRESHOLD_FLAME ? ILI9341_RED : ILI9341_GREEN);
  tft.println(currentFlame < THRESHOLD_FLAME
                  ? "API TERDETEKSI!"
                  : "AMAN (Normal)");
  tft.setCursor(25, 124);
  tft.setTextColor(ILI9341_WHITE);
  tft.print("VAL: ");
  tft.print(currentFlame);

  tft.fillRect(175, 106, 120, 34, ILI9341_BLACK);
  tft.setCursor(175, 108);
  tft.setTextColor(
      currentWater >= THRESHOLD_WATER ? ILI9341_RED : ILI9341_GREEN);
  tft.println(currentWater >= THRESHOLD_WATER
                  ? "TERKENA AIR!"
                  : "AMAN (Kering)");
  tft.setCursor(175, 124);
  tft.setTextColor(ILI9341_WHITE);
  tft.print("VAL: ");
  tft.print(currentWater);

  tft.fillRect(25, 180, 270, 38, ILI9341_BLACK);
  tft.setTextSize(2);
  tft.setCursor(30, 190);
  tft.setTextColor(isDanger() ? ILI9341_RED : ILI9341_GREEN);
  tft.print(currentStatus);
}

// =========================
// SETUP
// =========================
void setup() {
  Serial.begin(115200);
  delay(500);

  dht.begin();
  pinMode(MQ2_PIN, INPUT);
  pinMode(FLAME_PIN, INPUT);
  pinMode(WATER_PIN, INPUT_PULLDOWN);
  pinMode(LED_MERAH, OUTPUT);
  pinMode(LED_KUNING, OUTPUT);
  pinMode(LED_HIJAU, OUTPUT);
  pinMode(BUZZER_PIN, OUTPUT);

  digitalWrite(LED_MERAH, LOW);
  digitalWrite(LED_KUNING, LOW);
  digitalWrite(LED_HIJAU, LOW);
  digitalWrite(BUZZER_PIN, LOW);

  setupTft();
  startBleServer();

  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  WiFi.setSleep(false);

  int timeout = 0;
  while (WiFi.status() != WL_CONNECTED && timeout < 25) {
    delay(500);
    Serial.print(".");
    timeout++;
  }
  Serial.println();

  mqttClient.setServer(MQTT_SERVER, MQTT_PORT);
  mqttClient.setBufferSize(512);
  mqttClient.setKeepAlive(15);

  if (WiFi.status() == WL_CONNECTED) {
    Serial.print("[WIFI] Terhubung. IP ESP32: ");
    Serial.println(WiFi.localIP());
    reconnectMqtt();
  } else {
    Serial.println("[WIFI] Tidak terhubung");
  }

  sensorCharacteristic->setValue("{\"status\":\"ready\"}");
}

// =========================
// LOOP
// =========================
void loop() {
  unsigned long now = millis();

  bool wifiConnected = WiFi.status() == WL_CONNECTED;
  bool mqttConnected = false;

  if (!wifiConnected) {
    if (now - lastWifiReconnect >= 5000) {
      lastWifiReconnect = now;
      Serial.println("[WIFI] Menyambungkan ulang...");
      WiFi.disconnect();
      WiFi.reconnect();
    }
  } else if (!mqttClient.connected()) {
    if (now - lastMqttReconnect >= 2000) {
      lastMqttReconnect = now;
      mqttConnected = reconnectMqtt();
    }
  } else {
    mqttClient.loop();
    mqttConnected = true;
  }

  currentMq2 = analogRead(MQ2_PIN);
  currentFlame = analogRead(FLAME_PIN);

  long waterSum = 0;
  for (int i = 0; i < 5; i++) {
    waterSum += analogRead(WATER_PIN);
  }
  currentWater = waterSum / 5;

  float temperature = dht.readTemperature();
  float humidity = dht.readHumidity();
  if (!isnan(temperature)) cachedTemperature = temperature;
  if (!isnan(humidity)) cachedHumidity = humidity;

  if (isDanger()) {
    currentStatus = "BAHAYA";
  } else if (isWarning()) {
    currentStatus = "WASPADA";
  } else {
    currentStatus = "AMAN";
  }

  if (isDanger()) {
    digitalWrite(LED_MERAH, HIGH);
    digitalWrite(LED_KUNING, LOW);
    digitalWrite(LED_HIJAU, LOW);
    digitalWrite(BUZZER_PIN, HIGH);
  } else if (isWarning()) {
    digitalWrite(LED_MERAH, LOW);
    digitalWrite(LED_KUNING, HIGH);
    digitalWrite(LED_HIJAU, LOW);
    digitalWrite(BUZZER_PIN, LOW);
  } else {
    digitalWrite(LED_MERAH, LOW);
    digitalWrite(LED_KUNING, LOW);
    digitalWrite(LED_HIJAU, HIGH);
    digitalWrite(BUZZER_PIN, LOW);
  }

  if (now - lastTftUpdate >= TFT_INTERVAL_MS) {
    lastTftUpdate = now;
    updateTft();
    updateNetworkIndicator(wifiConnected, mqttConnected);
  }

  if (now - lastSensorSend >= SENSOR_INTERVAL_MS ||
      (isDanger() && !wasInDanger)) {
    lastSensorSend = now;
    String payload = buildSensorJson();
    Serial.println(payload);
    sendSensorToMqtt(payload);
    sendSensorToBle(payload);
  }

  wasInDanger = isDanger();
  delay(15);
}
