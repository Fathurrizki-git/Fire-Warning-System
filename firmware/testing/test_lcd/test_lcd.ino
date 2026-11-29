// ============================================================================
// Uji Modul 4: Layar LCD I2C (Auto-Scan 0x27 / 0x3F, 16x2)
// Board: ESP32-WROOM-32U | I2C: SDA=GPIO21, SCL=GPIO22
// ============================================================================
#include <Arduino.h>
#include <Wire.h>
#include <LiquidCrystal_I2C.h>

constexpr uint8_t PIN_I2C_SDA = 21;
constexpr uint8_t PIN_I2C_SCL = 22;
constexpr uint8_t LCD_COLS    = 16;
constexpr uint8_t LCD_ROWS    = 2;

LiquidCrystal_I2C *lcd = nullptr;
uint8_t detectedAddr   = 0x27;
uint8_t page           = 0;

uint8_t detectLcdAddress() {
  const uint8_t candidates[] = {0x27, 0x3F};
  for (uint8_t addr : candidates) {
    Wire.beginTransmission(addr);
    if (Wire.endTransmission() == 0) return addr;
  }
  return 0;
}

void printPadded(uint8_t row, const char *text) {
  if (!lcd) return;
  char buf[LCD_COLS + 1];
  snprintf(buf, sizeof(buf), "%-*.*s", LCD_COLS, LCD_COLS, text);
  lcd->setCursor(0, row);
  lcd->print(buf);
}

void setup() {
  Serial.begin(115200);
  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL);
  delay(300);
  Serial.println("\n=== TEST LCD I2C (0x27 / 0x3F) ===");

  uint8_t found = detectLcdAddress();
  if (found == 0) {
    Serial.println("[WARN] LCD tidak merespons di 0x27/0x3F, memakai default 0x27.");
    detectedAddr = 0x27;
  } else {
    detectedAddr = found;
    Serial.printf("[OK] LCD I2C ditemukan pada alamat 0x%02X\n", detectedAddr);
  }

  lcd = new LiquidCrystal_I2C(detectedAddr, LCD_COLS, LCD_ROWS);
#ifdef FDB_LIQUID_CRYSTAL_I2C_H
  lcd->begin();
#else
  lcd->init();
#endif
  lcd->backlight();

  printPadded(0, "EFW PANEL TRAFO1");
  printPadded(1, "LCD TEST OK!");
  delay(1500);
}

void loop() {
  char line0[20], line1[20];
  snprintf(line0, sizeof(line0), "ST:NORMAL  RL:0");
  if (page == 0) {
    snprintf(line1, sizeof(line1), "F: 4%%  S:13%%");
  } else {
    snprintf(line1, sizeof(line1), "T:44.5C H:62%%");
  }

  printPadded(0, line0);
  printPadded(1, line1);
  Serial.printf("[LCD 0x%02X] Baris 0: '%s' | Baris 1: '%s'\n", detectedAddr, line0, line1);

  page = (page + 1) % 2;
  delay(2000);
}
