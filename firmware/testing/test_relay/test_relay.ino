// ============================================================================
// Uji Modul 5: Aktuator Relay Panel (GPIO26 - Active-HIGH)
// Board: ESP32-WROOM-32U | Relay Pin: GPIO26 (HIGH = ON, LOW = OFF)
// Ketik '1' = ON, '0' = OFF, 't' = Toggle, 'a' = Uji Siklus Otomatis 3x
// ============================================================================
#include <Arduino.h>

constexpr uint8_t PIN_RELAY         = 26;
constexpr uint8_t PIN_STATUS_LED    = 2;
constexpr bool    RELAY_ACTIVE_HIGH = true; // true = Relay menyala saat GPIO26 bernilai HIGH

bool relayState = false;

void setRelay(bool on) {
  relayState = on;
  const uint8_t level = RELAY_ACTIVE_HIGH ? (on ? HIGH : LOW) : (on ? LOW : HIGH);
  digitalWrite(PIN_RELAY, level);
  digitalWrite(PIN_STATUS_LED, on ? HIGH : LOW);
  Serial.printf("[RELAY GPIO%d] Status: %s (Pin Level: %s)\n",
                PIN_RELAY, on ? "ON (AKTIF)" : "OFF (NONAKTIF)",
                level == HIGH ? "HIGH" : "LOW");
}

void setup() {
  Serial.begin(115200);
  // Tulis kondisi aman (OFF) sebelum pinMode OUTPUT agar tidak terjadi glitch saat boot
  digitalWrite(PIN_RELAY, RELAY_ACTIVE_HIGH ? LOW : HIGH);
  pinMode(PIN_RELAY, OUTPUT);
  pinMode(PIN_STATUS_LED, OUTPUT);
  setRelay(false);

  delay(300);
  Serial.println("\n=== TEST RELAY PANEL (GPIO26 - ACTIVE HIGH) ===");
  Serial.println("Perintah Serial: [1]=ON  [0]=OFF  [t]=Toggle  [a]=Siklus 3x");
}

void loop() {
  if (!Serial.available()) {
    delay(20);
    return;
  }

  char cmd = (char)tolower(Serial.read());
  if (cmd == '1') {
    setRelay(true);
  } else if (cmd == '0') {
    setRelay(false);
  } else if (cmd == 't') {
    setRelay(!relayState);
  } else if (cmd == 'a') {
    Serial.println("[AUTO] Memulai uji siklus Relay 3x (interval 1.5 detik)...");
    for (int i = 1; i <= 3; i++) {
      Serial.printf("Siklus %d/3 -> ", i);
      setRelay(true);
      delay(1500);
      setRelay(false);
      delay(1500);
    }
    Serial.println("[AUTO] Selesai, Relay kembali aman (OFF).");
  }
}
